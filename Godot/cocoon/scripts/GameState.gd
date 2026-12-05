extends Node

const Options = preload("res://scripts/GameOptions.gd")
const SettingsMenu = preload("res://scripts/SettingsMenu.gd")
const UI = preload("res://scripts/CocoonUI.gd")
const TITLE_SCENE: String = "res://scenes/Title.tscn"
const EXPLORE_SCENE: String = "res://scenes/tutorial/05_Explore.tscn"
const BASE_MOUSE_SENSITIVITY: float = 0.0022

const CHALLENGE_SCENES: Array[String] = [
	"res://scenes/tutorial/06_ArrowCorridor.tscn",
	"res://scenes/tutorial/07_HalfPipe.tscn",
	"res://scenes/tutorial/08_IronSphere.tscn",
	"res://scenes/Main.tscn",
	"res://scenes/tutorial/09_Foundry.tscn",
	"res://scenes/tutorial/10_Drawbridge.tscn",
	"res://scenes/tutorial/11_Arena.tscn",
]

const QUICK_JUMP_ITEMS: Array[Dictionary] = [
	{"label": "自由探索大厅", "path": "res://scenes/tutorial/05_Explore.tscn"},
	{"label": "01 · 移动", "path": "res://scenes/tutorial/01_Movement.tscn"},
	{"label": "02 · 磁化笔刷", "path": "res://scenes/tutorial/02_Brush.tscn"},
	{"label": "03 · 地形改造", "path": "res://scenes/tutorial/03_Terrain.tscn"},
	{"label": "04 · 磁力塑形", "path": "res://scenes/tutorial/04_Lift.tscn"},
	{"label": "挑战 · 暗箭长廊", "path": "res://scenes/tutorial/06_ArrowCorridor.tscn"},
	{"label": "挑战 · 极速碗池", "path": "res://scenes/tutorial/07_HalfPipe.tscn"},
	{"label": "挑战 · 铁球压板", "path": "res://scenes/tutorial/08_IronSphere.tscn"},
	{"label": "挑战 · 磁豺电路", "path": "res://scenes/Main.tscn"},
	{"label": "挑战 · 余砂铸坊", "path": "res://scenes/tutorial/09_Foundry.tscn"},
	{"label": "挑战 · 回砂船坞", "path": "res://scenes/tutorial/10_Drawbridge.tscn"},
	{"label": "挑战 · 磁砂竞技场", "path": "res://scenes/tutorial/11_Arena.tscn"},
	{"label": "测试 · 高密度测试场", "path": "res://scenes/tutorial/12_ArenaTest.tscn"},
]

enum SculptMode {
	PREVIEW_SCULPT = 0, # 默认：左键按住预览·松手生成（原地=土堆 · 划动=磁墙 · 停住加高=斜坡） + 右键消磁/挖槽
	CLASSIC_BRUSH = 1,  # 经典原版笔刷（对照基准）
}

enum SculptShape { WALL = 0, RAMP = 1, FINE_BRUSH = 2 }

const SCULPT_SHAPES: Array[Dictionary] = [
	{"id": SculptShape.WALL, "key": "wall", "name": "磁墙", "short": "磁墙", "desc": "等高硬朗墙 · 原地短按=磁柱", "accent": Color(0.28, 0.94, 1.0, 0.96), "is_preview_construct": true},
	{"id": SculptShape.RAMP, "key": "ramp", "name": "磁坡", "short": "磁坡", "desc": "贴地起坡 · 瞄高台自动吸附", "accent": Color(0.42, 0.98, 0.68, 0.96), "is_preview_construct": true},
	{"id": SculptShape.FINE_BRUSH, "key": "fine_brush", "name": "细笔刷", "short": "细笔刷", "desc": "小半径实时塑形 · 细导线/微调", "accent": Color(1.0, 0.80, 0.34, 0.96), "is_preview_construct": false},
]

signal sculpt_mode_changed(new_mode: int)
signal sculpt_shape_changed(new_shape: int)
signal input_method_changed(gamepad: bool)

var options := Options.new()
var mouse_sensitivity: float:
	get: return BASE_MOUSE_SENSITIVITY * options.values.mouse
var using_controller: bool = false
var sculpt_mode: int = SculptMode.PREVIEW_SCULPT
var sculpt_shape: int = SculptShape.WALL
var completed_challenges: Dictionary = {}

var is_paused: bool = false
var active_modal_close_callback: Callable = Callable()
var _is_transitioning: bool = false
var _hit_flash_alpha: float = 0.0
var _menu_previous_tree_pause: bool = false
var _menu_previous_mouse_mode := DisplayServer.MOUSE_MODE_CAPTURED

var _fx_layer: CanvasLayer
var _hit_flash_rect: ColorRect
var _fade_rect: ColorRect
var _pause_layer: CanvasLayer
var _pause_root: Control
var _pause_header: Label
var _resume_button: Button
var _leave_room_button: Button
var _solo_settings: VBoxContainer
var _settings_menu: SettingsMenu
var _settings_focus: Control
var _settings_hidden: Control
var _metrics_panel: PanelContainer
var _metrics_label: Label
var _metrics_timer: float = 0.0
var _sculpt_mode_buttons: Array[Button] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	options.load_from_disk()
	options.apply_runtime(get_tree().root)
	get_tree().root.size_changed.connect(_update_render_scale)
	if options.values.window_custom:
		options.apply_window(options.values.window_mode, options.values.resolution)
		_update_render_scale.call_deferred()
	options.bindings_changed.connect(func() -> void: input_method_changed.emit(using_controller))
	_build_overlays()
	_build_metrics()
	_settings_menu = SettingsMenu.new()
	_settings_menu.options = options
	_settings_menu.dismissed.connect(_restore_settings_menu)
	add_child(_settings_menu)
	get_tree().scene_changed.connect(_style_world_labels)
	_refresh_sculpt_mode_ui()


func _update_render_scale() -> void:
	if _settings_menu != null and _settings_menu.is_previewing_display():
		return
	options.apply_render_scale(get_tree().root)


func _process(delta: float) -> void:
	if _hit_flash_alpha > 0.0 and _hit_flash_rect != null:
		_hit_flash_alpha = maxf(_hit_flash_alpha - delta / 0.28, 0.0)
		_hit_flash_rect.color = Color(0.92, 0.14, 0.10, _hit_flash_alpha * 0.45)
		_hit_flash_rect.visible = _hit_flash_alpha > 0.005
	_update_metrics(delta)


func _input(event: InputEvent) -> void:
	if _is_transitioning:
		return
	var was_controller := using_controller
	if event is InputEventJoypadButton and event.pressed:
		using_controller = true
	elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.27:
		using_controller = true
	elif (event is InputEventKey and event.pressed) or (event is InputEventMouseButton and event.pressed):
		using_controller = false
	elif event is InputEventMouseMotion and event.relative.length_squared() > 4.0:
		using_controller = false
	if was_controller != using_controller:
		input_method_changed.emit(using_controller)

	if _settings_menu.visible:
		if _settings_menu.handle_input(event):
			get_viewport().set_input_as_handled()
		return

	var cancel := event.is_action_pressed("ui_cancel")
	if cancel or event.is_action_pressed("pause_menu"):
		if active_modal_close_callback.is_valid():
			if cancel:
				get_viewport().set_input_as_handled()
				active_modal_close_callback.call()
			return
		var cur: Node = get_tree().current_scene
		if cur != null and cur.scene_file_path == TITLE_SCENE:
			return
		get_viewport().set_input_as_handled()
		if cancel and not is_paused and cur != null and cur.has_method("handle_menu_back"):
			if cur.handle_menu_back(event):
				return
		set_paused(not is_paused)
		return

	if not is_paused and not active_modal_close_callback.is_valid() and event.is_action_pressed("sculpt_mode"):
		var scene := get_tree().current_scene
		if scene != null and scene.scene_file_path != TITLE_SCENE:
			toggle_vector_ab_mode()
			get_viewport().set_input_as_handled()


func set_paused(paused: bool) -> void:
	if paused == is_paused:
		return
	var scene: Node = get_tree().current_scene
	var live_session: bool = scene != null and scene.has_method("set_local_menu_open")
	if paused:
		_menu_previous_tree_pause = get_tree().paused
		_menu_previous_mouse_mode = DisplayServer.mouse_get_mode()
	is_paused = paused
	if _pause_layer != null:
		_pause_layer.visible = paused
	if _pause_header != null:
		_pause_header.text = "联机菜单" if live_session else "游戏暂停"
		_leave_room_button.visible = live_session
		_solo_settings.visible = not live_session
		if paused:
			_resume_button.grab_focus()
	if live_session:
		scene.set_local_menu_open(paused)
	else:
		get_tree().paused = paused or _menu_previous_tree_pause
		DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_VISIBLE if paused else _menu_previous_mouse_mode)


func open_settings(source: Control, hide_controls: Control = null) -> void:
	if _is_transitioning or _settings_menu.visible:
		return
	_settings_focus = source
	_settings_hidden = hide_controls
	if is_paused:
		_pause_layer.hide()
	elif is_instance_valid(_settings_hidden):
		_settings_hidden.hide()
	_settings_menu.open()


func _restore_settings_menu() -> void:
	if is_paused:
		_pause_layer.show()
	if is_instance_valid(_settings_hidden):
		_settings_hidden.show()
	if is_instance_valid(_settings_focus):
		_settings_focus.grab_focus()
	_settings_hidden = null
	_settings_focus = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _settings_menu != null:
		_settings_menu.flush()


func _build_metrics() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 89
	add_child(layer)
	var canvas := UI.root(layer)
	_metrics_panel = UI.panel(UI.EDGE, 10.0)
	_metrics_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	canvas.add_child(_metrics_panel)
	UI.anchor(_metrics_panel, 1.0, 1.0, 1.0, 1.0, Vector4(-282, -62, -24, -22))
	_metrics_label = UI.label("", 14)
	_metrics_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_metrics_panel.add_child(_metrics_label)
	_metrics_panel.hide()


func _update_metrics(delta: float) -> void:
	if not options.values.show_fps and not options.values.show_network:
		_metrics_panel.hide()
		_metrics_timer = 0.0
		return
	_metrics_timer -= delta
	if _metrics_timer > 0.0:
		return
	_metrics_timer = 0.4
	var lines := PackedStringArray()
	if options.values.show_fps:
		var fps := Engine.get_frames_per_second()
		lines.append("%d FPS  ·  %.1f ms/帧" % [fps, 1000.0 / maxf(fps, 1.0)])
	if options.values.show_network:
		var api := get_tree().get_multiplayer()
		var enet := api.multiplayer_peer as ENetMultiplayerPeer
		if enet != null:
			var peers := api.get_peers()
			if enet.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and not peers.is_empty():
				var remote := enet.get_peer(peers[0])
				if remote != null and remote.get_state() == ENetPacketPeer.STATE_CONNECTED:
					var rtt := remote.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)
					var jitter := remote.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME_VARIANCE)
					var loss := remote.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS)
					lines.append("延迟 %.0f ms  ·  抖动 %.0f ms" % [rtt, jitter])
					lines.append("可靠包丢失率 %.1f%%" % (100.0 * loss / ENetPacketPeer.PACKET_LOSS_SCALE))
			else:
				lines.append("联机  ·  等待连接")
	_metrics_label.text = "\n".join(lines)
	_metrics_panel.visible = not lines.is_empty()


func mark_challenge_completed(scene_path: String) -> void:
	if scene_path.is_empty():
		return
	completed_challenges[scene_path] = true


func is_challenge_completed(scene_path: String) -> bool:
	return completed_challenges.get(scene_path, false) == true


func get_completed_count() -> int:
	var count: int = 0
	for p: String in CHALLENGE_SCENES:
		if is_challenge_completed(p):
			count += 1
	return count


func get_total_challenges() -> int:
	return CHALLENGE_SCENES.size()


func set_sculpt_mode(mode: int) -> void:
	var clamped: int = SculptMode.PREVIEW_SCULPT if mode == 0 else SculptMode.CLASSIC_BRUSH
	if clamped == sculpt_mode:
		_refresh_sculpt_mode_ui()
		return
	sculpt_mode = clamped
	_refresh_sculpt_mode_ui()
	sculpt_mode_changed.emit(sculpt_mode)


func toggle_vector_ab_mode() -> void:
	if sculpt_mode == SculptMode.PREVIEW_SCULPT:
		set_sculpt_mode(SculptMode.CLASSIC_BRUSH)
	else:
		set_sculpt_mode(SculptMode.PREVIEW_SCULPT)


func get_sculpt_shape_info(shape_id: int = -1) -> Dictionary:
	return SCULPT_SHAPES[clampi(sculpt_shape if shape_id < 0 else shape_id, 0, SCULPT_SHAPES.size() - 1)]


func set_sculpt_shape(new_shape: int, notify: bool = true) -> void:
	var wrapped: int = posmod(new_shape, SCULPT_SHAPES.size())
	if wrapped == sculpt_shape:
		return
	sculpt_shape = wrapped
	if notify:
		sculpt_shape_changed.emit(sculpt_shape)


func cycle_sculpt_shape(step: int) -> void:
	set_sculpt_shape(sculpt_shape + step)


func get_sculpt_mode_label(mode: int = -1) -> String:
	var m: int = sculpt_mode if mode < 0 else mode
	if m == SculptMode.PREVIEW_SCULPT:
		var names: PackedStringArray = PackedStringArray()
		for shape: Dictionary in SCULPT_SHAPES:
			var shape_name: String = shape["name"]
			names.append("【%s】" % shape_name if shape["id"] == sculpt_shape else shape_name)
		return " · ".join(names) + "   |   滚轮切换 · 左键塑形 · 右键消磁/挖槽"
	return "经典原版笔刷（左键抬砂 · 右键消磁/挖槽）   [V 切回预览塑形]"


func get_sculpt_mode_short(mode: int = -1) -> String:
	var m: int = sculpt_mode if mode < 0 else mode
	if m == SculptMode.PREVIEW_SCULPT:
		return "预览塑形"
	return "经典笔刷"


func _get_sculpt_mode_accent(mode: int) -> Color:
	if mode == SculptMode.PREVIEW_SCULPT:
		return get_sculpt_shape_info()["accent"]
	return Color(0.56, 0.68, 0.74, 0.85)


func _refresh_sculpt_mode_ui() -> void:
	for i: int in range(_sculpt_mode_buttons.size()):
		var choice := _sculpt_mode_buttons[i]
		choice.set_pressed_no_signal(i == sculpt_mode)


func flash_hit() -> void:
	_hit_flash_alpha = 1.0
	if _hit_flash_rect != null:
		_hit_flash_rect.color = Color(0.92, 0.14, 0.10, 0.45)
		_hit_flash_rect.visible = true


func transition_to_scene(scene_path: String, bright_clear: bool = false) -> void:
	if scene_path.is_empty() or _is_transitioning:
		return
	active_modal_close_callback = Callable()
	if _settings_menu.visible:
		_settings_menu.close()
	_is_transitioning = true
	set_paused(false)
	get_tree().paused = false

	var tint: Color = Color(0.78, 0.96, 1.0, 0.0) if bright_clear else Color(0.03, 0.05, 0.07, 0.0)
	if _fade_rect != null:
		_fade_rect.visible = true
		_fade_rect.color = tint
		var tw_in: Tween = create_tween()
		tw_in.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tw_in.tween_property(_fade_rect, "color:a", 1.0, 0.20)
		await tw_in.finished

	get_tree().change_scene_to_file(scene_path)
	await get_tree().process_frame

	if _fade_rect != null:
		var tw_out: Tween = create_tween()
		tw_out.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tw_out.tween_property(_fade_rect, "color:a", 0.0, 0.22)
		await tw_out.finished
		_fade_rect.visible = false

	_is_transitioning = false


func _build_overlays() -> void:
	# FX overlay (hit flash + scene transitions)
	_fx_layer = CanvasLayer.new()
	_fx_layer.name = "GlobalFX"
	_fx_layer.layer = 90
	_fx_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_fx_layer)

	_hit_flash_rect = ColorRect.new()
	_hit_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hit_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hit_flash_rect.color = Color(0.92, 0.14, 0.10, 0.0)
	_hit_flash_rect.visible = false
	_fx_layer.add_child(_hit_flash_rect)

	_fade_rect = ColorRect.new()
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.color = Color(0.03, 0.05, 0.07, 0.0)
	_fade_rect.visible = false
	_fx_layer.add_child(_fade_rect)

	# Esc Pause Menu
	_pause_layer = CanvasLayer.new()
	_pause_layer.name = "PauseOverlay"
	_pause_layer.layer = 100
	_pause_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_pause_layer.visible = false
	add_child(_pause_layer)

	var dim: ColorRect = ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = UI.SCRIM
	_pause_layer.add_child(dim)

	_pause_root = UI.root(_pause_layer)
	var center := CenterContainer.new()
	_pause_root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := UI.panel(UI.TEAL, 22.0)
	panel.custom_minimum_size.x = 650.0
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	_pause_header = UI.label("游戏暂停", 32)
	vbox.add_child(_pause_header)

	_resume_button = _make_button("继续游戏", true)
	_resume_button.pressed.connect(func(): set_paused(false))
	vbox.add_child(_resume_button)

	_leave_room_button = _make_button("离开联机房间", false)
	_leave_room_button.pressed.connect(func() -> void:
		var scene := get_tree().current_scene
		set_paused(false)
		if scene != null and scene.has_method("leave_room"):
			scene.leave_room()
	)
	vbox.add_child(_leave_room_button)

	var settings_button := _make_button("设置", false)
	settings_button.pressed.connect(func() -> void: open_settings(settings_button))
	vbox.add_child(settings_button)

	_solo_settings = VBoxContainer.new()
	_solo_settings.add_theme_constant_override("separation", 10)
	vbox.add_child(_solo_settings)

	var mode_header: Label = Label.new()
	mode_header.text = "塑形模式"
	mode_header.add_theme_font_size_override("font_size", 14)
	mode_header.add_theme_color_override("font_color", Color(0.65, 0.85, 0.9))
	_solo_settings.add_child(mode_header)

	var mode_row: HBoxContainer = HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 8)
	_solo_settings.add_child(mode_row)

	_sculpt_mode_buttons.clear()
	var mode_titles: Array[String] = ["预览塑形", "经典笔刷"]
	for i: int in range(mode_titles.size()):
		var m_btn: Button = _make_button(mode_titles[i], false)
		m_btn.toggle_mode = true
		m_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var mode_val: int = i
		m_btn.pressed.connect(func(): set_sculpt_mode(mode_val))
		mode_row.add_child(m_btn)
		_sculpt_mode_buttons.append(m_btn)

	var jump_header: Label = Label.new()
	jump_header.text = "关卡导航"
	jump_header.add_theme_font_size_override("font_size", 14)
	jump_header.add_theme_color_override("font_color", Color(0.65, 0.85, 0.9))
	_solo_settings.add_child(jump_header)

	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	_solo_settings.add_child(grid)

	for item: Dictionary in QUICK_JUMP_ITEMS:
		var btn: Button = _make_button(item["label"], false)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 14)
		var target: String = item["path"]
		btn.pressed.connect(func(): transition_to_scene(target, false))
		grid.add_child(btn)

	var footer: HBoxContainer = HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	vbox.add_child(footer)

	var title_btn: Button = _make_button("返回标题", false)
	title_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_btn.pressed.connect(func(): transition_to_scene(TITLE_SCENE, false))
	footer.add_child(title_btn)

	var quit_btn: Button = _make_button("退出游戏", false)
	quit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quit_btn.pressed.connect(func(): get_tree().quit())
	footer.add_child(quit_btn)


func _make_button(label_text: String, accent: bool) -> Button:
	return UI.button(label_text, accent)


func _style_world_labels() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	for node: Node in scene.find_children("*", "Label3D", true, false):
		UI.world_text(node as Label3D)
