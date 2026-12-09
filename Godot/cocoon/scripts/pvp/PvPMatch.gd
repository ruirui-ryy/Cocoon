extends Node3D

const Arena = preload("res://scripts/pvp/PvPArena.gd")
const Presets = preload("res://scripts/pvp/PvPMapPresets.gd")
const Fighter = preload("res://scripts/pvp/PvPPlayer.gd")
const Combat = preload("res://scripts/pvp/PvPCombat.gd")
const Terrain = preload("res://scripts/pvp/PvPTerrainSync.gd")
const NetInput = preload("res://scripts/pvp/PvPInput.gd")
const Rules = preload("res://scripts/pvp/PvPRound.gd")
const Bot = preload("res://scripts/pvp/PvPBot.gd")
const HUD = preload("res://scripts/pvp/PvPHUD.gd")
const UserSettings = preload("res://scripts/ui/UserSettings.gd")
const PhysicsConfig = preload("res://scripts/arena/ArenaPhysicsConfig.gd")
const MAPS := [preload("res://scenes/pvp/SeveredRing.tscn"), preload("res://scenes/pvp/BipolarFoundry.tscn")]
const FIGHTER := preload("res://scenes/pvp/PvPPlayer.tscn")
const DEFAULT_PORT := 24707
const PROTOCOL := 5
const RECONNECT_SECONDS := 20.0
const TIMEOUT_MS := 10000
const PEER_MIN_TIMEOUT_MS := 4000
const PEER_MAX_TIMEOUT_MS := 10000
const SNAPSHOT_INTERVAL := 3
const TERRAIN_INTERVAL := 6
const MAX_PENDING := 36
const MAX_REPLAY := 24
const INPUT_BUFFER_TICKS := 3
const INPUT_HOLD_TICKS := 9
const PAD_BOOST := 10.0
const FODDER_BOOST := 4.5
const PAD_REUSE_SECONDS := 2.5
const PAD_RADIUS := 2.3
const ROOM_PHYSICS := {
	"hardening_range": 52.0,
	"mag_gun_range": 54.0,
	"mag_gun_pull_accel": 42.0,
	"mag_gun_max_speed": 36.0,
	"mag_gun_detach_distance": 3.2,
	"mag_gun_steer_accel": 14.0,
	"blast_cone_angle_deg": 26.0,
	"kinetic_min_speed": 8.0,
	"kinetic_max_speed": 26.0,
	"kinetic_decay_rate": 0.55,
	"charge_time_max": 1.0,
	"charge_time_min": 0.15,
	"shatter_charge_threshold": 0.75,
	"cannon_cooldown": 0.70,
	"explosion_boost_enabled": true,
	"explosion_boost_strength": 12.0,
	"explosion_boost_radius": 8.0,
	"explosion_boost_steer_enabled": true,
	"explosion_boost_steer_blend": 0.28,
	"explosion_boost_control_enabled": true,
	"explosion_boost_control_duration": 0.40,
	"explosion_boost_control_mult": 2.2,
}

var arena: Arena
var rules := Rules.new()
var fighters: Array[Fighter] = []
var local_slot := -1
var _hud: HUD
var _combat: Combat
var _slots: Array[Dictionary] = []
var _peer_slots: Dictionary = {}
var _bots: Dictionary[int, Bot] = {}
var _pad_cooldowns := PackedFloat32Array()
var _unregistered: Dictionary = {}
var _enet: ENetMultiplayerPeer
var _hosting := false
var _port := DEFAULT_PORT
var _connection_deadline := 0
var _last_endpoint := ""
var _resume_token := ""
var _captured := false
var _look_yaw := 0.0
var _look_pitch := -0.14
var _tool := 1
var _edges := 0
var _smart_dragging := false
var _smart_drag := Vector2.ZERO
var _queued_drag := Vector2i.ZERO
var _seq := 0
var _tick := 0
var _last_snapshot_tick := -1
var _input_history: Array = []
var _prediction: Array = []
var _pending_snapshot: Array = []
var _terrain_cells := PackedFloat32Array()
var _terrain_queue: Array = []
var _burst_queue: Array = []
var _visual_bursts: Array[ArenaShrapnelBurst] = []
var _awaiting_initial_motion := false
var _sound: SoundManager
var _show_game_ui := true
var _previous_physics := {}


func _ready() -> void:
	Engine.time_scale = 1.0
	var config: GDScript = PhysicsConfig
	for property: String in ROOM_PHYSICS:
		_previous_physics[property] = config.get(property)
		config.set(property, ROOM_PHYSICS[property])
	UserSettings.ensure_loaded()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hud = HUD.new()
	add_child(_hud)
	_hud.host_requested.connect(_create_room)
	_hud.join_requested.connect(_join_room)
	_hud.leave_requested.connect(_leave)
	_hud.fill_bots_requested.connect(_fill_bots_and_start)
	multiplayer.peer_connected.connect(_peer_connected)
	multiplayer.peer_disconnected.connect(_peer_disconnected)
	multiplayer.connected_to_server.connect(_connected_to_server)
	multiplayer.connection_failed.connect(_connection_failed)
	multiplayer.server_disconnected.connect(_server_disconnected)
	_show_game_ui = DisplayServer.get_name() != "headless"
	if _show_game_ui:
		_sound = SoundManager.new()
		add_child(_sound)
	else:
		set_process(false)
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--pvp-host="):
			# Dedicated server. Format is --pvp-host=1v1:24707 or --pvp-host=2v2:24707.
			var options := argument.trim_prefix("--pvp-host=").split(":")
			var mode := Presets.FOUNDRY if options[0] == "2v2" else Presets.RING
			var port := int(options[1]) if options.size() == 2 else DEFAULT_PORT
			_create_room.call_deferred(mode, port, true)
			break


func _exit_tree() -> void:
	_close_peer()
	var config: GDScript = PhysicsConfig
	for property: String in _previous_physics:
		config.set(property, _previous_physics[property])


func _create_room(map_mode: int, port: int, dedicated: bool = false) -> void:
	if _enet != null or port < 1024 or port > 65535:
		return
	var peer := ENetMultiplayerPeer.new()
	var required := 4 if map_mode == Presets.FOUNDRY else 2
	# Leave spare transport slots for reconnects while ENet detects stale peers.
	var error := peer.create_server(port, required + 4, 3)
	if error != OK:
		_hud.show_message("创建失败 · UDP %d · %s" % [port, error_string(error)])
		return
	_enet = peer
	multiplayer.multiplayer_peer = peer
	_hosting = true
	_port = port
	_load_arena(map_mode)
	if not dedicated:
		_bind_slot(0, 1, "")
		_set_local_slot(0, false)
	_hud.show_room(true)
	print("PvP listening on UDP %d · %s" % [port, rules.preset.title])


func _fill_bots_and_start() -> void:
	if not _hosting or local_slot < 0 or rules.phase != Rules.Phase.WAITING:
		return
	for fighter in fighters:
		if not fighter.connected:
			fighter.is_bot = true
			fighter.connected = true
	_start_round()


func _join_room(address: String, port: int) -> void:
	if _enet != null or address.is_empty():
		return
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address, port, 3)
	if error != OK:
		_hud.show_message("加入失败 · %s" % error_string(error))
		return
	var endpoint := "%s:%d" % [address, port]
	if endpoint != _last_endpoint:
		_resume_token = Crypto.new().generate_random_bytes(16).hex_encode()
		_last_endpoint = endpoint
	_port = port
	_enet = peer
	multiplayer.multiplayer_peer = peer
	_connection_deadline = Time.get_ticks_msec() + TIMEOUT_MS
	_hud.show_message("正在连接 %s …" % endpoint)


func _connected_to_server() -> void:
	_enet.get_peer(1).set_timeout(16, PEER_MIN_TIMEOUT_MS, PEER_MAX_TIMEOUT_MS)
	_register.rpc_id(1, PROTOCOL, _resume_token)


func _connection_failed() -> void:
	_return_to_lobby("连接失败 · 检查房主地址和 UDP 端口")


func _server_disconnected() -> void:
	_return_to_lobby("已与房主断开 · 点击加入 / 重连尝试恢复席位")


func _leave() -> void:
	if _enet != null or arena != null:
		if not _hosting and _enet != null and _enet.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			_send_leave.rpc_id(1)
			multiplayer.poll()
		_return_to_lobby("已退出房间")
	else:
		get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")


func _close_peer() -> void:
	if _enet == null:
		return
	var old := _enet
	_enet = null
	multiplayer.multiplayer_peer = null
	old.close()


func _return_to_lobby(message: String) -> void:
	_close_peer()
	_hosting = false
	_connection_deadline = 0
	_assign_capture(false)
	local_slot = -1
	if is_instance_valid(arena):
		remove_child(arena)
		arena.queue_free()
		arena = null
	fighters.clear()
	_slots.clear()
	_peer_slots.clear()
	_bots.clear()
	_unregistered.clear()
	rules = Rules.new()
	_clear_prediction()
	_hud.show_room(false)
	_hud.show_message(message)


func _load_arena(map_mode: int) -> void:
	arena = MAPS[map_mode].instantiate() as Arena
	arena.authoritative = _hosting
	add_child(arena)
	rules = Rules.new()
	rules.preset = arena.preset
	for slot in rules.preset.team_size * 2:
		var fighter := FIGHTER.instantiate() as Fighter
		fighter.slot = slot
		@warning_ignore("integer_division")
		fighter.team = slot / rules.preset.team_size
		arena.add_child(fighter)
		fighter.set_sand_terrain(arena.terrain)
		fighter.reset_round(rules.preset.spawn(slot), rules.preset.spawn_yaw(slot))
		fighter.health = 0
		fighter.update_visibility()
		fighters.append(fighter)
		_slots.append({"peer": 0, "token": "", "grace": 0.0, "ack": 0, "queue": {},
			"last": [], "last_tick": 0, "gap": 0})
	if _hosting:
		_combat = Combat.new()
		_combat.terrain = arena.terrain
		_combat.fodder_killed.connect(_on_fodder_killed)
		_combat.shot.connect(_broadcast_shot)
		_combat.shrapnel_spawned.connect(_queue_shrapnel)
		_combat.hit_confirmed.connect(_confirm_shrapnel_hit)
		_combat.tool_effect.connect(_broadcast_tool)


func _set_local_slot(slot: int, capture: bool = true) -> void:
	local_slot = slot
	_look_yaw = rules.preset.spawn_yaw(slot)
	_look_pitch = -0.14
	fighters[slot].set_local_view(true)
	_assign_capture(capture)


func _assign_capture(captured: bool) -> void:
	_captured = captured
	_edges = 0
	_cancel_smart_drag()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE
	if _hud != null:
		_hud.capture_changed(captured)


func _peer_connected(peer: int) -> void:
	if _hosting:
		_enet.get_peer(peer).set_timeout(16, PEER_MIN_TIMEOUT_MS, PEER_MAX_TIMEOUT_MS)
		_unregistered[peer] = Time.get_ticks_msec() + TIMEOUT_MS


func _peer_disconnected(peer: int) -> void:
	if not _hosting:
		return
	_unregistered.erase(peer)
	if not _peer_slots.has(peer):
		return
	var slot: int = _peer_slots[peer]
	_peer_slots.erase(peer)
	_slots[slot].peer = 0
	_slots[slot].queue.clear()
	fighters[slot].connected = false
	fighters[slot].cannon_held = false
	fighters[slot].cannon_charge = 0.0
	fighters[slot].reversal_fire_buffer = 0.0
	fighters[slot].fire_locked = false
	fighters[slot].restore_tether(Vector3.INF)
	if rules.phase == Rules.Phase.WAITING:
		_slots[slot].token = ""
		fighters[slot].health = 0
		fighters[slot].update_visibility()
	else:
		_slots[slot].grace = RECONNECT_SECONDS
	print("PvP slot %d disconnected" % slot)


@rpc("any_peer", "call_remote", "reliable", 0)
func _send_leave() -> void:
	if _hosting:
		var peer := multiplayer.get_remote_sender_id()
		_peer_disconnected(peer)
		_enet.disconnect_peer(peer)


@rpc("any_peer", "call_remote", "reliable", 0)
func _register(protocol: int, token: String) -> void:
	if not _hosting:
		return
	var peer := multiplayer.get_remote_sender_id()
	if not _unregistered.has(peer):
		return
	if protocol != PROTOCOL or token.length() != 32 or not token.is_valid_hex_number(false):
		_reject.rpc_id(peer, "客户端协议版本或重连凭据无效")
		return

	var slot := _find_slot(token)
	if slot < 0:
		_reject.rpc_id(peer, "房间已满或比赛已开始")
		return
	_unregistered.erase(peer)
	var previous_peer: int = _slots[slot].peer
	if previous_peer != 0:
		# A reconnect can arrive before ENet notices the old transport is gone.
		_peer_slots.erase(previous_peer)
		_enet.disconnect_peer(previous_peer, true)
		fighters[slot].cannon_held = false
		fighters[slot].cannon_charge = 0.0
		fighters[slot].restore_tether(Vector3.INF)
	_bind_slot(slot, peer, token)
	_initialize.rpc_id(peer, arena.mode, slot, rules.state())
	_send_terrain([peer], arena.terrain.initial_state())
	_broadcast_phase()


func _find_slot(token: String) -> int:
	for index in _slots.size():
		if _slots[index].token == token:
			return index
	if rules.phase != Rules.Phase.WAITING:
		return -1
	for lane in rules.preset.team_size:
		for team in 2:
			var index := team * rules.preset.team_size + lane
			if _slots[index].peer == 0:
				return index
	return -1


func _bind_slot(slot: int, peer: int, token: String) -> void:
	if token != "":
		print("PvP slot %d %s" % [slot, "reconnected" if _slots[slot].token == token else "joined"])
	_slots[slot] = {"peer": peer, "token": token, "grace": 0.0, "ack": 0, "queue": {},
		"last": [], "last_tick": 0, "gap": 0}
	_peer_slots[peer] = slot
	fighters[slot].connected = true
	if rules.phase == Rules.Phase.WAITING:
		fighters[slot].health = Fighter.MAX_HEALTH
		fighters[slot].update_visibility()


@rpc("authority", "call_remote", "reliable", 0)
func _reject(message: String) -> void:
	_return_to_lobby(message)


@rpc("authority", "call_remote", "reliable", 0)
func _initialize(map_mode: int, slot: int, state: Array) -> void:
	_connection_deadline = 0
	_load_arena(map_mode)
	rules.apply_state(state)
	if rules.epoch > 0:
		arena.reset_fodder()
	_set_local_slot(slot)
	_awaiting_initial_motion = true
	_hud.show_room(true)


func _physics_process(delta: float) -> void:
	if arena == null:
		if _connection_deadline > 0 and Time.get_ticks_msec() >= _connection_deadline:
			_return_to_lobby("连接超时 · 请核对地址和 UDP 端口")
		return

	_tick += 1
	if _hosting:
		_server_tick(delta)
	else:
		_client_tick(delta)
	if not _show_game_ui:
		return
	var local: Fighter = fighters[local_slot] if local_slot >= 0 else null
	if local != null:
		if local.health > 0 and not local.camera.current:
			local.camera.make_current()
		elif local.health == 0 and not arena.overlook.current:
			arena.overlook.make_current()
	arena.set_core(rules.core_active(), rules.core_team)
	var connected := 0
	var bots := 0
	for fighter in fighters:
		connected += int(fighter.connected)
		bots += int(fighter.is_bot)
	_hud.update_match(rules, local, connected - bots, bots, _port, _captured, _tool, _hosting)


func _process(delta: float) -> void:
	if arena == null:
		return
	arena.render_fodder(delta)
	for fighter in fighters:
		if fighter.slot == local_slot:
			fighter.render_local(delta, _look_pitch)
		elif not _hosting:
			fighter.render_remote(delta)
		else:
			fighter.render_authoritative()


func _server_tick(delta: float) -> void:
	for peer: int in _unregistered.keys():
		if Time.get_ticks_msec() >= _unregistered[peer]:
			_unregistered.erase(peer)
			_enet.disconnect_peer(peer)
	_update_absences(delta)
	match rules.phase:
		Rules.Phase.WAITING:
			if _peer_slots.size() == fighters.size():
				_start_round()
		Rules.Phase.COUNTDOWN:
			rules.seconds = maxf(0.0, rules.seconds - delta)
			if rules.seconds <= 0.0:
				rules.start_live()
				_broadcast_phase()
		Rules.Phase.LIVE:
			var local := _sample_input() if local_slot >= 0 else []
			arena.terrain.advance(delta)
			arena.update_boost_points()
			arena.advance_fodder(fighters, delta)
			var commands: Array[Array] = []
			for slot in fighters.size():
				var fighter := fighters[slot]
				var command := local
				if fighter.is_bot:
					if fighter.health > 0:
						command = _bots[slot].sample(fighter, fighters, arena.terrain, rules.core_active(), delta)
				elif slot != local_slot:
					command = _consume_input(slot)
				commands.append(command)
				if fighter.health <= 0:
					continue
				fighter.advance_shield(delta)
				var from := fighter.global_position
				fighter.update_tether(command)
				fighter.simulate(command, delta)
				_check_boost_point(fighter, from, delta)
				if fighter.global_position.y < -17.0 or absf(fighter.global_position.x) > arena.preset.half_size.x + 4.0 \
					or absf(fighter.global_position.z) > arena.preset.half_size.y + 4.0:
					fighter.eliminate()
			for offset in fighters.size():
				var slot := (_tick + offset) % fighters.size()
				var fighter := fighters[slot]
				if fighter.connected and fighter.health > 0:
					_combat.tick_tools(fighter, commands[slot], delta)
			_combat.advance_shrapnel(delta)
			rules.step_live(delta, fighters)
			if rules.phase != Rules.Phase.LIVE:
				_broadcast_phase()
		Rules.Phase.INTERMISSION:
			rules.seconds = maxf(0.0, rules.seconds - delta)
			if rules.seconds <= 0.0:
				_start_round()

	if _tick % TERRAIN_INTERVAL == 0:
		var changed := arena.terrain.collect_changes()
		if not changed.is_empty():
			_send_terrain(_remote_peers(), changed)
		_flush_shrapnel_events()
	if _tick % SNAPSHOT_INTERVAL == 0:
		_send_snapshots()


func _check_boost_point(fighter: Fighter, from: Vector3, delta: float) -> void:
	var slot := fighter.slot
	_pad_cooldowns[slot] = maxf(0.0, _pad_cooldowns[slot] - delta)
	var travel := (fighter.global_position - from).slide(Vector3.UP)
	if not fighter.connected or _pad_cooldowns[slot] > 0.0 or travel.length_squared() < 0.0001:
		return
	var start := from + Vector3.UP * 0.8
	var end := fighter.global_position + Vector3.UP * 0.8
	for center in arena.boost_centers:
		if start.distance_squared_to(center) <= PAD_RADIUS * PAD_RADIUS:
			continue
		var near := Geometry3D.get_closest_point_to_segment(center, start, end)
		if near.distance_squared_to(center) <= PAD_RADIUS * PAD_RADIUS:
			_pad_cooldowns[slot] = PAD_REUSE_SECONDS
			_grant_boost(fighter, PAD_BOOST, travel, true, center)
			return


func _on_fodder_killed(fighter: Fighter) -> void:
	var forward := fighter.view_direction().slide(Vector3.UP)
	_grant_boost(fighter, FODDER_BOOST, forward, false, fighter.global_position)


func _grant_boost(fighter: Fighter, bonus: float, direction: Vector3, pad: bool, at: Vector3) -> void:
	var before := fighter.velocity.slide(Vector3.UP).length()
	fighter.add_speed_boost(bonus, direction)
	var gain := fighter.velocity.slide(Vector3.UP).length() - before
	if gain <= 0.0:
		return
	_play_boost(rules.epoch, fighter.slot, gain, pad, at)
	for peer: int in _remote_peers():
		_play_boost.rpc_id(peer, rules.epoch, fighter.slot, gain, pad, at)


@rpc("authority", "call_remote", "reliable", 0)
func _play_boost(epoch: int, slot: int, gain: float, pad: bool, at: Vector3) -> void:
	if arena == null or epoch != rules.epoch or not _show_game_ui:
		return
	if pad:
		ArenaVFX.spawn_shockwave_ring(arena, at, 3.2, Color(0.30, 1.0, 0.47), 0.32, Vector3.UP)
	if slot == local_slot:
		_hud.notify_boost(gain, pad)
		if _sound != null:
			_sound.play_ring_boost()


func _update_absences(delta: float) -> void:
	if rules.phase == Rules.Phase.WAITING or rules.phase == Rules.Phase.FINISHED:
		return
	var available := Vector2i.ZERO
	for slot in _slots.size():
		var state := _slots[slot]
		if fighters[slot].is_bot:
			available[fighters[slot].team] += 1
			continue
		if state.peer == 0 and state.grace > 0.0:
			state.grace = maxf(0.0, state.grace - delta)
			if state.grace <= 0.0 and fighters[slot].health > 0:
				fighters[slot].eliminate()
		if state.peer != 0 or state.grace > 0.0:
			available[fighters[slot].team] += 1
	if available.x == 0 and available.y == 0:
		rules.phase = Rules.Phase.FINISHED
		rules.reason = "所有玩家重连超时"
		_broadcast_phase()
	elif available.x == 0 or available.y == 0:
		rules.forfeit(0 if available.y == 0 else 1)
		_broadcast_phase()


func _start_round() -> void:
	rules.start_round()
	_reset_round()
	for slot in fighters.size():
		var state := _slots[slot]
		state.ack = 0
		state.last = []
		state.queue.clear()
		state.gap = 0
		if fighters[slot].is_bot:
			_bots[slot] = Bot.new()
		elif state.peer == 0 and state.grace <= 0.0:
			fighters[slot].eliminate()
	if rules.epoch == 1 and local_slot >= 0:
		_assign_capture(true)
	_broadcast_phase()


func _reset_round() -> void:
	_clear_prediction()
	if _hosting:
		_combat.clear_shrapnel()
	arena.terrain.restore_preset(_hosting)
	arena.update_boost_points()
	arena.reset_fodder()
	_pad_cooldowns.resize(fighters.size())
	_pad_cooldowns.fill(0.0)
	for slot in fighters.size():
		fighters[slot].reset_round(rules.preset.spawn(slot), rules.preset.spawn_yaw(slot))
	if local_slot >= 0:
		_look_yaw = rules.preset.spawn_yaw(local_slot)
		_look_pitch = -0.14
		_tool = 1


func _clear_prediction() -> void:
	_seq = 0
	_edges = 0
	_cancel_smart_drag()
	_last_snapshot_tick = -1
	_input_history.clear()
	_prediction.clear()
	_pending_snapshot.clear()
	_terrain_cells.clear()
	_terrain_queue.clear()
	_clear_shrapnel_visuals()


func _clear_shrapnel_visuals() -> void:
	_burst_queue.clear()
	for burst in _visual_bursts:
		if is_instance_valid(burst):
			burst.hide()
			burst.set_physics_process(false)
			burst.queue_free()
	_visual_bursts.clear()


func _remote_peers() -> Array:
	var peers := _peer_slots.keys()
	peers.erase(1)
	return peers


func _broadcast_phase() -> void:
	if rules.phase in [Rules.Phase.INTERMISSION, Rules.Phase.FINISHED]:
		_cancel_smart_drag()
		_combat.clear_shrapnel()
	if rules.phase == Rules.Phase.FINISHED:
		_assign_capture(false)
	for peer: int in _remote_peers():
		_sync_phase.rpc_id(peer, rules.state())


@rpc("authority", "call_remote", "reliable", 0)
func _sync_phase(state: Array) -> void:
	if arena == null:
		return
	var previous_epoch := rules.epoch
	rules.apply_state(state)
	if previous_epoch != rules.epoch:
		_reset_round()
	elif rules.phase != Rules.Phase.LIVE:
		_cancel_smart_drag()
	if rules.phase == Rules.Phase.FINISHED:
		_assign_capture(false)


func _consume_input(slot: int) -> Array:
	var state := _slots[slot]
	var fighter := fighters[slot]
	var queue: Dictionary = state.queue
	# Build a two-tick cushion on start and resume. Immediate local prediction hides it.
	var fresh_stream: bool = state.last.is_empty() or _tick - int(state.last_tick) > INPUT_HOLD_TICKS
	if not fresh_stream or queue.size() >= INPUT_BUFFER_TICKS:
		if queue.has(state.ack + 1):
			return _ack_input(state, state.ack + 1)
		if not queue.is_empty():
			state.gap += 1
			if state.gap >= INPUT_BUFFER_TICKS:
				return _ack_input(state, queue.keys().min())
	if state.peer != 0 and not state.last.is_empty() and _tick - int(state.last_tick) <= INPUT_HOLD_TICKS:
		var repeated: Array = state.last.duplicate()
		repeated[4] = int(repeated[4]) & NetInput.HELD
		return repeated
	# A timed-out stream cannot implicitly fire a charged shot.
	fighter.cannon_held = false
	fighter.cannon_charge = 0.0
	return [state.ack, Vector2.ZERO, fighter.rotation.y, fighter.view_pitch(), 0, 1]


func _ack_input(state: Dictionary, seq: int) -> Array:
	var found: Array = state.queue[seq]
	state.queue.erase(seq)
	state.ack = seq
	state.last = found
	state.last_tick = _tick
	state.gap = 0
	return found


@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _submit_inputs(epoch: int, data: PackedByteArray) -> void:
	if not _hosting or rules.phase != Rules.Phase.LIVE or epoch != rules.epoch:
		return
	var stride := NetInput.COMMAND_BYTES
	if data.size() > NetInput.HISTORY * stride or data.size() % stride != 0:
		return
	var peer := multiplayer.get_remote_sender_id()
	if not _peer_slots.has(peer):
		return
	var state := _slots[_peer_slots[peer]]
	var queue: Dictionary = state.queue
	for at in range(0, data.size(), stride):
		if queue.size() >= MAX_PENDING:
			break
		var sequence := data.decode_u32(at)
		if sequence <= state.ack or queue.has(sequence):
			continue
		# Keep the reorder queue bounded. A later sequence can recover after an outage.
		if sequence <= mini(int(state.ack) + 36000, 2000000000):
			var command := NetInput.decode_command(data, at)
			if not command.is_empty():
				queue[sequence] = command


func _send_snapshots() -> void:
	var peers := _remote_peers()
	if peers.is_empty():
		return
	var rows: Array = []
	for fighter in fighters:
		rows.append([fighter.slot, fighter.global_position, fighter.velocity, fighter.rotation.y,
			fighter.view_pitch(), fighter.health, fighter.connected, fighter.cannon_charge,
			fighter.wall_charges, fighter.tether_anchor(), fighter.cannon_held, fighter.is_bot, fighter.shield])
	var mob_rows := arena.fodder_snapshot()
	for peer: int in peers:
		var slot: int = _peer_slots[peer]
		var snapshot := [rules.epoch, _tick, arena.terrain.revision, _slots[slot].ack, rules.state(),
			rows, fighters[slot].movement_state(), mob_rows]
		_receive_snapshot.rpc_id(peer, snapshot)


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _receive_snapshot(snapshot: Array) -> void:
	if arena == null or snapshot[0] != rules.epoch or snapshot[1] <= _last_snapshot_tick:
		return
	_pending_snapshot = snapshot
	# Input acknowledgement is independent of whether the matching terrain has arrived.
	while not _input_history.is_empty() and _input_history[0][0] <= snapshot[3]:
		_input_history.pop_front()


func _client_tick(delta: float) -> void:
	if not _terrain_queue.is_empty():
		var cells := PackedFloat32Array()
		for update: Array in _terrain_queue:
			cells.append_array(update[1])
		var latest: Array = _terrain_queue.back()
		arena.terrain.apply_state(latest[0], cells, latest[2])
		arena.update_boost_points()
		_terrain_queue.clear()
	_show_shrapnel_events()
	if not _pending_snapshot.is_empty() and _pending_snapshot[2] <= arena.terrain.revision:
		_apply_snapshot(_pending_snapshot, delta)
		_pending_snapshot = []
	if rules.phase != Rules.Phase.LIVE or local_slot < 0 or _awaiting_initial_motion:
		return
	var command := _sample_input()
	_input_history.append(command)
	if _input_history.size() > NetInput.HISTORY:
		_input_history.pop_front()
	_submit_inputs.rpc_id(1, rules.epoch, NetInput.encode(_input_history))
	var local := fighters[local_slot]
	if local.health > 0:
		_predict(local, command, delta)
		_prediction.append(command)
		if _prediction.size() > MAX_PENDING + MAX_REPLAY:
			_prediction.pop_front()


func _apply_snapshot(snapshot: Array, delta: float) -> void:
	_last_snapshot_tick = snapshot[1]
	if snapshot.size() > 7:
		arena.apply_fodder_snapshot(snapshot[7])
	var current_phase: int = rules.phase
	if current_phase == snapshot[4][0]:
		rules.apply_state(snapshot[4])
	for row: Array in snapshot[5]:
		var fighter := fighters[row[0]]
		fighter.health = row[5]
		fighter.connected = row[6]
		fighter.cannon_charge = row[7]
		fighter.wall_charges = row[8]
		fighter.cannon_held = row[10]
		fighter.is_bot = row[11]
		fighter.shield = row[12]
		fighter.update_visibility()
		if fighter.slot != local_slot:
			fighter.set_remote_target(row)
			continue
		fighter.restore_movement(row, snapshot[6])
		if _awaiting_initial_motion:
			_look_yaw = row[3]
			_look_pitch = row[4]
			_awaiting_initial_motion = false
		while not _prediction.is_empty() and _prediction[0][0] <= snapshot[3]:
			_prediction.pop_front()
		if fighter.health > 0 and current_phase == Rules.Phase.LIVE:
			for i in range(maxi(0, _prediction.size() - MAX_REPLAY), _prediction.size()):
				_predict(fighter, _prediction[i], delta)


func _predict(fighter: Fighter, command: Array, delta: float) -> void:
	fighter.update_tether(command)
	fighter.simulate(command, delta)


func _send_terrain(peers: Array, state: Dictionary) -> void:
	if peers.is_empty():
		return
	var cells: PackedFloat32Array = state.cells
	var chunk_size := Terrain.CELLS_PER_CHUNK * Terrain.CELL_FIELDS
	for index in range(0, cells.size(), chunk_size):
		var chunk := Terrain.encode_chunk(cells, index, mini(index + chunk_size, cells.size()))
		for peer: int in peers:
			_receive_terrain_chunk.rpc_id(peer, rules.epoch, chunk)
	for peer: int in peers:
		_finish_terrain_update.rpc_id(peer, rules.epoch, arena.terrain.revision, state.walls)


@rpc("authority", "call_remote", "reliable", 0)
func _receive_terrain_chunk(epoch: int, data: PackedByteArray) -> void:
	if arena != null and epoch == rules.epoch:
		Terrain.decode_chunk(data, _terrain_cells)


@rpc("authority", "call_remote", "reliable", 0)
func _finish_terrain_update(epoch: int, version: int, walls: Array) -> void:
	if arena != null and epoch == rules.epoch:
		_terrain_queue.append([version, _terrain_cells, walls])
		_terrain_cells = PackedFloat32Array()


func _sample_input() -> Array:
	_seq += 1
	var direction := Vector2.ZERO
	var flags := 0
	if _captured:
		direction = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		flags = _edges
		if Input.is_action_pressed("slide_hold"):
			flags |= NetInput.SLIDE
		if Input.is_action_pressed("sculpt_demagnetize"):
			flags |= NetInput.FIRE
		if Input.is_action_pressed("arena_magnetic"):
			flags |= NetInput.TETHER
	var drag := _queued_drag
	_queued_drag = Vector2i.ZERO
	_edges = 0
	return [_seq, direction, _look_yaw, _look_pitch, flags, _tool, drag]


func _cancel_smart_drag() -> void:
	_smart_dragging = false
	_smart_drag = Vector2.ZERO
	_queued_drag = Vector2i.ZERO


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("sculpt_slowmo"):
		get_viewport().set_input_as_handled()
		return
	if arena == null or local_slot < 0 or (_hosting and rules.phase == Rules.Phase.WAITING):
		return
	if event.is_action_pressed("ui_cancel"):
		_assign_capture(not _captured)
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if not _captured:
			_assign_capture(true)
			return
	if not _captured:
		return
	if event.is_action_pressed("sculpt_demagnetize") and not event.is_echo() and rules.phase == Rules.Phase.LIVE:
		_edges |= NetInput.FIRE_PRESS
		if _smart_dragging:
			_cancel_smart_drag()
	if event is InputEventMouseMotion:
		if _smart_dragging:
			var bound := Vector2.ONE * NetInput.MAX_DRAG_PIXELS
			_smart_drag = (_smart_drag + event.relative).clamp(-bound, bound)
			return
		var sensitivity := UserSettings.mouse_sensitivity
		var y_sign := -1.0 if UserSettings.invert_y else 1.0
		_look_yaw = wrapf(_look_yaw - event.relative.x * sensitivity, -PI, PI)
		_look_pitch = clampf(_look_pitch - event.relative.y * sensitivity * y_sign, -1.48, 1.48)
		fighters[local_slot].rotation.y = _look_yaw
	if event.is_action_pressed("jump") and not event.is_echo():
		_edges |= NetInput.JUMP
	if rules.phase == Rules.Phase.LIVE:
		if event.is_action_pressed("sculpt_raise") and not event.is_echo():
			if _tool == NetInput.SMART:
				_smart_dragging = true
				_smart_drag = Vector2.ZERO
			else:
				_edges |= NetInput.SCULPT
		elif _smart_dragging and event.is_action_released("sculpt_raise"):
			_queued_drag = Vector2i(_smart_drag.round())
			_smart_dragging = false
			_edges |= NetInput.SCULPT
	if event.is_action_pressed("arena_hardening") and not event.is_echo():
		_edges |= NetInput.HARDEN
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1, KEY_2, KEY_3, KEY_0, KEY_QUOTELEFT:
				_cancel_smart_drag()
				_edges &= ~NetInput.SCULPT
				_tool = NetInput.SMART if event.physical_keycode in [KEY_0, KEY_QUOTELEFT] else int(event.physical_keycode) - int(KEY_1)
			KEY_F:
				_edges |= NetInput.DEMAG


func _broadcast_shot(slot: int, from: Vector3, to: Vector3, charge: float) -> void:
	_play_shot(slot, from, to, charge)
	for peer: int in _remote_peers():
		_play_shot.rpc_id(peer, slot, from, to, charge)


@rpc("authority", "call_remote", "unreliable", 1)
func _play_shot(slot: int, from: Vector3, to: Vector3, charge: float) -> void:
	if arena == null or not _show_game_ui:
		return
	ArenaVFX.spawn_detonation_beam(arena, from, to, Color(0.32, 0.91, 1.0))
	ArenaVFX.spawn_shockwave_ring(arena, to, 1.3 + charge * 1.8, Color(0.32, 0.91, 1.0), 0.25)
	if slot == local_slot:
		fighters[slot].trigger_shoulder_recoil(maxf(0.25, charge))
		if _sound != null:
			_sound.play_throw()


func _queue_shrapnel(slot: int, at: Vector3, forward: Vector3, charge: float) -> void:
	_burst_queue.append([slot, at, forward, charge])


func _flush_shrapnel_events() -> void:
	if _burst_queue.is_empty():
		return
	for peer: int in _remote_peers():
		_receive_shrapnel.rpc_id(peer, rules.epoch, _burst_queue)
	_burst_queue.clear()


@rpc("authority", "call_remote", "reliable", 0)
func _receive_shrapnel(epoch: int, bursts: Array) -> void:
	if arena != null and epoch == rules.epoch and _show_game_ui:
		_burst_queue.append_array(bursts)


func _show_shrapnel_events() -> void:
	if _burst_queue.is_empty():
		return
	for index in range(_visual_bursts.size() - 1, -1, -1):
		if not is_instance_valid(_visual_bursts[index]):
			_visual_bursts.remove_at(index)
	for event: Array in _burst_queue:
		_visual_bursts.append(ArenaShrapnelBurst.aimed_burst(arena, arena.terrain, event[1], event[2], event[3], fighters[event[0]]))
	_burst_queue.clear()


func _confirm_shrapnel_hit(slot: int, hits: int) -> void:
	if slot == local_slot:
		_play_shrapnel_hit(rules.epoch, hits)
	for peer: int in _remote_peers():
		if _peer_slots[peer] == slot:
			_play_shrapnel_hit.rpc_id(peer, rules.epoch, hits)
			break


@rpc("authority", "call_remote", "reliable", 0)
func _play_shrapnel_hit(epoch: int, hits: int) -> void:
	if arena != null and epoch == rules.epoch and _show_game_ui:
		_hud.notify_hit(hits)
		if _sound != null:
			_sound.play_hit_confirm(hits)


func _broadcast_tool(at: Vector3, kind: int) -> void:
	_play_tool(at, kind)
	for peer: int in _remote_peers():
		_play_tool.rpc_id(peer, at, kind)


@rpc("authority", "call_remote", "unreliable", 1)
func _play_tool(at: Vector3, kind: int) -> void:
	if arena != null and DisplayServer.get_name() != "headless":
		if kind == 6:
			ArenaVFX.spawn_shockwave_ring(arena, at, 2.2, Color(0.70, 0.92, 1.0), 0.25)
			ArenaVFX.spawn_enemy_hit_sparks(arena, at, Vector3.UP, Color(0.54, 0.87, 1.0), 14)
			return
		var tint := Color(0.93, 0.65, 0.32) if kind in [3, 5] else Color(0.26, 0.90, 1.0)
		ArenaVFX.spawn_shockwave_ring(arena, at + Vector3.UP * 0.12, 3.1, tint, 0.32, Vector3.UP)
