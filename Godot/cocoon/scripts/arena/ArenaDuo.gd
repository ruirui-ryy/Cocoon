extends ArenaStage

const UI = preload("res://scripts/CocoonUI.gd")
const DUO_PLAYER = preload("res://scripts/arena/ArenaDuoPlayer.gd")
const DUO_WORLD = preload("res://scripts/arena/ArenaDuoWorld.gd")
const PLAYER_SCENE = preload("res://scenes/Player.tscn")
const TITLE_SCENE = "res://scenes/Title.tscn"
const PORT: int = 24637
const PROTOCOL: int = 3
const POSE_INTERVAL: float = 1.0 / 25.0
const TERRAIN_INTERVAL: float = 0.10
const TERRAIN_ROW_HEADER: int = 2
const TERRAIN_CELL_BYTES: int = 13
const PROFILE_WINDOW_USEC: int = 5_000_000
const HOST_SPAWN := Vector3(-2.0, 0.8, 15.5)
const GUEST_SPAWN := Vector3(2.0, 0.8, 15.5)
const RESPAWN_SECONDS := 5.0
const HOLDING_ROOM_Y := -40.0
const HOLDING_ROOM_OFFSET := 6.0

var _guest_id := 0
var _round_id := 0
var _running := false
var _local_menu_open := false
var _joining := false
var _join_timeout := 0.0
var _remote: DUO_PLAYER
var _remote_target := Transform3D.IDENTITY
var _remote_input_age := 0.0
var _remote_controls_enabled := true
var _remote_slot := 1
var _remote_hp := 100.0
var _remote_invuln := 0.0
var _local_respawn := 0.0
var _remote_respawn := 0.0
var _local_life := 0
var _remote_life := 0
var _tool_owner: DUO_PLAYER
var _sent_tools := -1
var _sent_control_state := false
var _pose_timer := 0.0
var _terrain_timer := 0.0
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
var _lobby_scrim: ColorRect
var _team_panel: PanelContainer
var _team_text: Label
var _holding_room: ColorRect
var _respawn_text: Label
var _replicas: DUO_WORLD
var _last_wave_view: Array = []
var _last_remote_prompt := ""
var _replicated_preview: Array = []
var _preview_timer := 0.0
var _audio_timeout := 0.0


func _enter_tree() -> void:
	$Player.set_script(DUO_PLAYER)


func _ready() -> void:
	(player as DUO_PLAYER).arena = self
	_initialize_arena()
	sound.shared_cue_requested.connect(_send_shared_cue)
	hud.hide()
	_build_interface()
	_build_coop_hud()
	_build_holding_rooms()
	_replicas = DUO_WORLD.new()
	_replicas.stage = self
	add_child(_replicas)
	_show_lobby("建立房间，或输入房主分享的连接地址。")
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_connection_failed)
	multiplayer.server_disconnected.connect(_server_disconnected)
	multiplayer.peer_disconnected.connect(_peer_left)


func _exit_tree() -> void:
	super()
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func _build_interface() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var canvas := UI.root(layer)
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



func _build_coop_hud() -> void:
	_team_panel = UI.panel()
	hud._root.add_child(_team_panel)
	UI.anchor(_team_panel, 1.0, 1.0, 1.0, 1.0, Vector4(-270, -104, -26, -24))
	var stack := VBoxContainer.new()
	_team_panel.add_child(stack)
	stack.add_child(UI.label("队友护盾", 14, UI.MUTED))
	_team_text = UI.label("", 22)
	stack.add_child(_team_text)
	hud._root.move_child(_team_panel, 0)
	# The holding room covers only the downed player's screen.
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	var canvas := UI.root(layer)
	_holding_room = ColorRect.new()
	_holding_room.color = Color(0.018, 0.028, 0.038, 0.60)
	canvas.add_child(_holding_room)
	_holding_room.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_holding_room.hide()
	var center := CenterContainer.new()
	_holding_room.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var stack_center := VBoxContainer.new()
	center.add_child(stack_center)
	stack_center.add_child(UI.label("已倒地", 30, UI.TEAL))
	_respawn_text = UI.label("", 20)
	stack_center.add_child(_respawn_text)


func _build_holding_rooms() -> void:
	for x: float in [-HOLDING_ROOM_OFFSET, HOLDING_ROOM_OFFSET]:
		var room := Node3D.new()
		room.position = Vector3(x, HOLDING_ROOM_Y, 0.0)
		add_child(room)
		_add_room_surface(room, Vector3(5, 0.2, 5), Vector3(0, -0.1, 0), Color("#21303a"))
		_add_room_surface(room, Vector3(5, 0.2, 5), Vector3(0, 3.4, 0), Color("#101820"))
		for side: float in [-1.0, 1.0]:
			_add_room_surface(room, Vector3(0.2, 3.5, 5), Vector3(side * 2.5, 1.65, 0), Color("#23333e"))
			_add_room_surface(room, Vector3(5, 3.5, 0.2), Vector3(0, 1.65, side * 2.5), Color("#1a2630"))
			_add_room_surface(room, Vector3(4.6, 0.045, 0.06), Vector3(0, 0.5, side * 2.37), Color("#458382"))


func _add_room_surface(room: Node3D, size: Vector3, point: Vector3, color: Color) -> void:
	var shape := BoxMesh.new()
	shape.size = size
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	shape.material = material
	var panel := MeshInstance3D.new()
	panel.mesh = shape
	panel.position = point
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	room.add_child(panel)


func _show_lobby(message: String) -> void:
	_message.text = message
	_keypad.hide()
	_lobby_actions.show()
	_lobby.show()
	_lobby_scrim.show()
	hud.hide()
	_holding_room.hide()
	var has_peer := multiplayer.multiplayer_peer is ENetMultiplayerPeer
	_host_button.disabled = has_peer
	_join_button.disabled = has_peer
	_edit_button.disabled = has_peer
	_address.editable = not has_peer
	_address.focus_mode = Control.FOCUS_NONE if has_peer else Control.FOCUS_ALL
	_cancel_button.disabled = not has_peer
	set_local_menu_open(_local_menu_open)


func set_local_menu_open(open: bool) -> void:
	_local_menu_open = open
	_update_local_controls()
	if not open and _lobby.visible:
		if _keypad.visible:
			_keypad_first.grab_focus()
		elif _cancel_button.disabled:
			_host_button.grab_focus()
		else:
			_cancel_button.grab_focus()


func _local_can_control() -> bool:
	return _running and not _local_menu_open and not _shop_open and not hud._end_dim.visible and _local_respawn <= 0.0


func _update_local_controls() -> void:
	var can_play := _local_can_control()
	if not can_play and player.is_physics_processing():
		sound.set_slide_loop(0.0, 0.0)
		if multiplayer.is_server() and (_tool_owner == null or _tool_owner == player):
			player.cancel_tool_action()
			_tool_owner = null
	player.set_physics_process(can_play)
	player.set_process_unhandled_input(can_play)
	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_CAPTURED if can_play else DisplayServer.MOUSE_MODE_VISIBLE)


func _on_connected() -> void:
	_guest_ready.rpc_id(1, PROTOCOL)


@rpc("any_peer", "call_remote", "reliable")
func _guest_ready(protocol: int = 1) -> void:
	if not multiplayer.is_server() or _guest_id != 0:
		return
	var sender := multiplayer.get_remote_sender_id()
	if protocol != PROTOCOL:
		_protocol_mismatch.rpc_id(sender)
		return
	_guest_id = sender
	_restart_duo()


@rpc("authority", "call_remote", "reliable")
func _protocol_mismatch() -> void:
	_close_room("房主和客机版本不同，请使用同一版本。")


@rpc("authority", "call_remote", "reliable")
func _begin_round(round_id: int) -> void:
	_joining = false
	_round_id = round_id
	_start_round()
	sound.play_shared_cue(SoundManager.Cue.JACKAL_ALERT, 1.0)


func _start_round() -> void:
	_reset_world()
	var hosting := multiplayer.is_server()
	sand.set_physics_process(hosting)
	player.collision_layer = 4
	player.set_checkpoint(HOST_SPAWN if hosting else GUEST_SPAWN)
	player.respawn()
	_create_teammate(GUEST_SPAWN if hosting else HOST_SPAWN)
	_running = true
	_lobby.hide()
	_lobby_scrim.hide()
	hud.show()
	_update_local_controls()
	if hosting:
		start_wave(1)


func _create_teammate(spawn: Vector3) -> void:
	var teammate := PLAYER_SCENE.instantiate() as Player
	teammate.set_script(DUO_PLAYER)
	_remote = teammate as DUO_PLAYER
	_remote.is_replica = true
	_remote.arena = self
	_remote.collision_layer = 4 if multiplayer.is_server() else 0
	_remote.collision_mask = 0
	add_child(_remote)
	_remote.set_physics_process(false)
	_remote.set_process_unhandled_input(false)
	_remote.set_sand_terrain(sand)
	if multiplayer.is_server():
		_remote.set_sound_manager(sound)
	_remote.brush_enabled = true
	_remote.lift_enabled = true
	_remote.set_checkpoint(spawn)
	_remote.global_position = spawn
	_remote_target = _remote.global_transform
	_remote.held_item_primary_pressed.connect(_use_remote_item)
	_remote.held_item_secondary_pressed.connect(func() -> void: _equip_remote(1))
	_remote.set_meta("duo_teammate", true)
	var mesh := MeshInstance3D.new()
	var body := CapsuleMesh.new()
	body.radius = 0.34
	body.height = 1.64
	mesh.mesh = body
	mesh.position.y = 0.82
	var material := StandardMaterial3D.new()
	material.albedo_color = UI.TEAL
	mesh.material_override = material
	_remote.add_child(mesh)
	var nameplate := Label3D.new()
	nameplate.text = "队友"
	nameplate.position.y = 2.1
	nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	UI.world_text(nameplate)
	_remote.add_child(nameplate)


func _reset_world() -> void:
	player.cancel_tool_action()
	if is_instance_valid(_remote):
		_remote.clear_network_tools()
		remove_child(_remote)
		_remote.queue_free()
	_remote = null
	_tool_owner = null
	_replicas.clear()
	sound.reset_mix()
	_reset_arena_world()
	_reset_round_stats()
	hud.hide_end_screen()
	_set_shop_open(false)
	_last_wave_view.clear()
	_last_remote_prompt = ""
	_replicated_preview.clear()
	_preview_timer = 0.0
	_audio_timeout = 0.0
	_remote_hp = 100.0
	_remote_invuln = 0.0
	_local_respawn = 0.0
	_remote_respawn = 0.0
	_local_life = 0
	_remote_life = 0
	_remote_controls_enabled = true
	_remote_input_age = 0.0
	_sent_tools = -1
	_sent_control_state = false
	_pose_timer = 0.0
	_terrain_timer = TERRAIN_INTERVAL
	_profile_start = 0
	_last_terrain.clear()
	_pending_terrain.clear()


func _unhandled_input(event: InputEvent) -> void:
	if not _local_menu_open and event.is_action_pressed("leave_duo"):
		get_viewport().set_input_as_handled()
		leave_room()
		return
	if not _local_can_control():
		return
	if event.is_action_pressed("arena_shop"):
		_set_shop_open(true)
		get_viewport().set_input_as_handled()
	elif not event.is_action_pressed("continue_tutorial"):
		super(event)


func _physics_process(delta: float) -> void:
	if _joining:
		_join_timeout -= delta
		if _join_timeout <= 0.0:
			_connection_failed()
	if not _running:
		return
	_pose_timer -= delta
	if multiplayer.is_server():
		_step_host(delta)
		if _pose_timer <= 0.0:
			_pose_timer += POSE_INTERVAL
			_send_frame()
	else:
		if not _pending_terrain.is_empty():
			_apply_terrain()
		_send_guest_controls()
		if _pose_timer <= 0.0:
			_pose_timer += POSE_INTERVAL
			_submit_pose.rpc_id(1, _round_id, _local_life, player.global_transform, player.velocity, player._pitch, player.head.position.y, player._is_sliding, GameState.sculpt_mode)
		if _local_respawn > 0.0:
			_local_respawn = maxf(0.01, _local_respawn - delta)
		_update_pylon_preview(_local_can_control())
		if _local_can_control():
			_draw_guest_reticle()
	_refresh_coop_ui()


func _step_host(delta: float) -> void:
	_remote_input_age += delta
	_remote_invuln = maxf(0.0, _remote_invuln - delta)
	_step_respawns(delta)
	for child: Node in enemies_root.get_children():
		if child.is_in_group("arena_enemies") and not child.is_queued_for_deletion():
			child.set_target(_closest_active_player(child.global_position))
	if _remote_respawn <= 0.0 and _remote_controls_enabled and _remote_input_age <= 0.45:
		_remote.step_network_tools(delta)
	elif _tool_owner == _remote or _remote._held_tools != 0:
		_remote.clear_network_tools()
		if _tool_owner == _remote:
			_tool_owner = null
	if not hud._end_dim.visible:
		super._physics_process(delta)
	_terrain_timer -= delta
	if _terrain_timer <= 0.0:
		_terrain_timer += TERRAIN_INTERVAL
		_send_terrain()


func _process(delta: float) -> void:
	if not _running:
		return
	if not multiplayer.is_server():
		if _audio_timeout > 0.0:
			_audio_timeout -= delta
			if _audio_timeout <= 0.0:
				sound.clear_tool_mix(player.get_instance_id())
				sound.clear_tool_mix(_remote.get_instance_id())
				sound.set_avalanche_loop(0.0)
		_preview_timer = maxf(0.0, _preview_timer - delta)
		if _preview_timer == 0.0 and not _replicated_preview.is_empty():
			_show_terrain_preview([])
		var weight := 1.0 - exp(-delta * 25.0)
		if is_instance_valid(_remote):
			_remote.global_transform = _remote.global_transform.interpolate_with(_remote_target, weight)
		_replicas.interpolate_views(weight, delta)
	if _profile_enabled:
		_sample_profile()


func _draw_guest_reticle() -> void:
	if not _replicated_preview.is_empty():
		sand.update_brush_indicator(false, Vector3.ZERO, player.brush_radius, 0)
		return
	var hit := player.get_aim_ray(player.ray_length)
	var ray: Dictionary = hit.get("hit", {})
	var mode := 0
	if Input.is_action_pressed("sculpt_raise"):
		mode = 1
	elif Input.is_action_pressed("sculpt_demagnetize"):
		mode = 2
	sand.update_brush_indicator(not player.custom_item_equipped and ray.get("collider") == sand, ray.get("position", Vector3.ZERO), player.brush_radius, mode)


func can_use_terrain_tool(actor: DUO_PLAYER) -> bool:
	if not _running or hud._end_dim.visible:
		return false
	if _tool_owner == null or _tool_owner == actor or actor.custom_item_equipped:
		return true
	if not actor.is_replica:
		hud.set_target_prompt("队友正在塑形，结束后即可操作。")
	else:
		actor._set_prompt("队友正在塑形，结束后即可操作。")
	return false


func update_tool_owner(actor: DUO_PLAYER) -> void:
	if actor.has_terrain_gesture():
		_tool_owner = actor
	elif _tool_owner == actor:
		_tool_owner = null


func _send_guest_controls() -> void:
	var keys := 0
	var can_play := _local_can_control()
	if can_play:
		for i: int in range(DUO_PLAYER.TOOL_ACTIONS.size()):
			if Input.is_action_pressed(DUO_PLAYER.TOOL_ACTIONS[i]):
				keys |= 1 << i
	if keys != _sent_tools or can_play != _sent_control_state:
		_sent_tools = keys
		_sent_control_state = can_play
		_submit_tools.rpc_id(1, _round_id, _local_life, keys, can_play)


func _is_guest_request(round_id: int) -> bool:
	return multiplayer.is_server() and _running and _round_id == round_id and multiplayer.get_remote_sender_id() == _guest_id


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _submit_pose(round_id: int, life: int, pose: Transform3D, motion: Vector3, pitch: float, eye_height: float, sliding: bool, mode: int) -> void:
	if not _is_guest_request(round_id) or life != _remote_life or _remote_respawn > 0.0:
		return
	if not pose.is_finite() or not motion.is_finite() or not is_finite(pitch) or not is_finite(eye_height):
		return
	if absf(pose.origin.x) > 27.0 or absf(pose.origin.z) > 27.0 or absf(pose.origin.y) > 40.0:
		return
	_remote_input_age = 0.0
	_remote.global_transform = Transform3D(Basis(Vector3.UP, pose.basis.get_euler().y), pose.origin)
	_remote.velocity = motion.limit_length(90.0)
	_remote._is_sliding = sliding
	_remote._pitch = clampf(pitch, -1.49, 1.49)
	_remote.head.rotation.x = _remote._pitch
	_remote.head.position.y = clampf(eye_height, 0.8, 1.9)
	_remote.network_mode = clampi(mode, 0, 1)


@rpc("any_peer", "call_remote", "reliable", 2)
func _submit_tools(round_id: int, life: int, keys: int, enabled: bool) -> void:
	if not _is_guest_request(round_id) or life != _remote_life or _remote_respawn > 0.0:
		return
	_remote_controls_enabled = enabled
	if enabled:
		_remote.queue_tool_state(keys & 15)
	else:
		_remote.clear_network_tools()
		if _tool_owner == _remote:
			_tool_owner = null


func send_brush_adjustment(decreasing: bool) -> void:
	if _local_can_control():
		_guest_brush_adjustment.rpc_id(1, _round_id, _local_life, decreasing)


@rpc("any_peer", "call_remote", "reliable", 2)
func _guest_brush_adjustment(round_id: int, life: int, decreasing: bool) -> void:
	if _is_guest_request(round_id) and life == _remote_life and _remote_respawn <= 0.0:
		_remote.adjust_remote_brush(decreasing)


func _closest_active_player(point: Vector3) -> Player:
	if _local_respawn > 0.0:
		return _remote if _remote_respawn <= 0.0 else null
	if _remote_respawn > 0.0 or not is_instance_valid(_remote):
		return player
	return _remote if _remote.global_position.distance_squared_to(point) < player.global_position.distance_squared_to(point) else player


func get_crystal_target(point: Vector3) -> Player:
	return _closest_active_player(point)


func _on_enemy_hit(actor: Player, damage: float, knockback: Vector3) -> void:
	if actor == player:
		_on_player_damaged(damage, knockback)
	elif actor == _remote and _remote_respawn <= 0.0 and _remote_invuln <= 0.0:
		_remote_invuln = 0.85
		_remote_hp = maxf(_remote_hp - damage, 0.0)
		if _remote_hp <= 0.0:
			_remote_respawn = RESPAWN_SECONDS
			_put_in_holding_room(_remote)
		_guest_hit.rpc_id(_guest_id, _round_id, _remote_life, _remote_hp, knockback, _remote_respawn)
		_send_frame()


func _on_player_damaged(damage: float, knockback: Vector3) -> void:
	if _invuln_timer > 0.0 or _local_respawn > 0.0:
		return
	_invuln_timer = 0.85
	hp = maxf(hp - damage, 0.0)
	hud.set_hp(hp, max_hp)
	player.apply_external_knockback(knockback)
	GameState.flash_hit()
	sound.play_hit()
	if hp <= 0.0:
		_local_respawn = RESPAWN_SECONDS
		_put_in_holding_room(player as DUO_PLAYER)
		_set_shop_open(false)
		_update_local_controls()
	_send_frame()


func _put_in_holding_room(actor: DUO_PLAYER) -> void:
	actor.clear_network_tools()
	if _tool_owner == actor:
		_tool_owner = null
	var is_host_actor := multiplayer.is_server() and actor == player
	actor.global_position = Vector3(-HOLDING_ROOM_OFFSET if is_host_actor else HOLDING_ROOM_OFFSET, HOLDING_ROOM_Y, 0.0)
	actor.collision_layer = 0


func _step_respawns(delta: float) -> void:
	if _local_respawn > 0.0:
		_local_respawn = maxf(0.0, _local_respawn - delta)
		if _local_respawn == 0.0:
			_local_life += 1
			hp = max_hp
			_invuln_timer = 1.5
			player.collision_layer = 4
			player.respawn()
			hud.set_hp(hp, max_hp)
			_update_local_controls()
	if _remote_respawn > 0.0:
		_remote_respawn = maxf(0.0, _remote_respawn - delta)
		if _remote_respawn == 0.0:
			_remote_life += 1
			_remote_hp = max_hp
			_remote_invuln = 1.5
			_remote.collision_layer = 4
			_remote.respawn()
			_remote_controls_enabled = false
			_guest_revive.rpc_id(_guest_id, _round_id, _remote_life, _remote_hp)
			_send_frame()


@rpc("authority", "call_remote", "reliable")
func _guest_hit(round_id: int, life: int, health: float, knockback: Vector3, waiting: float) -> void:
	if not _running or round_id != _round_id or life != _local_life:
		return
	hp = health
	hud.set_hp(hp, max_hp)
	GameState.flash_hit()
	sound.play_hit()
	if waiting > 0.0:
		_local_respawn = waiting
		_put_in_holding_room(player as DUO_PLAYER)
		_set_shop_open(false)
		_update_local_controls()
	else:
		player.apply_external_knockback(knockback)


@rpc("authority", "call_remote", "reliable")
func _guest_revive(round_id: int, life: int, health: float) -> void:
	if not _running or round_id != _round_id or life <= _local_life:
		return
	_local_life = life
	_local_respawn = 0.0
	hp = health
	player.collision_layer = 4
	player.respawn()
	_sent_tools = -1
	_update_local_controls()


func _refresh_coop_ui() -> void:
	var time_left := ceili(_local_respawn)
	_holding_room.visible = time_left > 0
	if time_left > 0:
		_respawn_text.text = "%d 秒后返回竞技场" % time_left
	_team_text.text = "复活中  %d 秒" % ceili(_remote_respawn) if _remote_respawn > 0.0 else "%d / %d" % [ceili(_remote_hp), ceili(max_hp)]


func _set_shop_open(open: bool) -> void:
	_shop_open = open and _running and _local_respawn <= 0.0 and not hud._end_dim.visible
	hud.set_shop_visible(_shop_open)
	if _shop_open:
		GameState.active_modal_close_callback = Callable(self, "_close_shop")
	elif GameState.active_modal_close_callback == Callable(self, "_close_shop"):
		GameState.active_modal_close_callback = Callable()
	if _running:
		_update_local_controls()


func try_buy_item(item_id: String) -> bool:
	if not _running or _local_respawn > 0.0:
		return false
	if not multiplayer.is_server():
		_request_shop_purchase.rpc_id(1, _round_id, _local_life, item_id)
		return false
	return _buy_team_item(item_id)


@rpc("any_peer", "call_remote", "reliable")
func _request_shop_purchase(round_id: int, life: int, item_id: String) -> void:
	if _is_guest_request(round_id) and life == _remote_life and _remote_respawn <= 0.0:
		_buy_team_item(item_id)


func _buy_team_item(item_id: String) -> bool:
	if not super.try_buy_item(item_id):
		return false
	_share_stock()
	return true


func _on_crystal_collected(value: int, world_pos: Vector3) -> void:
	super(value, world_pos)
	_share_stock()
	if _running and _guest_id != 0:
		_guest_crystal_fx.rpc_id(_guest_id, _round_id, value, world_pos)


@rpc("authority", "call_remote", "reliable")
func _guest_crystal_fx(round_id: int, value: int, world_pos: Vector3) -> void:
	if _running and _round_id == round_id:
		ArenaVFX.spawn_floating_label(crystals_root, world_pos + Vector3(0.0, 0.7, 0.0), "+%d ◆" % value, UI.TEAL, 0.9)


func _on_enemy_died(enemy: Node3D, point: Vector3, tag: String, value: int, sand_volume: float) -> void:
	super(enemy, point, tag, value, sand_volume)
	if _running and _guest_id != 0:
		_guest_kill_feed.rpc_id(_guest_id, _round_id, hud._kill_feed_lines[-1])


@rpc("authority", "call_remote", "reliable")
func _guest_kill_feed(round_id: int, entry: String) -> void:
	if _running and _round_id == round_id:
		hud.push_kill_feed(entry)



func _raise_current_shields(amount: float) -> void:
	if _local_respawn <= 0.0:
		hp += amount
	if _remote_respawn <= 0.0:
		_remote_hp += amount


func _apply_upgrades() -> void:
	super()
	if is_instance_valid(_remote):
		_apply_weapon_upgrades(_remote)
		_remote_hp = minf(_remote_hp, max_hp)


func _repair_shield(actor: Player) -> bool:
	if actor == player:
		return super(actor)
	if _remote_hp >= max_hp - 0.1:
		return false
	_remote_hp = minf(_remote_hp + 45.0, max_hp)
	return true


func select_slot(slot: int) -> bool:
	if not super(slot):
		return false
	if _running and not multiplayer.is_server():
		_request_equip.rpc_id(1, _round_id, _local_life, slot)
	return true


@rpc("any_peer", "call_remote", "reliable", 2)
func _request_equip(round_id: int, life: int, slot: int) -> void:
	if _is_guest_request(round_id) and life == _remote_life and _remote_respawn <= 0.0:
		if not _equip_remote(slot):
			_share_stock()


func _equip_remote(slot: int) -> bool:
	if not _equip_slot(_remote, slot):
		return false
	_remote_slot = slot
	return true


func _use_remote_item() -> void:
	if _remote_respawn > 0.0 or not _remote_controls_enabled:
		return
	if _use_slot(_remote, _remote_slot):
		_validate_equipment()
		_share_stock()


func use_selected_item() -> bool:
	if not multiplayer.is_server():
		return false
	var used := super()
	if used:
		_validate_equipment()
		_share_stock()
	return used


func _validate_equipment() -> void:
	if selected_slot > 1 and not inventory[EQUIPMENT_KEYS[selected_slot - 2]]:
		select_slot(1)
	if _remote_slot > 1 and not inventory[EQUIPMENT_KEYS[_remote_slot - 2]]:
		_equip_remote(1)


func _share_stock() -> void:
	if _running and _guest_id != 0:
		_receive_stock.rpc_id(_guest_id, _round_id, crystals, inventory, upgrades, _remote_slot)


@rpc("authority", "call_remote", "reliable")
func _receive_stock(round_id: int, currency: int, items: Dictionary, team_upgrades: Dictionary, slot: int) -> void:
	if not _running or round_id != _round_id:
		return
	crystals = currency
	inventory = items
	upgrades = team_upgrades
	_apply_upgrades()
	hud.set_crystals(crystals)
	hud.set_inventory(inventory, upgrades)
	if selected_slot != slot and _equip_slot(player, slot):
		selected_slot = slot
		hud.set_selected_slot(slot)


func _start_waiting_wave() -> void:
	if multiplayer.is_server():
		super()
	else:
		_request_next_wave.rpc_id(1, _round_id)


@rpc("any_peer", "call_remote", "reliable")
func _request_next_wave(round_id: int) -> void:
	if _is_guest_request(round_id) and _remote_respawn <= 0.0 and not hud._end_dim.visible:
		_start_waiting_wave()


func _show_victory() -> void:
	if not multiplayer.is_server():
		GameState.mark_challenge_completed("res://scenes/tutorial/11_Arena.tscn")
	_set_shop_open(false)
	hud.show_end_screen(true, wave, score, total_kills, total_crystals_earned)
	_update_local_controls()


func _continue_endless() -> void:
	if multiplayer.is_server():
		if hud._end_dim.visible:
			_endless_unlocked = true
			hud.hide_end_screen()
			start_wave(wave + 1)
			_update_local_controls()
	else:
		_request_endless.rpc_id(1, _round_id)


@rpc("any_peer", "call_remote", "reliable")
func _request_endless(round_id: int) -> void:
	if _is_guest_request(round_id):
		_continue_endless()


func restart_arena() -> void:
	if not _running or _local_respawn > 0.0:
		return
	if multiplayer.is_server():
		_restart_duo.call_deferred()
	elif hud._end_dim.visible:
		_request_result_restart.rpc_id(1, _round_id)


@rpc("any_peer", "call_remote", "reliable")
func _request_result_restart(round_id: int) -> void:
	if _is_guest_request(round_id) and hud._end_dim.visible:
		_restart_duo.call_deferred()


func _restart_duo() -> void:
	if _guest_id != 0:
		_round_id += 1
		_start_round()
		_begin_round.rpc_id(_guest_id, _round_id)


func _return_to_explore() -> void:
	_back_to_title()


func _send_frame() -> void:
	if not _running or _guest_id == 0:
		return
	var stage_state := [
		wave, _get_alive_enemy_count() + _spawn_queue.size(), _waiting_next_wave, score, combo,
		total_kills, total_crystals_earned, hud._end_dim.visible, _remote_hp, max_hp, hp, _local_respawn,
		_remote_life, _local_life, _remote.brush_radius, _remote.network_shape, _remote._current_prompt,
		_tool_owner.terrain_preview() if is_instance_valid(_tool_owner) else _remote.terrain_preview(),
		sound.tool_mix(player.get_instance_id()), sound.tool_mix(_remote.get_instance_id()), sand.active_collapse_intensity,
	]
	_receive_frame.rpc_id(_guest_id, _round_id, player.global_transform, stage_state)
	_receive_world.rpc_id(_guest_id, _round_id, _replicas.make_snapshot())


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _receive_frame(round_id: int, pose: Transform3D, state: Array) -> void:
	if not _running or multiplayer.is_server() or round_id != _round_id:
		return
	_remote_target = pose
	_remote.visible = state[11] <= 0.0
	if _remote_life != int(state[13]):
		_remote_life = state[13]
		_remote.global_transform = pose
	wave = state[0]
	_waiting_next_wave = state[2]
	score = state[3]
	combo = state[4]
	total_kills = state[5]
	total_crystals_earned = state[6]
	max_hp = state[9]
	_remote_hp = state[10]
	_remote_respawn = state[11]
	if _local_life == int(state[12]) and _local_respawn <= 0.0:
		hp = state[8]
		hud.set_hp(hp, max_hp)
	var wave_view := [wave, state[1], _waiting_next_wave, score, combo]
	if wave_view != _last_wave_view:
		_last_wave_view = wave_view
		hud.set_wave_status(wave, state[1], _waiting_next_wave)
		hud.set_score_and_combo(score, combo)
	if hud._end_dim.visible != bool(state[7]):
		if state[7]:
			_show_victory()
		else:
			hud.hide_end_screen()
			_update_local_controls()
	player.brush_radius = state[14]
	GameState.set_sculpt_shape(state[15], false)
	if _last_remote_prompt != state[16]:
		_last_remote_prompt = state[16]
		hud.set_target_prompt(_last_remote_prompt)
	_show_terrain_preview(state[17])
	_audio_timeout = 0.6
	sound.apply_tool_mix(_remote.get_instance_id(), state[18])
	sound.apply_tool_mix(player.get_instance_id(), state[19] if _local_can_control() else [])
	sound.set_avalanche_loop(state[20])



@rpc("authority", "call_remote", "unreliable_ordered", 3)
func _receive_world(round_id: int, world: Array) -> void:
	if _running and not multiplayer.is_server() and round_id == _round_id:
		_replicas.apply_snapshot(world)


func _show_terrain_preview(preview: Array) -> void:
	_preview_timer = 0.6
	if preview == _replicated_preview:
		return
	var previous_kind: int = 0 if _replicated_preview.is_empty() else _replicated_preview[0]
	var kind: int = 0 if preview.is_empty() else preview[0]
	if previous_kind != kind:
		sand.clear_sculpt_preview()
		sand.clear_vector_preview()
		sand.update_lift_visual(false, Vector3.ZERO, 0.0)
		sand.update_slice_preview(false, Vector3.ZERO, 0.0, 1.0)
		if kind == 1:
			sand.begin_sculpt_preview()
	_replicated_preview = preview
	match kind:
		1:
			match int(preview[1]):
				0:
					sand.preview_sculpt_wall(preview[2], preview[5] - preview[3].y, 0.85, 1.45)
				1:
					sand.preview_sculpt_ramp(preview[3], preview[4], preview[5], 1.65)
				_:
					sand.preview_sculpt_wire(preview[2], 0.32, 0.62)
		2:
			sand.update_vector_trench_preview(preview[1], 2.0, preview[2])
		3:
			sand.update_lift_visual(true, preview[1], preview[2])
		4:
			sand.update_slice_preview(true, preview[1], preview[2], 1.5)


func replicate_combat_effect(kind: int, start: Vector3, target: Vector3, radius: float, color: Color, duration: float) -> void:
	if _running and multiplayer.is_server() and _guest_id != 0:
		_receive_combat_effect.rpc_id(_guest_id, _round_id, kind, start, target, radius, color, duration)


@rpc("authority", "call_remote", "unreliable")
func _receive_combat_effect(round_id: int, kind: int, start: Vector3, target: Vector3, radius: float, color: Color, duration: float) -> void:
	if not _running or round_id != _round_id:
		return
	if kind == 0:
		ArenaVFX.spawn_shockwave_ring(self, start, radius, color, duration, target)
	else:
		ArenaVFX.spawn_lightning_arc(self, start, target, color, duration)


func replicate_damage_number(point: Vector3, amount: float, damage_type: int, big: bool) -> void:
	if _running and multiplayer.is_server() and _guest_id != 0:
		_receive_damage_number.rpc_id(_guest_id, _round_id, point, amount, damage_type, big)


@rpc("authority", "call_remote", "unreliable")
func _receive_damage_number(round_id: int, point: Vector3, amount: float, damage_type: int, big: bool) -> void:
	if _running and _round_id == round_id:
		ArenaVFX.spawn_damage_number(enemies_root, point, amount, damage_type, big)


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



func _send_terrain() -> void:
	var started := Time.get_ticks_usec() if _profile_enabled else 0
	var heights := sand.heights.to_byte_array()
	var magnetized := sand.magnetized.to_byte_array()
	var absorbed := sand.absorbed_energy.to_byte_array()
	var powered := sand.powered
	var snapshot := heights.duplicate()
	snapshot.append_array(magnetized)
	snapshot.append_array(absorbed)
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
		var row_absorbed := absorbed.slice(first * 4, end * 4)
		var row_powered := powered.slice(first, end)
		if not _last_terrain.is_empty() and (
			row_heights == _last_terrain.slice(first * 4, end * 4)
			and row_magnetized == _last_terrain.slice((cells + first) * 4, (cells + end) * 4)
			and row_absorbed == _last_terrain.slice((cells * 2 + first) * 4, (cells * 2 + end) * 4)
			and row_powered == _last_terrain.slice(cells * 12 + first, cells * 12 + end)
		):
			continue

		var offset := patch.size()
		patch.resize(offset + TERRAIN_ROW_HEADER)
		patch.encode_u16(offset, z)
		patch.append_array(row_heights)
		patch.append_array(row_magnetized)
		patch.append_array(row_absorbed)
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
	var row_bytes := TERRAIN_ROW_HEADER + sand.grid_size * TERRAIN_CELL_BYTES
	if raw_size <= 0 or raw_size > row_bytes * sand.grid_size or raw_size % row_bytes != 0:
		return
	_pending_terrain.append([raw_size, compressed])
	if _profile_enabled:
		_profile_terrain_packets += 1
		_profile_terrain_bytes += compressed.size()


func _apply_terrain() -> void:
	var started := Time.get_ticks_usec() if _profile_enabled else 0
	var size := sand.grid_size
	var row_bytes := TERRAIN_ROW_HEADER + size * TERRAIN_CELL_BYTES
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
		var absorbed := row.slice(size * 8, size * 12).to_float32_array()
		var powered := row.slice(size * 12)
		for x: int in range(size):
			var i := z * size + x
			var moved := heights[x] != sand.heights[i]
			if moved or magnetized[x] != sand.magnetized[i] or powered[x] != sand.powered[i] or absorbed[x] != sand.absorbed_energy[i]:
				geometry_changed = geometry_changed or moved
				sand.heights[i] = heights[x]
				sand.magnetized[i] = magnetized[x]
				sand.powered[i] = powered[x]
				sand.absorbed_energy[i] = absorbed[x]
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
	sound.reset_mix()
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_reset_world()
	player.collision_layer = 4
	sand.set_physics_process(true)
	_show_lobby(message)


func _back_to_title() -> void:
	leave_room()
	get_tree().call_deferred("change_scene_to_file", TITLE_SCENE)


func send_chunk_mesh(id: int, arrays: Array, hull: PackedVector3Array) -> void:
	_receive_chunk_mesh.rpc_id(_guest_id, _round_id, id, arrays, hull)


@rpc("authority", "call_remote", "reliable")
func _receive_chunk_mesh(round_id: int, id: int, arrays: Array, hull: PackedVector3Array) -> void:
	if _running and _round_id == round_id:
		_replicas.add_chunk(id, arrays, hull)


func _send_shared_cue(cue: int, pitch: float) -> void:
	if _running and multiplayer.is_server() and _guest_id != 0:
		_receive_shared_cue.rpc_id(_guest_id, _round_id, cue, pitch)


@rpc("authority", "call_remote", "reliable", 4)
func _receive_shared_cue(round_id: int, cue: int, pitch: float) -> void:
	if _running and not multiplayer.is_server() and round_id == _round_id:
		sound.play_shared_cue(cue, pitch)
