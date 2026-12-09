extends Node

const Fighter = preload("res://scripts/pvp/PvPPlayer.gd")
const Match = preload("res://scripts/pvp/PvPMatch.gd")
const MatchScene = preload("res://scenes/pvp/PvPLobby.tscn")
const Presets = preload("res://scripts/pvp/PvPMapPresets.gd")
const Rules = preload("res://scripts/pvp/PvPRound.gd")
const NetInput = preload("res://scripts/pvp/PvPInput.gd")

var game: Match
var _test_port: int
var _mode: int
var _reports := {}
var _opening_sequences: Dictionary[int, int] = {}
var _failures := 0
var _fingerprints := {}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 4:
		printerr("Use -- server|listen|client <port> 0|1 <one-way-delay-ms>")
		get_tree().quit(2)
		return
	_test_port = int(args[1])
	_mode = int(args[2])
	game = MatchScene.instantiate() as Match
	add_child(game)
	get_tree().create_timer(60.0).timeout.connect(_timeout)
	if args[0] in ["server", "listen"]:
		game._create_room(_mode, _test_port, args[0] == "server")
		await _server_scenario()
	else:
		game._join_room("127.0.0.1", _test_port)


func _physics_process(_delta: float) -> void:
	if game == null or not game._hosting or game.arena == null:
		return
	var revision := Vector2i(game.rules.epoch, game.arena.terrain.revision)
	if not _fingerprints.has(revision):
		_fingerprints[revision] = _published_fingerprint()


func _server_scenario() -> void:
	await _until(func() -> bool: return game.rules.phase == Rules.Phase.LIVE, 16, "all clients joined and countdown ended")
	if game.rules.phase != Rules.Phase.LIVE:
		_finish()
		return
	var team_size := game.rules.preset.team_size
	var remote_count := game.fighters.size() - int(game.local_slot >= 0)
	var first := game.fighters[0]
	var enemy := game.fighters[team_size]
	_send_stage("move", Vector3.ZERO, team_size)
	await _until(_opening_inputs_applied, 8.0, "all peers completed and acknowledged the opening input")
	await _wait(0.85)
	# Compare directions after input acknowledgement. pvp_smoke checks geometric
	# symmetry at equal simulation ticks, without network input-buffer skew.
	for fighter in game.fighters:
		var spawn := game.rules.preset.spawn(fighter.slot)
		var toward_center := signf(spawn.x) * (spawn.x - fighter.position.x)
		_check(toward_center > 4.0, "slot %d moved toward center on the server (spawn %s now %s ack %d)" %
			[fighter.slot, spawn, fighter.position, game._slots[fighter.slot].ack])
	await _wait(0.3)
	_place_fixture(0, -13.5, 30.0)
	_place_fixture(team_size, 13.5, 30.0)
	if team_size == 2:
		_place_fixture(1, -8.5, 30.0)
		_place_fixture(3, 34.0, 45.0)
	await _wait(0.45)

	var terrain := game.arena.terrain
	var build := Vector3(-9.0, 0.0, 25.4 if _mode == Presets.RING else 34.5)
	build.y = terrain.get_height_at_world_pos(build)
	_send_stage("sculpt", build - Vector3.UP * 0.15, 0)
	await _until(func() -> bool: return terrain.find_raised_magnet_pos(build).is_finite(), 4, "sculpt via input RPC")
	var raised := terrain.find_raised_magnet_pos(build)
	if raised.is_finite():
		_send_stage("harden", raised - Vector3.UP * 0.15, 0)
		await _until(func() -> bool: return terrain.is_hardened_magnet_cluster(raised, 7.5), 4, "harden via input RPC")
	var wall_point := Vector3(16.0, 0.0, 27.0) if _mode == Presets.RING else Vector3(30.0, 0.0, 33.0)
	wall_point.y = terrain.get_height_at_world_pos(wall_point)
	var wall := terrain.deploy_wall(wall_point, Vector3.RIGHT)
	_check(wall != null, "test wall added for network replication")
	if wall != null:
		wall.hardened = true
		wall.update_magnetic_finish()

	await _wait(0.55)
	_reports.clear()
	_fingerprint.rpc(terrain.revision)
	await _until(func() -> bool: return _reports.size() == remote_count, 4, "all peers reported the terrain revision")
	for report: Array in _reports.values():
		_check(_matches_published(report), "terrain and wall state identical across processes at revision %s" % report[3])
		_check((report[1] as Vector3).distance_to(game.fighters[report[2]].position) < 0.8, "prediction converged")

	var shot_lane := 26.0 if _mode == Presets.RING else 33.0
	_place_fixture(0, -9.0, shot_lane)
	_place_fixture(team_size, 7.0, shot_lane)
	var shot_wall_at := Vector3(0, 0, shot_lane)
	shot_wall_at.y = terrain.get_height_at_world_pos(shot_wall_at)
	var shot_wall := terrain.deploy_wall(shot_wall_at, Vector3.BACK)
	_check(shot_wall != null, "registered a destructible wall for the shot")
	await _wait(0.45)
	_send_stage("fire", enemy.global_position + Vector3.UP, 0)
	await _until(func() -> bool: return enemy.shield < Fighter.MAX_SHIELD, 4, "server replicated wall shatter and pellet damage")
	_check(not is_instance_valid(shot_wall) or shot_wall.is_queued_for_deletion(), "actual projectile shot shattered wall")
	if team_size == 2:
		_check(game.fighters[1].health == 100 and game.fighters[1].shield == Fighter.MAX_SHIELD, "network friendly damage disabled")

	var old_peer: int = game._slots[team_size].peer
	await _wait(0.3)
	_reports.clear()
	_fingerprint.rpc(terrain.revision)
	await _until(func() -> bool: return _reports.size() == remote_count, 3, "clients received post-impact state")
	if _reports.has(old_peer):
		var victim_report: Array = _reports[old_peer]
		_check(victim_report[4] == enemy.health and is_equal_approx(victim_report[5], enemy.shield)
			and _matches_published(victim_report), "victim received matching shield, health and destroyed wall")
	var old_health := enemy.health
	_stage.rpc_id(old_peer, "drop", Vector3.ZERO, team_size)
	await _until(func() -> bool: return not enemy.connected, 12, "server detected disconnected client")
	await _until(func() -> bool: return enemy.connected, 12, "reconnect reclaimed same slot")
	_check(game._slots[team_size].peer != old_peer and enemy.health == old_health,
		"reconnect preserved round and damage with new peer ID")
	_reports.clear()
	_fingerprint.rpc(terrain.revision)
	await _until(func() -> bool: return _reports.size() == remote_count, 4, "reconnected peer had full roster and terrain")
	for report: Array in _reports.values():
		_check(_matches_published(report), "full terrain snapshot on reconnect")

	_place_fixture(0, 0.0, 0.0)
	game.rules.seconds = 20.0
	await _until(func() -> bool: return game.rules.phase == Rules.Phase.INTERMISSION, 6, "server core capture ends round")
	_check(game.rules.score == Vector2i(1, 0), "team scored exactly once")
	await _until(func() -> bool: return game.rules.epoch == 2, 5, "server advanced to next round")
	_check(terrain.revision == 0 and first.wall_charges == 2 and enemy.health == 100,
		"authoritative round reset")
	await _wait(0.6)
	_reports.clear()
	_fingerprint.rpc(0)
	await _until(func() -> bool: return _reports.size() == remote_count, 4, "clients received the new epoch")
	for report: Array in _reports.values():
		_check(_matches_published(report), "round reset cleared replicas")
	game.set_physics_process(false)
	_finish.rpc(_failures)
	await _wait(0.75)
	_finish(_failures)


func _place_fixture(slot: int, x: float, z: float) -> void:
	var point := Vector3(x, 0, z)
	point.y = game.arena.terrain.get_height_at_world_pos(point) + 0.06
	game.fighters[slot].reset_round(point, game.rules.preset.spawn_yaw(slot))


func _send_stage(stage: String, point: Vector3, slot: int) -> void:
	_stage.rpc(stage, point, slot)
	if game.local_slot >= 0:
		_stage(stage, point, slot)


@rpc("authority", "call_remote", "reliable")
func _stage(stage: String, point: Vector3, slot: int) -> void:
	if stage == "move":
		await _until(func() -> bool: return game.rules.phase == Rules.Phase.LIVE and not game._awaiting_initial_motion,
			5.0, "opening starts after the client is ready")
		Input.action_press("move_forward")
		for tick in 32:
			await get_tree().physics_frame
		Input.action_press("slide_hold")
		for tick in 54:
			await get_tree().physics_frame
		Input.action_release("move_forward")
		Input.action_release("slide_hold")
		if multiplayer.is_server():
			_opening_sequences[game.local_slot] = game._seq
		else:
			_opening_done.rpc_id(1, game._seq)
		return
	if game.local_slot != slot:
		return
	if stage == "drop":
		game._return_to_lobby("test network interruption")
		await _wait(10.7)
		game._join_room("127.0.0.1", _test_port)
		return

	var direction := game.fighters[slot].view_origin().direction_to(point)
	game._look_yaw = atan2(-direction.x, -direction.z)
	game._look_pitch = asin(direction.y)
	match stage:
		"sculpt":
			game._tool = 0
			game._edges |= NetInput.SCULPT
		"harden":
			game._edges |= NetInput.HARDEN
		"fire":
			Input.action_press("sculpt_demagnetize")
			await _wait(1.17)
			Input.action_release("sculpt_demagnetize")


@rpc("any_peer", "call_remote", "reliable")
func _opening_done(sequence: int) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and game._peer_slots.has(peer):
		_opening_sequences[game._peer_slots[peer]] = sequence


func _opening_inputs_applied() -> bool:
	if _opening_sequences.size() != game.fighters.size():
		return false
	for slot: int in _opening_sequences:
		if slot != game.local_slot and game._slots[slot].ack < _opening_sequences[slot]:
			return false
	return true


func _terrain_fingerprint() -> Array:
	var terrain := game.arena.terrain
	var walls: Array = []
	for wall: VerticalMagneticWall in terrain._vertical_walls:
		walls.append([wall.position.snapped(Vector3.ONE * 0.001), wall.hardened, wall.unstable])
	return [hash(terrain.heights), hash(terrain.magnetized), hash(terrain.hardened), hash(terrain.unstable), walls]


func _published_fingerprint() -> Array:
	var terrain := game.arena.terrain
	var state := terrain.initial_state()
	var heights := terrain._baseline_heights.duplicate()
	var magnetic := terrain._baseline_magnetized.duplicate()
	var steel := PackedFloat32Array()
	var unstable := PackedFloat32Array()
	steel.resize(heights.size())
	unstable.resize(heights.size())
	var cells: PackedFloat32Array = state.cells
	for i in range(0, cells.size(), 5):
		var index := int(cells[i])
		heights[index] = cells[i + 1]
		magnetic[index] = cells[i + 2]
		steel[index] = cells[i + 3]
		unstable[index] = cells[i + 4]
	var walls: Array = []
	for row: Array in state.walls:
		walls.append([row[1].snapped(Vector3.ONE * 0.001), row[3], row[4]])
	return [hash(heights), hash(magnetic), hash(steel), hash(unstable), walls]


func _matches_published(report: Array) -> bool:
	return _fingerprints.get(report[3], []) == report[0]


@rpc("authority", "call_remote", "reliable")
func _fingerprint(version: int) -> void:
	await _until(func() -> bool: return game.arena != null and game.arena.terrain.revision >= version,
		3.0, "client reached requested terrain revision")
	if game.arena != null and game.local_slot >= 0:
		var revision := Vector2i(game.rules.epoch, game.arena.terrain.revision)
		var local := game.fighters[game.local_slot]
		_report.rpc_id(1, [_terrain_fingerprint(), local.position, game.local_slot, revision, local.health, local.shield])


@rpc("any_peer", "call_remote", "reliable")
func _report(value: Array) -> void:
	if multiplayer.is_server():
		_reports[multiplayer.get_remote_sender_id()] = value


@rpc("authority", "call_remote", "reliable")
func _finish(server_failures: int = 1) -> void:
	var server := multiplayer.is_server()
	var total := server_failures + (_failures if not server else 0)
	print("[pvp_network] %s (%s)" % ["PASS" if total == 0 else "FAIL", "server" if server else "client"])
	if not server:
		await _wait(1.0)
	get_tree().quit(int(total != 0))


func _timeout() -> void:
	printerr("[pvp_network] overall timeout")
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("[pvp_network] FAIL: ", message)


func _until(predicate: Callable, seconds: float, description: String) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while not predicate.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	_check(predicate.call(), description)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
