extends Node3D

const DesertMonolithScript = preload("res://scripts/endless/DesertMonolith.gd")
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
	_sand_terrain.set_physics_process(false)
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

	var monolith_placements: Array[Vector3] = [
		Vector3(-20.0, 9.0, -14.0),
		Vector3(-23.0, 12.0, -27.0),
		Vector3(-17.5, 8.0, -39.0),
	]
	for i: int in range(monolith_placements.size()):
		var placement := monolith_placements[i]
		var size := Vector3(2.4, placement.y, 2.2)
		var world_pos := Vector3(placement.x, 0.0, placement.z)
		world_pos.y = _sand_terrain.get_height_at_world_pos(world_pos) + size.y * 0.5 - 0.6
		props.add_child(DesertMonolithScript.create(props.to_local(world_pos), size, float(i + 1)))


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
	panel.offset_left = 64.0
	panel.offset_right = 344.0
	panel.offset_top = -237.0
	panel.offset_bottom = 237.0
	var p_style := _style(BG_PANEL, 26, 12)
	p_style.border_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.28)
	p_style.set_border_width_all(1)
	panel.add_theme_stylebox_override("panel", p_style)
	root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var title := _label(vbox, "COCOON", 44, TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_outline_color", Color(0.02, 0.06, 0.09, 0.9))
	title.add_theme_constant_override("outline_size", 4)

	var spacer := Control.new()
	spacer.custom_minimum_size.y = 6.0
	vbox.add_child(spacer)

	_add_mode_button(vbox, "地质沙盒 · Geo Sandbox", "res://scenes/geo/GeoSandbox.tscn", true)
	_add_mode_button(vbox, "开放竞技场", "res://scenes/arena/OpenArena.tscn", false)
	_add_mode_button(vbox, "联机竞技", "res://scenes/pvp/PvPLobby.tscn", false)
	_add_mode_button(vbox, "开始驰行", "res://scenes/endless/EndlessDrift.tscn", false)
	_add_mode_button(vbox, "新手教学", "res://scenes/endless/EndlessTutorial.tscn", false)
	_add_mode_button(vbox, "运动实验场", "res://scenes/playground/MovementPlayground.tscn", false)

	vbox.add_child(HSeparator.new())

	var quit_btn := _simple_button(vbox, "退出", true)
	quit_btn.pressed.connect(func() -> void: get_tree().quit())


func _add_mode_button(parent: VBoxContainer, title_text: String, scene_path: String, primary: bool) -> void:
	var btn := Button.new()
	btn.custom_minimum_size.y = 48.0 if primary else 44.0
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.text = title_text
	btn.add_theme_font_size_override("font_size", 18 if primary else 16)
	btn.add_theme_color_override("font_color", TEXT)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	var normal := _style(BTN_PRIMARY_BG if primary else BTN_BG, 10, 8)
	if primary:
		normal.border_color = ACCENT
		normal.set_border_width_all(1)
	var hover := _style(BTN_PRIMARY_HOVER if primary else BTN_HOVER, 10, 8)
	hover.border_color = ACCENT
	hover.set_border_width_all(1)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", _style(BTN_PRESSED, 10, 8))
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
