extends Node3D

const EndlessCollectibleScript = preload("res://scripts/endless/EndlessCollectible.gd")

const BG_PANEL := Color(0.036, 0.068, 0.096, 0.88)
const ACCENT := Color(0.45, 0.93, 1.0)
const ACCENT_GOLD := Color(1.0, 0.86, 0.38)
const TEXT := Color(0.92, 0.97, 0.99)
const MUTED := Color(0.68, 0.79, 0.84)
const BTN_PRIMARY_BG := Color(0.11, 0.36, 0.44, 0.96)
const BTN_PRIMARY_HOVER := Color(0.16, 0.48, 0.58, 0.98)
const BTN_BG := Color(0.09, 0.16, 0.21, 0.92)
const BTN_HOVER := Color(0.15, 0.26, 0.33, 0.96)
const BTN_PRESSED := Color(0.06, 0.12, 0.16, 0.98)
const DANGER_BG := Color(0.24, 0.10, 0.12, 0.88)
const DANGER_HOVER := Color(0.36, 0.14, 0.17, 0.95)

var _cam_angle: float = 0.0

@onready var _sand_terrain: SandTerrain = $SandTerrain
@onready var _camera: Camera3D = $Camera3D


func _ready() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_VISIBLE)

	_sand_terrain.reset_world_origin_offset()
	_sand_terrain.set_terrain_preset(_backdrop_height, _backdrop_mag)
	_spawn_backdrop_props()
	_build_ui()


func _process(delta: float) -> void:
	_cam_angle += delta * 0.08
	if _camera != null:
		var x: float = -10.0 + sin(_cam_angle) * 4.5
		var y: float = 13.5 + sin(_cam_angle * 0.7) * 0.9
		var z: float = 28.0 + cos(_cam_angle * 0.6) * 2.5
		_camera.position = Vector3(x, y, z)
		_camera.look_at(Vector3(6.0, 2.5, -18.0), Vector3.UP)


func _backdrop_height(x: float, z: float) -> float:
	var slope: float = z * 0.18
	var ridge: float = 0.75 * sin(z * 0.08) * cos(x * 0.07)
	# Sweeping magnetized concave banked wave on the right side for a signature visual silhouette.
	var bank_u: float = clampf((x - 1.0) / 16.0, 0.0, 1.0)
	var bank: float = 11.5 * pow(bank_u, 2.5) * (0.65 + 0.35 * sin(z * 0.045 + 0.5))
	var left_wall: float = maxf(-16.0 - x, 0.0) * 0.34
	return slope + ridge + bank + left_wall


func _backdrop_mag(x: float, z: float) -> bool:
	var on_ribbon: bool = absf(x - sin(z * 0.04) * 4.0) <= 5.5
	var on_bank: bool = x >= 2.0 and x <= 20.0
	return on_ribbon or on_bank


func _spawn_backdrop_props() -> void:
	var props := Node3D.new()
	props.name = "BackdropProps"
	add_child(props)

	for i: int in range(3):
		var rz: float = -6.0 - float(i) * 14.0
		var rx: float = 4.0 + float(i) * 2.5
		var ry: float = _sand_terrain.get_height_at_world_pos(Vector3(rx, 0.0, rz)) + 6.5
		var ring = EndlessCollectibleScript.new()
		ring.setup(EndlessCollectibleScript.Kind.SKY_RING, Vector3(rx, ry, rz), -0.25)
		props.add_child(ring)

	for i: int in range(6):
		var cz: float = 8.0 - float(i) * 7.5
		var cx: float = 11.5 + sin(float(i) * 0.5) * 1.8
		var cy: float = _sand_terrain.get_height_at_world_pos(Vector3(cx, 0.0, cz)) + 1.8
		var crystal = EndlessCollectibleScript.new()
		crystal.setup(EndlessCollectibleScript.Kind.CRYSTAL, Vector3(cx, cy, cz), 0.0)
		props.add_child(crystal)


func _build_ui() -> void:
	var canvas := CanvasLayer.new()
	canvas.layer = 10
	add_child(canvas)

	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(root)

	# Subtle left gradient scrim so menu typography stays razor-sharp against the 3D canyon.
	var scrim := ColorRect.new()
	scrim.color = Color(0.02, 0.04, 0.06, 0.42)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	scrim.offset_right = 520.0
	root.add_child(scrim)

	# Main menu card on the left-center
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	panel.offset_left = 56.0
	panel.offset_right = 466.0
	panel.offset_top = -255.0
	panel.offset_bottom = 255.0
	var p_style := _style(BG_PANEL, 28, 12)
	p_style.border_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.30)
	p_style.set_border_width_all(1)
	panel.add_theme_stylebox_override("panel", p_style)
	root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var title := _label(vbox, "COCOON", 46, TEXT)
	title.add_theme_color_override("font_outline_color", Color(0.02, 0.06, 0.09, 0.9))
	title.add_theme_constant_override("outline_size", 4)

	var subtitle := _label(vbox, "沙海驰行 · ENDLESS DRIFT", 17, ACCENT)
	var tagline := _label(vbox, "以 30 m/s 狂飙，实时把荒漠铁砂塑成你的专属赛道", 13, MUTED)
	tagline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var spacer := Control.new()
	spacer.custom_minimum_size.y = 8.0
	vbox.add_child(spacer)

	_add_mode_button(
		vbox,
		"开始无尽驰行 · Endless Drift",
		"无限 2D 峡谷 · 超级大弯 · 沙暴追逐 · 特技连击",
		"res://scenes/endless/EndlessDrift.tscn",
		true
	)
	_add_mode_button(
		vbox,
		"新手教学 · Tutorial",
		"2 分钟交互上手「磁坡飞跃」与「磁弧墙过弯」",
		"res://scenes/endless/EndlessTutorial.tscn",
		false
	)
	_add_mode_button(
		vbox,
		"运动实验场 · Movement Playground",
		"自由滑行、实时调参与物理手感测试沙盒",
		"res://scenes/playground/MovementPlayground.tscn",
		false
	)

	vbox.add_child(HSeparator.new())

	var footer_row := HBoxContainer.new()
	footer_row.add_theme_constant_override("separation", 10)
	vbox.add_child(footer_row)

	var legacy_btn := _simple_button(footer_row, "原始场景 Main", false)
	legacy_btn.pressed.connect(_open_scene.bind("res://scenes/Main.tscn"))

	var quit_btn := _simple_button(footer_row, "退出游戏", true)
	quit_btn.pressed.connect(func() -> void: get_tree().quit())

	# Bottom-right quick controls badge
	var hint_panel := PanelContainer.new()
	hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	hint_panel.offset_left = -520.0
	hint_panel.offset_right = -24.0
	hint_panel.offset_top = -78.0
	hint_panel.offset_bottom = -24.0
	hint_panel.add_theme_stylebox_override("panel", _style(Color(0.036, 0.068, 0.096, 0.78), 12, 8))
	root.add_child(hint_panel)
	var hint := _label(
		hint_panel,
		"Shift/C 滑行 · Space 跳跃 · LMB 航向塑形(左右调弧/上下调高)\n1-3 / 滚轮切换模块 · Q 慢放塑形开关 · ESC 暂停与切场景",
		13,
		MUTED
	)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func _add_mode_button(parent: VBoxContainer, title_text: String, desc_text: String, scene_path: String, primary: bool) -> void:
	var btn := Button.new()
	btn.custom_minimum_size.y = 62.0 if primary else 56.0
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.text = "%s\n%s" % [title_text, desc_text]
	btn.add_theme_font_size_override("font_size", 16 if primary else 15)
	btn.add_theme_color_override("font_color", TEXT)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	var normal := _style(BTN_PRIMARY_BG if primary else BTN_BG, 14, 8)
	if primary:
		normal.border_color = ACCENT
		normal.set_border_width_all(1)
	var hover := _style(BTN_PRIMARY_HOVER if primary else BTN_HOVER, 14, 8)
	hover.border_color = ACCENT
	hover.set_border_width_all(1)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", _style(BTN_PRESSED, 14, 8))
	btn.pressed.connect(_open_scene.bind(scene_path))
	parent.add_child(btn)


func _simple_button(parent: Control, caption: String, danger: bool) -> Button:
	var btn := Button.new()
	btn.text = caption
	btn.custom_minimum_size.y = 38.0
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", TEXT)
	btn.add_theme_stylebox_override("normal", _style(DANGER_BG if danger else BTN_BG, 10, 6))
	btn.add_theme_stylebox_override("hover", _style(DANGER_HOVER if danger else BTN_HOVER, 10, 6))
	btn.add_theme_stylebox_override("pressed", _style(BTN_PRESSED, 10, 6))
	parent.add_child(btn)
	return btn


func _open_scene(path: String) -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	get_tree().change_scene_to_file(path)


func _label(parent: Control, value: String, size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.text = value
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", color)
	parent.add_child(lbl)
	return lbl


func _style(bg: Color, pad: int, rad: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(rad)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s
