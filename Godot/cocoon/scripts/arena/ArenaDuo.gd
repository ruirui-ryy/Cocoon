extends ArenaStage

const DUO_PLAYER = preload("res://scripts/arena/ArenaDuoPlayer.gd")
const PLAYER_SCENE = preload("res://scenes/Player.tscn")
const TITLE_SCENE = "res://scenes/Title.tscn"
const PORT: int = 24637
const POSE_INTERVAL: float = 0.05
const TERRAIN_INTERVAL: float = 0.125
const HOST_SPAWN := Vector3(-2.0, 0.8, 15.5)
const GUEST_SPAWN := Vector3(2.0, 0.8, 15.5)
const ENEMY_COUNT: int = 3
const PYLON_POSITIONS: Array[Vector3] = [
	Vector3(0.0, 0.0, -12.5),
	Vector3(-10.8, 0.0, 6.25),
	Vector3(10.8, 0.0, 6.25),
]

var _guest_id: int = 0
var _running: bool = false
var _local_menu_open: bool = false
var _joining: bool = false
var _join_timeout: float = 0.0
var _result: String = ""
var _remote: Player
var _remote_target: Transform3D
var _guest_aim: Vector3 = Vector3.FORWARD
var _guest_radius: float = 3.0
var _guest_brush: int = 0
var _guest_input_age: float = 1.0
var _guest_eye_height: float = 1.6
var _last_local_brush: int = 0
var _pose_timer: float = 0.0
var _terrain_timer: float = 0.0
var _last_terrain: PackedByteArray
var _pending_terrain: PackedByteArray
var _enemy_views: Dictionary = {}
var _lobby: PanelContainer
var _address: LineEdit
var _message: Label
var _round_status: Label
var _crosshair: Label


func _enter_tree() -> void:
	$Player.set_script(DUO_PLAYER)


func _ready() -> void:
	hud.hide()
	ArenaModels.build_arena_architecture(arch_root)
	_build_interface()
	player.set_sand_terrain(sand)
	player.set_sound_manager(sound)
	player.reset_requested.connect(_request_rematch)
	_reset_world()
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_connection_failed)
	multiplayer.server_disconnected.connect(_server_disconnected)
	multiplayer.peer_disconnected.connect(_peer_left)
	_show_lobby("建立房间，或输入房主分享的连接地址。")


func _exit_tree() -> void:
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func _build_interface() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_round_status = Label.new()
	_round_status.position = Vector2(24, 18)
	_round_status.add_theme_font_size_override("font_size", 18)
	_round_status.add_theme_constant_override("outline_size", 6)
	layer.add_child(_round_status)
	_crosshair = Label.new()
	_crosshair.text = "+"
	_crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crosshair.add_theme_constant_override("outline_size", 5)
	layer.add_child(_crosshair)
	_crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_crosshair.position -= _crosshair.get_minimum_size() * 0.5
	_lobby = PanelContainer.new()
	layer.add_child(_lobby)
	_lobby.position = Vector2(24, 24)
	var list := VBoxContainer.new()
	list.custom_minimum_size.x = 420
	_lobby.add_child(list)
	var title := Label.new()
	title.text = "磁砂竞技场 · 双人测试"
	title.add_theme_font_size_override("font_size", 24)
	list.add_child(title)
	_message = Label.new()
	list.add_child(_message)
	_address = LineEdit.new()
	_address.text = "127.0.0.1"
	_address.placeholder_text = "IP 或域名:端口"
	_address.text_submitted.connect(func(_value: String) -> void: _join_room())
	list.add_child(_address)
	_add_button(list, "建立房间", _host_room)
	_add_button(list, "加入房间", _join_room)
	_add_button(list, "取消连接 / 关闭房间", _leave_match)
	_add_button(list, "返回主菜单", _back_to_title)


func _add_button(list: VBoxContainer, title: String, action: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.pressed.connect(action)
	list.add_child(button)


func _show_lobby(message: String) -> void:
	_message.text = message
	_lobby.show()
	_round_status.hide()
	_crosshair.hide()
	set_local_menu_open(_local_menu_open)


func set_local_menu_open(open: bool) -> void:
	_local_menu_open = open
	var can_play := _running and not open
	player.set_physics_process(can_play)
	player.set_process_unhandled_input(can_play)
	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_CAPTURED if can_play else DisplayServer.MOUSE_MODE_VISIBLE)


func _host_room() -> void:
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		return
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(PORT, 1)
	if error != OK:
		_show_lobby("建立房间失败（%s）。" % error_string(error))
		return
	multiplayer.multiplayer_peer = peer
	_show_lobby("等待另一位玩家加入。UDP 端口 %d。" % PORT)


func _join_room() -> void:
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		return
	var endpoint := _address.text.strip_edges()
	var target := _parse_endpoint(endpoint)
	if target.is_empty():
		_show_lobby("请输入 IP 或域名:端口。同机测试填 127.0.0.1。")
		return
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(target["host"], target["port"])
	if error != OK:
		_show_lobby("加入失败（%s）。" % error_string(error))
		return
	multiplayer.multiplayer_peer = peer
	_joining = true
	_join_timeout = 8.0
	_show_lobby("正在连接 %s…" % endpoint)


func _parse_endpoint(endpoint: String) -> Dictionary:
	var host := endpoint
	var port := PORT
	var separator := -1
	if endpoint.begins_with("["):
		var bracket := endpoint.find("]")
		if bracket < 0:
			return {}
		host = endpoint.substr(1, bracket - 1)
		if not host.is_valid_ip_address():
			return {}
		if bracket + 1 < endpoint.length():
			separator = bracket + 1
			if endpoint[separator] != ":":
				return {}
	elif endpoint.count(":") == 1:
		separator = endpoint.find(":")
		host = endpoint.substr(0, separator)

	if separator >= 0:
		var port_text := endpoint.substr(separator + 1)
		if not port_text.is_valid_int():
			return {}
		port = port_text.to_int()

	var hostname := RegEx.create_from_string("^[A-Za-z0-9][A-Za-z0-9.-]*$")
	if not host.is_valid_ip_address() and hostname.search(host) == null:
		return {}
	if port < 1 or port > 65535:
		return {}
	return {"host": host, "port": port}


func _on_connected() -> void:
	_guest_ready.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _guest_ready() -> void:
	if not multiplayer.is_server() or _guest_id != 0:
		return
	_guest_id = multiplayer.get_remote_sender_id()
	_start_round()
	_begin_round.rpc_id(_guest_id)


@rpc("authority", "call_remote", "reliable")
func _begin_round() -> void:
	_joining = false
	_start_round()


func _start_round() -> void:
	_reset_world()
	var hosting := multiplayer.is_server()
	sand.set_physics_process(hosting)
	player.set_checkpoint(HOST_SPAWN if hosting else GUEST_SPAWN)
	player.respawn()
	_create_teammate(GUEST_SPAWN if hosting else HOST_SPAWN)
	_lobby.hide()
	_round_status.show()
	_crosshair.show()
	_running = true
	set_local_menu_open(_local_menu_open)
	_last_terrain.clear()
	_guest_input_age = 1.0
	_last_local_brush = 0
	_pose_timer = 0.0
	_terrain_timer = TERRAIN_INTERVAL
	if hosting:
		for i: int in range(ENEMY_COUNT):
			_spawn_enemy_at_bay("jackal")


func _create_teammate(spawn: Vector3) -> void:
	_remote = PLAYER_SCENE.instantiate() as Player
	_remote.set_script(DUO_PLAYER)
	_remote.set("is_replica", true)
	_remote.process_mode = Node.PROCESS_MODE_DISABLED
	_remote.collision_layer = 0
	_remote.collision_mask = 0
	add_child(_remote)
	_remote.global_position = spawn
	_remote_target = _remote.global_transform
	var mesh := MeshInstance3D.new()
	var body := CapsuleMesh.new()
	body.radius = 0.34
	body.height = 1.64
	mesh.mesh = body
	mesh.position.y = 0.82
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.20, 0.78, 0.95)
	mesh.material_override = material
	_remote.add_child(mesh)
	var nameplate := Label3D.new()
	nameplate.text = "队友"
	nameplate.position.y = 2.1
	nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_remote.add_child(nameplate)


func _reset_world() -> void:
	for root: Node3D in [enemies_root, pylons_root]:
		for child: Node in root.get_children():
			root.remove_child(child)
			child.queue_free()
	if is_instance_valid(_remote):
		_remote.queue_free()
	_remote = null
	_enemy_views.clear()
	_pending_terrain.clear()
	_result = ""
	hp = 100.0
	total_kills = 0
	wave = 1
	_invuln_timer = 0.0
	sand.reset_terrain()
	sand.set_height_profile(_initial_arena_height)
	for i: int in range(PYLON_POSITIONS.size()):
		var point := PYLON_POSITIONS[i]
		var pylon := ArenaPylon.new()
		pylons_root.add_child(pylon)
		pylon.global_position = point
		pylon.setup("duo_%d" % i, false, sand, sound)
		pylon.set_physics_process(multiplayer.is_server())
		sand.apply_brush_raise(point + Vector3(0, 0, 2.2), 2.4, 0.16, 4.2)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F10:
		_leave_match()


func _physics_process(delta: float) -> void:
	if _joining:
		_join_timeout -= delta
		if _join_timeout <= 0.0:
			_connection_failed()
	if not _running:
		return

	var aim: Vector3 = -player.camera.global_basis.z
	var brush: int = _read_brush()
	_show_brush(aim, brush)
	_pose_timer -= delta

	if multiplayer.is_server():
		_step_host(delta, aim, brush)
	elif not _pending_terrain.is_empty():
		_apply_terrain(_pending_terrain)
		_pending_terrain.clear()

	if _pose_timer <= 0.0:
		_pose_timer = POSE_INTERVAL
		if multiplayer.is_server():
			_receive_frame.rpc_id(_guest_id, player.global_transform, _enemy_snapshot(), hp, total_kills, _result)
		else:
			_submit_input.rpc_id(1, player.global_transform, aim, player.brush_radius, brush, player.camera.global_position.y - player.global_position.y)
	var objective := _result if not _result.is_empty() else "用砂墙挡住磁豺的冲锋。把磁化的砂连到电塔可造成电击。"
	_round_status.text = "双人联机  2 / 2     队伍护盾 %d     磁豺 %d / %d\n左键抬砂 · 右键消磁 · 滚轮调笔刷 · R 房主重开 · Esc 菜单 · F10 离开\n%s" % [ceili(hp), total_kills, ENEMY_COUNT, objective]


func _process(delta: float) -> void:
	if _running and is_instance_valid(_remote):
		_remote.global_transform = _remote.global_transform.interpolate_with(_remote_target, minf(delta * 18.0, 1.0))


func _read_brush() -> int:
	if _local_menu_open or not _result.is_empty() or DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED:
		return 0
	if Input.is_action_pressed("sculpt_raise"):
		return 1
	return 2 if Input.is_action_pressed("sculpt_demagnetize") else 0


func _aim_at_sand(origin: Vector3, direction: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * player.ray_length, 3)
	query.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit if hit.get("collider") == sand else {}


func _show_brush(aim: Vector3, brush: int) -> void:
	var hit := _aim_at_sand(player.camera.global_position, aim)
	sand.update_brush_indicator(not hit.is_empty(), hit.get("position", Vector3.ZERO), player.brush_radius, brush)
	sound.set_magnetize_loop(brush == 1 and not hit.is_empty())
	sound.set_avalanche_loop(sand.active_collapse_intensity)
	if brush == 2 and _last_local_brush != 2 and not hit.is_empty():
		sound.play_demagnetize()
	_last_local_brush = brush


func _step_host(delta: float, aim: Vector3, brush: int) -> void:
	_invuln_timer = maxf(_invuln_timer - delta, 0.0)
	_guest_input_age += delta
	if _result.is_empty():
		_apply_brush(player.camera.global_position, aim, player.brush_radius, brush, delta)
		if _guest_input_age < 0.25:
			var eye := _remote_target.origin + Vector3.UP * clampf(_guest_eye_height, 0.8, 1.8)
			_apply_brush(eye, _guest_aim, _guest_radius, _guest_brush, delta)
		for enemy: ArenaJackal in enemies_root.get_children():
			enemy._player = _remote if enemy.global_position.distance_squared_to(_remote.global_position) < enemy.global_position.distance_squared_to(player.global_position) else player
	_terrain_timer -= delta
	if _terrain_timer <= 0.0:
		_terrain_timer = TERRAIN_INTERVAL
		_send_terrain()


func _apply_brush(origin: Vector3, aim: Vector3, radius: float, mode: int, delta: float) -> void:
	if mode == 0:
		return
	var hit := _aim_at_sand(origin, aim)
	if hit.is_empty():
		return
	var point: Vector3 = hit["position"]
	if mode == 1:
		sand.apply_brush_raise(point, radius, delta)
	elif sand.apply_brush_demagnetize(point, radius) > 0:
		sand.emit_demagnetize_burst(point, radius)


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _submit_input(pose: Transform3D, aim: Vector3, radius: float, brush: int, eye_height: float) -> void:
	if not multiplayer.is_server() or not _running or multiplayer.get_remote_sender_id() != _guest_id:
		return
	if not pose.is_finite() or not aim.is_finite() or not is_finite(radius) or not is_finite(eye_height) or aim.length_squared() < 0.9:
		return
	if absf(pose.origin.x) > 27.0 or absf(pose.origin.z) > 27.0 or absf(pose.origin.y) > 40.0:
		return
	_remote_target = Transform3D(Basis(Vector3.UP, pose.basis.get_euler().y), pose.origin)
	_guest_aim = aim.normalized()
	_guest_radius = clampf(radius, player.min_brush_radius, player.max_brush_radius)
	_guest_brush = clampi(brush, 0, 2)
	_guest_eye_height = eye_height
	_guest_input_age = 0.0


func _enemy_snapshot() -> Array:
	var states: Array = []
	for enemy: ArenaJackal in enemies_root.get_children():
		if not enemy.is_queued_for_deletion():
			states.append([enemy.get_instance_id(), enemy.global_transform, enemy.hp / enemy.max_hp, enemy.armor_intact])
	return states


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _receive_frame(pose: Transform3D, enemies: Array, health: float, kills: int, result: String) -> void:
	if not _running or multiplayer.is_server():
		return
	_remote_target = pose
	if health < hp:
		sound.play_hit()
	hp = health
	total_kills = kills
	_result = result
	var seen: Dictionary = {}
	for state: Array in enemies:
		var id: int = state[0]
		seen[id] = true
		if not _enemy_views.has(id):
			var view := Node3D.new()
			enemies_root.add_child(view)
			_enemy_views[id] = [view, ArenaModels.build_charger_jackal(view)]
		var entry: Array = _enemy_views[id]
		var visuals: Dictionary = entry[1]
		entry[0].global_transform = state[1]
		ArenaModels.update_overhead_bars(visuals, state[2], state[3])
		for plate: MeshInstance3D in visuals.get("armor_plates", []):
			plate.visible = state[3]
	for id: int in _enemy_views.keys():
		if not seen.has(id):
			_enemy_views[id][0].queue_free()
			_enemy_views.erase(id)


func _send_terrain() -> void:
	var data := sand.heights.to_byte_array()
	data.append_array(sand.magnetized.to_byte_array())
	data.append_array(sand.powered)
	if data != _last_terrain:
		_last_terrain = data
		_receive_terrain.rpc_id(_guest_id, data.compress(FileAccess.COMPRESSION_FASTLZ))


@rpc("authority", "call_remote", "reliable")
func _receive_terrain(compressed: PackedByteArray) -> void:
	if _running and not multiplayer.is_server():
		_pending_terrain = compressed.decompress(sand.grid_size * sand.grid_size * 9, FileAccess.COMPRESSION_FASTLZ)


func _apply_terrain(data: PackedByteArray) -> void:
	var size := sand.grid_size
	var cells := size * size
	if data.size() != cells * 9:
		return
	var heights := data.slice(0, cells * 4).to_float32_array()
	var magnetized := data.slice(cells * 4, cells * 8).to_float32_array()
	var powered := data.slice(cells * 8)
	var min_x := size
	var min_z := size
	var max_x := -1
	var max_z := -1
	for z: int in range(size):
		for x: int in range(size):
			var i := z * size + x
			if heights[i] != sand.heights[i] or magnetized[i] != sand.magnetized[i] or powered[i] != sand.powered[i]:
				min_x = mini(min_x, x)
				min_z = mini(min_z, z)
				max_x = maxi(max_x, x)
				max_z = maxi(max_z, z)
	if max_x >= min_x:
		sand.heights = heights
		sand.magnetized = magnetized
		sand.powered = powered
		sand._rebuild_mesh_region(min_x, max_x, min_z, max_z, true)


func _on_enemy_died(_enemy: Node3D, point: Vector3, _tag: String, _value: int, sand_volume: float) -> void:
	total_kills += 1
	if sand.is_within_bounds(point):
		sand.add_loose_sand_pile(point, 2.3, sand_volume)
	if total_kills >= ENEMY_COUNT and _result.is_empty():
		_result = "清场成功。房主按 R 再来一局。"


func _on_player_damaged(damage: float, _knockback: Vector3) -> void:
	if _invuln_timer > 0.0 or not _result.is_empty():
		return
	_invuln_timer = 0.85
	hp = maxf(hp - damage, 0.0)
	sound.play_hit()
	if hp <= 0.0:
		_result = "队伍护盾耗尽。房主按 R 再来一局。"
		for enemy: Node in enemies_root.get_children():
			enemy.set_physics_process(false)


func _request_rematch() -> void:
	if _running and multiplayer.is_server() and not _result.is_empty():
		_restart_duo.call_deferred()


func _restart_duo() -> void:
	if _running and _guest_id != 0:
		_start_round()
		_begin_round.rpc_id(_guest_id)


func _connection_failed() -> void:
	_close_room("连接失败。请检查连接地址，以及房间和 UDP 隧道是否开启。")


func _server_disconnected() -> void:
	_close_room("房主已断开。")


func _peer_left(id: int) -> void:
	if id == _guest_id and id != 0:
		_close_room("队友已离开，请重新建房。")


func _leave_match() -> void:
	_close_room("建立房间，或输入房主分享的连接地址。")


func _close_room(message: String) -> void:
	_running = false
	_joining = false
	_guest_id = 0
	sound.set_magnetize_loop(false)
	sound.set_avalanche_loop(0.0)
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_reset_world()
	sand.set_physics_process(true)
	_show_lobby(message)


func _back_to_title() -> void:
	_leave_match()
	get_tree().call_deferred("change_scene_to_file", TITLE_SCENE)
