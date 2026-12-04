extends ArenaStage

const UI = preload("res://scripts/CocoonUI.gd")
const DUO_PLAYER = preload("res://scripts/arena/ArenaDuoPlayer.gd")
const PLAYER_SCENE = preload("res://scenes/Player.tscn")
const TITLE_SCENE = "res://scenes/Title.tscn"
const PORT: int = 24637
const POSE_INTERVAL: float = 0.05
const TERRAIN_INTERVAL: float = 0.125
const TERRAIN_ROW_HEADER: int = 2
const REPLICA_FOLLOW_RATE: float = 24.0
const PROFILE_WINDOW_USEC: int = 5_000_000
const HOST_SPAWN := Vector3(-2.0, 0.8, 15.5)
const GUEST_SPAWN := Vector3(2.0, 0.8, 15.5)
const ENEMY_COUNT: int = 3
const PYLON_POSITIONS: Array[Vector3] = [
	Vector3(0.0, 0.0, -12.5),
	Vector3(-10.8, 0.0, 6.25),
	Vector3(10.8, 0.0, 6.25),
]

var _guest_id: int = 0
var _round_id: int = 0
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
var _pending_terrain: Array[Array] = []
var _profile_enabled := "--duo-profile" in OS.get_cmdline_user_args()
var _profile_frames: Array[float] = []
var _profile_last_frame: int = 0
var _profile_start: int = 0
var _profile_terrain_usec: int = 0
var _profile_decode_usec: int = 0
var _profile_mesh_usec: int = 0
var _profile_terrain_bytes: int = 0
var _profile_terrain_packets: int = 0
var _last_shield: int = -1
var _last_kills: int = -1
var _last_controller_hint: bool = false
var _last_result: String = ""
var _last_sent_brush: int = 0
var _enemy_views: Dictionary = {}
var _duo_pylons: Array[ArenaPylon] = []
var _lobby: PanelContainer
var _address: LineEdit
var _message: Label
var _lobby_actions: VBoxContainer
var _host_button: Button
var _join_button: Button
var _edit_button: Button
var _cancel_button: Button
var _keypad: VBoxContainer
var _keypad_value: Label
var _keypad_first: Button
var _round_hud: Control
var _lobby_scrim: ColorRect
var _kills_text: Label
var _shield_text: Label
var _shield_meter: ProgressBar
var _objective_text: Label
var _controls_text: Label
var _brush_text: Label
var _last_radius: float = -1.0


func _enter_tree() -> void:
	$Player.set_script(DUO_PLAYER)


func _ready() -> void:
	hud.hide()
	ArenaModels.build_arena_architecture(arch_root)
	_build_interface()
	GameState.input_method_changed.connect(func(_gamepad: bool) -> void: _last_shield = -1)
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
	var canvas := UI.root(layer)
	_round_hud = UI.root(canvas)
	_build_round_hud()
	_lobby_scrim = ColorRect.new()
	_lobby_scrim.color = UI.SCRIM
	_lobby_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_lobby_scrim)
	_lobby_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_lobby_scrim.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lobby = UI.panel(UI.TEAL, 24.0)
	center.add_child(_lobby)
	var list := VBoxContainer.new()
	list.custom_minimum_size.x = 440
	list.add_theme_constant_override("separation", 10)
	_lobby.add_child(list)

	list.add_child(UI.label("磁砂竞技场", 15, UI.TEAL))
	list.add_child(UI.label("双人联机", 34))
	var status_card := UI.panel(UI.EDGE, 12.0)
	list.add_child(status_card)
	_message = UI.label("", 15, UI.MUTED)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_card.add_child(_message)
	_lobby_actions = VBoxContainer.new()
	_lobby_actions.add_theme_constant_override("separation", 7)
	list.add_child(_lobby_actions)
	_host_button = _add_button(_lobby_actions, "建立房间", _host_room)
	_lobby_actions.add_child(UI.label("房主地址", 13, UI.MUTED))
	_address = LineEdit.new()
	_address.custom_minimum_size.y = 42.0
	_address.text = "127.0.0.1"
	_address.placeholder_text = "IP 或域名:端口"
	_address.text_submitted.connect(func(_value: String) -> void: _join_room())
	_lobby_actions.add_child(_address)
	_edit_button = _add_button(_lobby_actions, "用数字键盘输入 IP", _open_keypad)
	_join_button = _add_button(_lobby_actions, "加入房间", _join_room)
	UI.emphasize(_join_button)
	_cancel_button = _add_button(_lobby_actions, "取消连接 / 关闭房间", leave_room)
	_add_button(_lobby_actions, "返回主菜单", _back_to_title)

	_keypad = VBoxContainer.new()
	_keypad.hide()
	_keypad.add_theme_constant_override("separation", 7)
	list.add_child(_keypad)
	_keypad_value = UI.label("", 26, UI.TEAL)
	_keypad_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_keypad.add_child(_keypad_value)
	var keys := GridContainer.new()
	keys.columns = 3
	keys.add_theme_constant_override("h_separation", 6)
	keys.add_theme_constant_override("v_separation", 6)
	_keypad.add_child(keys)
	for digit: String in ["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0", ":"]:
		var key := _add_button(keys, digit, _append_address_key.bind(digit))
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if _keypad_first == null:
			_keypad_first = key
	var edit_row := HBoxContainer.new()
	_keypad.add_child(edit_row)
	var backspace := _add_button(edit_row, "退格", func() -> void: _keypad_value.text = _keypad_value.text.left(-1))
	var clear := _add_button(edit_row, "清空", func() -> void: _keypad_value.text = "")
	backspace.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clear.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.emphasize(_add_button(_keypad, "使用此地址", _close_keypad.bind(true)))
	_add_button(_keypad, "取消", _close_keypad.bind(false))


func _build_round_hud() -> void:
	var shield_card := UI.panel()
	_round_hud.add_child(shield_card)
	shield_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	UI.anchor(shield_card, 0.0, 1.0, 0.0, 1.0, Vector4(26, -122, 270, -20))
	var shield_stack := VBoxContainer.new()
	shield_card.add_child(shield_stack)
	shield_stack.add_child(UI.label("队伍护盾", 14, UI.MUTED))
	_shield_text = UI.label("", 25)
	shield_stack.add_child(_shield_text)
	_shield_meter = UI.shield_meter()
	shield_stack.add_child(_shield_meter)

	var status_card := UI.panel()
	_round_hud.add_child(status_card)
	UI.anchor(status_card, 0.5, 0.0, 0.5, 0.0, Vector4(-123, 24, 123, 24))
	var status := VBoxContainer.new()
	status_card.add_child(status)
	status.add_child(UI.label("双人联机  2 / 2", 14, UI.TEAL))
	_kills_text = UI.label("", 23)
	status.add_child(_kills_text)
	_brush_text = UI.label("", 14, UI.MUTED)
	status.add_child(_brush_text)

	UI.reticle(_round_hud)
	var briefing := UI.panel()
	briefing.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_round_hud.add_child(briefing)
	UI.anchor(briefing, 0.25, 1.0, 0.75, 1.0, Vector4(0, -98, 0, -20))
	var briefing_stack := VBoxContainer.new()
	briefing_stack.add_theme_constant_override("separation", 6)
	briefing.add_child(briefing_stack)
	_objective_text = UI.label("", 17, UI.TEAL)
	_objective_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	briefing_stack.add_child(_objective_text)
	_controls_text = UI.label("", 14, UI.MUTED)
	_controls_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	briefing_stack.add_child(_controls_text)


func _add_button(list: Container, title: String, action: Callable) -> Button:
	var button := UI.button(title)
	button.pressed.connect(action)
	list.add_child(button)
	return button


func _open_keypad() -> void:
	_keypad_value.text = ""
	_lobby_actions.hide()
	_keypad.show()
	_keypad_first.grab_focus()


func _append_address_key(digit: String) -> void:
	if _keypad_value.text.length() < 21:
		_keypad_value.text += digit


func _close_keypad(use_address: bool) -> void:
	if use_address:
		if _parse_endpoint(_keypad_value.text).is_empty() or not _keypad_value.text.get_slice(":", 0).is_valid_ip_address():
			_message.text = "请输入完整的 IPv4 地址，可加端口。"
			return
		_address.text = _keypad_value.text
		_message.text = "地址已填写，可以加入房间。"
	else:
		_message.text = "建立房间，或输入房主分享的连接地址。"
	_keypad.hide()
	_lobby_actions.show()
	if use_address:
		_join_button.grab_focus()
	else:
		_edit_button.grab_focus()


func handle_menu_back(event: InputEvent) -> bool:
	if not _lobby.visible:
		return false
	if _keypad.visible:
		_close_keypad(false)
		return true
	if not event is InputEventJoypadButton:
		return false
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		leave_room()
	else:
		_back_to_title()
	return true


func _show_lobby(message: String) -> void:
	_message.text = message
	_keypad.hide()
	_lobby_actions.show()
	_lobby.show()
	_lobby_scrim.show()
	var has_peer := multiplayer.multiplayer_peer is ENetMultiplayerPeer
	_host_button.disabled = has_peer
	_join_button.disabled = has_peer
	_edit_button.disabled = has_peer
	_address.editable = not has_peer
	_address.focus_mode = Control.FOCUS_NONE if has_peer else Control.FOCUS_ALL
	_cancel_button.disabled = not has_peer
	_round_hud.hide()
	set_local_menu_open(_local_menu_open)


func set_local_menu_open(open: bool) -> void:
	_local_menu_open = open
	var can_play := _running and not open
	player.set_physics_process(can_play)
	player.set_process_unhandled_input(can_play)
	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_CAPTURED if can_play else DisplayServer.MOUSE_MODE_VISIBLE)
	if not open and _lobby.visible:
		if _keypad.visible:
			_keypad_first.grab_focus()
		elif _cancel_button.disabled:
			_host_button.grab_focus()
		else:
			_cancel_button.grab_focus()


func _host_room() -> void:
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		return
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(PORT, 1)
	if error != OK:
		_show_lobby("建立房间失败（%s）。" % error_string(error))
		return
	multiplayer.multiplayer_peer = peer
	var addresses := PackedStringArray()
	for address: String in IP.get_local_addresses():
		if address.is_valid_ip_address() and "." in address and not ":" in address and not address.begins_with("127.") and not address.begins_with("169.254."):
			addresses.append(address)
	var shared := "UDP 端口 %d" % PORT
	if not addresses.is_empty():
		shared = "本机地址 " + " / ".join(addresses) + "  ·  UDP %d" % PORT
	_show_lobby("等待另一位玩家加入。\n%s" % shared)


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
	_restart_duo()


@rpc("authority", "call_remote", "reliable")
func _begin_round(round_id: int) -> void:
	_joining = false
	_round_id = round_id
	_start_round()


func _start_round() -> void:
	_reset_world()
	var hosting := multiplayer.is_server()
	sand.set_physics_process(hosting)
	player.set_checkpoint(HOST_SPAWN if hosting else GUEST_SPAWN)
	player.respawn()
	_create_teammate(GUEST_SPAWN if hosting else HOST_SPAWN)
	_lobby.hide()
	_lobby_scrim.hide()
	_round_hud.show()
	_running = true
	set_local_menu_open(_local_menu_open)
	_last_terrain.clear()
	_guest_input_age = 1.0
	_last_local_brush = 0
	_last_sent_brush = 0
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
	nameplate.font_size = 28
	nameplate.modulate = UI.TEAL
	UI.world_text(nameplate)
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
	_duo_pylons.clear()
	_pending_terrain.clear()
	_last_shield = -1
	_last_radius = -1.0
	_profile_start = 0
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
		_duo_pylons.append(pylon)
		pylon.set_physics_process(multiplayer.is_server())
		sand.apply_brush_raise(point + Vector3(0, 0, 2.2), 2.4, 0.16, 4.2)


func _unhandled_input(event: InputEvent) -> void:
	if not _local_menu_open and event.is_action_pressed("leave_duo"):
		leave_room()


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
		_apply_terrain()

	if _pose_timer <= 0.0 or (not multiplayer.is_server() and brush != _last_sent_brush):
		_pose_timer = POSE_INTERVAL
		if multiplayer.is_server():
			_receive_frame.rpc_id(_guest_id, _round_id, player.global_transform, _enemy_snapshot(), hp, total_kills, _result, _pylon_charges())
		else:
			_submit_input.rpc_id(1, _round_id, player.global_transform, aim, player.brush_radius, brush, player.camera.global_position.y - player.global_position.y)
			_last_sent_brush = brush
	_update_round_status()


func _update_round_status() -> void:
	var shield := ceili(hp)
	var controller := GameState.using_controller
	var radius := player.brush_radius
	if shield == _last_shield and total_kills == _last_kills and _result == _last_result and controller == _last_controller_hint and radius == _last_radius:
		return
	_last_shield = shield
	_last_kills = total_kills
	_last_result = _result
	_last_controller_hint = controller
	_last_radius = radius
	_shield_text.text = "%d / 100" % shield
	UI.set_shield_meter(_shield_meter, shield, 100.0)
	_kills_text.text = "磁豺  %d / %d" % [total_kills, ENEMY_COUNT]
	_brush_text.text = "笔刷半径  %.2f m" % radius
	_objective_text.text = _result if not _result.is_empty() else "用砂墙拦截冲锋，或把磁化铁砂连到电塔。"
	_controls_text.text = UI.controls_for_input("左键抬砂  ·  右键消磁  ·  滚轮调笔刷  ·  R 重开  ·  Esc 菜单", controller)


func _process(delta: float) -> void:
	if not _running:
		return
	var weight := 1.0 - exp(-delta * REPLICA_FOLLOW_RATE)
	if is_instance_valid(_remote):
		_remote.global_transform = _remote.global_transform.interpolate_with(_remote_target, weight)
	for entry: Array in _enemy_views.values():
		var view: Node3D = entry[0]
		var target: Transform3D = entry[2]
		view.global_transform = view.global_transform.interpolate_with(target, weight)
	if _profile_enabled:
		_sample_profile()


func _sample_profile() -> void:
	var now := Time.get_ticks_usec()
	if _profile_start == 0:
		_profile_start = now
		_profile_frames.clear()
		_profile_terrain_packets = 0
		_profile_terrain_bytes = 0
		_profile_terrain_usec = 0
		_profile_decode_usec = 0
		_profile_mesh_usec = 0
	else:
		_profile_frames.append((now - _profile_last_frame) / 1000.0)
	_profile_last_frame = now
	if now - _profile_start < PROFILE_WINDOW_USEC:
		return
	_profile_frames.sort()
	var count := _profile_frames.size()
	print("[duo-profile] %s frames=%d p95_ms=%.2f p99_ms=%.2f terrain_packets=%d terrain_payload_bytes=%d terrain_max_ms=%.2f decode_max_ms=%.2f mesh_collision_max_ms=%.2f" % [
		"host" if multiplayer.is_server() else "guest", count,
		_profile_frames[ceili(count * 0.95) - 1], _profile_frames[ceili(count * 0.99) - 1],
		_profile_terrain_packets, _profile_terrain_bytes, _profile_terrain_usec / 1000.0,
		_profile_decode_usec / 1000.0, _profile_mesh_usec / 1000.0,
	])
	_profile_start = 0


func _read_brush() -> int:
	if _local_menu_open or not _result.is_empty():
		return 0
	if not GameState.using_controller and DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED:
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
	var hit := {} if _local_menu_open else _aim_at_sand(player.camera.global_position, aim)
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
func _submit_input(round_id: int, pose: Transform3D, aim: Vector3, radius: float, brush: int, eye_height: float) -> void:
	if not multiplayer.is_server() or not _running or round_id != _round_id or multiplayer.get_remote_sender_id() != _guest_id:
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


func _pylon_charges() -> PackedByteArray:
	var charges := PackedByteArray()
	for pylon: ArenaPylon in _duo_pylons:
		charges.append(pylon.uses_left if is_instance_valid(pylon) else 0)
	return charges


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _receive_frame(round_id: int, pose: Transform3D, enemies: Array, health: float, kills: int, result: String, charges: PackedByteArray) -> void:
	if not _running or multiplayer.is_server() or round_id != _round_id:
		return
	_remote_target = pose
	if health < hp:
		sound.play_hit()
	hp = health
	total_kills = kills
	_result = result
	for i: int in range(mini(charges.size(), _duo_pylons.size())):
		var pylon := _duo_pylons[i]
		if is_instance_valid(pylon) and pylon.uses_left > charges[i]:
			pylon.consume_use(pylon.uses_left - charges[i])
	var seen: Dictionary = {}
	for state: Array in enemies:
		var id: int = state[0]
		seen[id] = true
		if not _enemy_views.has(id):
			var view := Node3D.new()
			enemies_root.add_child(view)
			view.global_transform = state[1]
			_enemy_views[id] = [view, ArenaModels.build_charger_jackal(view), state[1]]
		var entry: Array = _enemy_views[id]
		var visuals: Dictionary = entry[1]
		entry[2] = state[1]
		ArenaModels.update_overhead_bars(visuals, state[2], state[3])
		for plate: MeshInstance3D in visuals.get("armor_plates", []):
			plate.visible = state[3]
	for id: int in _enemy_views.keys():
		if not seen.has(id):
			_enemy_views[id][0].queue_free()
			_enemy_views.erase(id)


func _send_terrain() -> void:
	var started := Time.get_ticks_usec() if _profile_enabled else 0
	var heights := sand.heights.to_byte_array()
	var magnetized := sand.magnetized.to_byte_array()
	var powered := sand.powered
	var snapshot := heights.duplicate()
	snapshot.append_array(magnetized)
	snapshot.append_array(powered)
	if snapshot == _last_terrain:
		if _profile_enabled:
			_profile_terrain_usec = maxi(_profile_terrain_usec, Time.get_ticks_usec() - started)
		return
	var size := sand.grid_size
	var cells := size * size
	var patch := PackedByteArray()
	# The first patch sends every row. Later patches depend on the preceding
	# reliable update, including when queued updates are applied in one tick.
	for z: int in range(size):
		var first := z * size
		var end := first + size
		var row_heights := heights.slice(first * 4, end * 4)
		var row_magnetized := magnetized.slice(first * 4, end * 4)
		var row_powered := powered.slice(first, end)
		if not _last_terrain.is_empty() and (
			row_heights == _last_terrain.slice(first * 4, end * 4)
			and row_magnetized == _last_terrain.slice((cells + first) * 4, (cells + end) * 4)
			and row_powered == _last_terrain.slice(cells * 8 + first, cells * 8 + end)
		):
			continue

		var offset := patch.size()
		patch.resize(offset + TERRAIN_ROW_HEADER)
		patch.encode_u16(offset, z)
		patch.append_array(row_heights)
		patch.append_array(row_magnetized)
		patch.append_array(row_powered)

	if not patch.is_empty():
		_last_terrain = snapshot
		var compressed := patch.compress(FileAccess.COMPRESSION_FASTLZ)
		_receive_terrain.rpc_id(_guest_id, patch.size(), compressed)
		if _profile_enabled:
			_profile_terrain_packets += 1
			_profile_terrain_bytes += compressed.size()
	if _profile_enabled:
		_profile_terrain_usec = maxi(_profile_terrain_usec, Time.get_ticks_usec() - started)


# Round resets and terrain patches share the reliable channel so an old patch
# cannot be applied after the guest resets its terrain for a new round.
@rpc("authority", "call_remote", "reliable")
func _receive_terrain(raw_size: int, compressed: PackedByteArray) -> void:
	if not _running or multiplayer.is_server():
		return
	var row_bytes := TERRAIN_ROW_HEADER + sand.grid_size * 9
	if raw_size <= 0 or raw_size > row_bytes * sand.grid_size or raw_size % row_bytes != 0:
		return
	_pending_terrain.append([raw_size, compressed])
	if _profile_enabled:
		_profile_terrain_packets += 1
		_profile_terrain_bytes += compressed.size()


func _apply_terrain() -> void:
	var started := Time.get_ticks_usec() if _profile_enabled else 0
	var size := sand.grid_size
	var row_bytes := TERRAIN_ROW_HEADER + size * 9
	var rows: Dictionary[int, PackedByteArray] = {}
	for packet: Array in _pending_terrain:
		var decode_started := Time.get_ticks_usec() if _profile_enabled else 0
		var compressed: PackedByteArray = packet[1]
		var data := compressed.decompress(packet[0], FileAccess.COMPRESSION_FASTLZ)
		if _profile_enabled:
			_profile_decode_usec = maxi(_profile_decode_usec, Time.get_ticks_usec() - decode_started)
		if data.size() != packet[0]:
			continue
		for offset: int in range(0, data.size(), row_bytes):
			var z := data.decode_u16(offset)
			if z < size:
				rows[z] = data.slice(offset + TERRAIN_ROW_HEADER, offset + row_bytes)
	_pending_terrain.clear()

	var min_x := size
	var min_z := size
	var max_x := -1
	var max_z := -1
	var geometry_changed := false
	for z: int in rows:
		var row := rows[z]
		var heights := row.slice(0, size * 4).to_float32_array()
		var magnetized := row.slice(size * 4, size * 8).to_float32_array()
		var powered := row.slice(size * 8)
		for x: int in range(size):
			var i := z * size + x
			var moved := heights[x] != sand.heights[i]
			if moved or magnetized[x] != sand.magnetized[i] or powered[x] != sand.powered[i]:
				geometry_changed = geometry_changed or moved
				sand.heights[i] = heights[x]
				sand.magnetized[i] = magnetized[x]
				sand.powered[i] = powered[x]
				min_x = mini(min_x, x)
				max_x = maxi(max_x, x)
				min_z = mini(min_z, z)
				max_z = maxi(max_z, z)
	if max_x >= min_x:
		var mesh_started := Time.get_ticks_usec() if _profile_enabled else 0
		sand._rebuild_mesh_region(min_x, max_x, min_z, max_z, geometry_changed, geometry_changed)
		if _profile_enabled:
			_profile_mesh_usec = maxi(_profile_mesh_usec, Time.get_ticks_usec() - mesh_started)
	if _profile_enabled:
		_profile_terrain_usec = maxi(_profile_terrain_usec, Time.get_ticks_usec() - started)


func _on_enemy_died(_enemy: Node3D, point: Vector3, _tag: String, _value: int, sand_volume: float) -> void:
	total_kills += 1
	if sand.is_within_bounds(point):
		sand.add_loose_sand_pile(point, 2.3, sand_volume)
	if total_kills >= ENEMY_COUNT and _result.is_empty():
		_result = "清场成功。房主可以重开本局。"


func _on_player_damaged(damage: float, _knockback: Vector3) -> void:
	if _invuln_timer > 0.0 or not _result.is_empty():
		return
	_invuln_timer = 0.85
	hp = maxf(hp - damage, 0.0)
	sound.play_hit()
	if hp <= 0.0:
		_result = "队伍护盾耗尽。房主可以重开本局。"
		for enemy: Node in enemies_root.get_children():
			enemy.set_physics_process(false)


func _request_rematch() -> void:
	if _running and multiplayer.is_server() and not _result.is_empty():
		_restart_duo.call_deferred()


func _restart_duo() -> void:
	if _guest_id != 0:
		_round_id += 1
		_start_round()
		_begin_round.rpc_id(_guest_id, _round_id)


func _connection_failed() -> void:
	_close_room("连接失败。请检查连接地址，以及房间和 UDP 隧道是否开启。")


func _server_disconnected() -> void:
	_close_room("房主已断开。")


func _peer_left(id: int) -> void:
	if id == _guest_id and id != 0:
		_close_room("队友已离开，请重新建房。")


func leave_room() -> void:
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
	leave_room()
	get_tree().call_deferred("change_scene_to_file", TITLE_SCENE)
