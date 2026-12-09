extends CanvasLayer

signal terrain_reset_requested
signal zone_requested(zone: int)

const TuningPresets = preload("res://scripts/movement/TuningPresets.gd")
const EquipmentPanel = preload("res://scripts/ui/EquipmentPanel.gd")
const EquipmentRegistry = preload("res://scripts/equipment/EquipmentRegistry.gd")

const TIER_COLORS := [Color(0.78, 0.87, 0.92), Color(0.45, 0.93, 1.0), Color(1.0, 0.76, 0.31), Color(1.0, 0.42, 0.33)]
const ACCENT := Color(0.45, 0.93, 1.0)
const TEXT := Color(0.89, 0.95, 0.97)
const MUTED := Color(0.66, 0.77, 0.82)
const SURFACES := {
	"magnetized": "磁化铁砂",
	"loose": "散沙",
	"ground": "普通地面",
	"air": "腾空",
}
const SCULPT_LABELS := ["磁弧墙", "磁坡", "细笔刷", "垂直磁墙", "智能笔刷"]
const ZONES := ["斜坡弹射区", "磁化波浪丘", "碗池与钢化反射区", "自由塑形与靶场区"]
const PARAMETERS := [
	[&"mag_curve_max_angle_deg", "磁附最大倾角 (°)", 55.0, 86.0, 1.0, 0],
	[&"mag_curve_min_speed", "磁附最低速度 (m/s)", 2.0, 16.0, 0.5, 1],
	[&"mag_curve_adhesion", "磁力吸附强度", 5.0, 48.0, 1.0, 0],
	[&"mag_curve_camera_roll_deg", "曲面视角倾斜 (°)", 0.0, 18.0, 1.0, 0],
	[&"landing_redirect_efficiency", "坡面转化效率", 0.0, 0.80, 0.05, 2],
	[&"landing_standing_scrub", "站立着陆阻力", 0.0, 0.80, 0.05, 2],
	[&"gravity", "重力 (m/s²)", 5.0, 40.0, 0.5, 1],
	[&"air_gravity_scale", "空中重力倍率", 0.25, 1.00, 0.05, 2],
	[&"slide_friction_magnetized", "磁化滑动摩擦", 0.0, 0.25, 0.005, 3],
	[&"slide_friction_loose", "散沙滑动摩擦", 0.0, 0.40, 0.005, 3],
	[&"slide_air_drag_quad", "二次风阻", 0.0, 0.025, 0.0005, 4],
	[&"slide_carve_rate", "转向速率 (rad/s)", 0.0, 6.0, 0.05, 2],
	[&"slide_entry_boost", "入滑推力 (m/s)", 0.0, 5.0, 0.1, 1],
	[&"slide_max_speed_safety", "滑行限速 (m/s)", 15.0, 65.0, 1.0, 0],
	[&"run_speed", "跑步速度 (m/s)", 3.0, 16.0, 0.25, 2],
	[&"launch_min_speed", "起飞最低速度 (m/s)", 4.0, 20.0, 0.5, 1],
	[&"launch_curvature_threshold", "离地曲率阈值", 0.40, 1.50, 0.05, 2],
	[&"launch_lookahead_time", "前瞻采样 (s)", 0.03, 0.18, 0.01, 2],
	[&"jump_velocity", "跳跃初速 (m/s)", 5.0, 14.0, 0.1, 1],
]

const MAG_GUN_PARAMETERS := [
	[&"mag_gun_capped_speed", "限速变轨上限 (m/s)", 12.0, 34.0, 0.5, 1],
	[&"mag_grapple_slingshot_accel", "钩爪侧甩加速度 (m/s²)", 0.0, 56.0, 0.5, 1],
]


var _mag_mode_button: Button
var _player: Player
var _equipment_drawer: PanelContainer
var _equipment: EquipmentPanel
var _force_strip: VBoxContainer
var _tier: Label
var _forces: Label
var _equipment_status: Label
var _bounce: Label
var _feedback: Label
var _feedback_remaining := 0.0
var _tuning_slot := ""
const ALL_PARAMETERS := TuningPresets.MACRO_CONTROLS + PARAMETERS
var _root: Control
var _drawer: PanelContainer
var _crosshair: Label
var _speed: Label
var _speed_bar: ProgressBar
var _readout: Label
var _state: Label
var _tools: Array[Label] = []
var _slide_toggle: CheckBox
var _launch_toggle: CheckBox
var _mag_curve_toggle: CheckBox
var _landing_toggle: CheckBox
var _sliders: Dictionary = {}
var _values: Dictionary = {}


func _ready() -> void:
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	_build_telemetry()
	_build_crosshair()
	_build_sculpt_bar()
	_build_drawer()
	_build_equipment()
	set_drawer_open(false)


func bind_player(player: Player) -> void:
	_player = player
	_equipment.bind_loadout(_player.get_equipment_loadout())
	_bind_kinetic_gauge()
	_player.sculpt_shape_changed.connect(_set_active_tool)
	_player.mouse_capture_changed.connect(_on_mouse_capture_changed)
	_set_active_tool(_player.sculpt_shape)
	_on_mouse_capture_changed(DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED)
	_sync_parameters()


func _process(delta: float) -> void:
	if _player == null:
		return
	_feedback_remaining = maxf(0.0, _feedback_remaining - delta)
	_feedback.visible = _feedback_remaining > 0.0
	var data: Dictionary = _player.get_movement_telemetry()
	if _force_strip.visible:
		_update_force_strip(data)
	_speed.text = "%.1f m/s" % data.speed_3d
	_speed_bar.max_value = _player.movement_config.slide_max_speed_safety
	_speed_bar.value = data.speed_3d
	_state.text = "SLIDE" if data.is_sliding else ("RUN" if data.on_floor else "AIR")
	if data.on_mag_curve:
		_state.text = "MAG CURVE"
	elif not data.on_floor:
		match data.air_origin_kind:
			"launch":
				_state.text = "LAUNCH"
			"jump":
				_state.text = "JUMP"
	_state.add_theme_color_override("font_color", ACCENT if data.is_sliding else MUTED)
	_readout.text = "水平 %5.1f    垂直 %+5.1f m/s\n峰值 %5.1f m/s    坡度 %4.1f°\n%s    %+5.1f m/s²" % [
		data.horiz_speed, data.vert_speed, data.peak_speed, data.slope_deg,
		SURFACES.get(data.surface_kind, SURFACES.ground), data.accel_signed,
	]
	if not data.on_floor and data.air_origin_kind == "launch":
		_readout.text += "\n起飞 %.1f m/s · %+.0f°" % [data.last_launch_speed, data.last_launch_angle_deg]
	elif data.last_air_time > 0.0 and data.last_air_kind == "launch":
		_readout.text += "\n上次起飞 %.1f m/s · %+.0f° · 距 %.1f m · %.2f s" % [
			data.last_launch_speed, data.last_launch_angle_deg, data.last_air_distance, data.last_air_time,
		]
	elif data.last_air_time > 0.0:
		_readout.text += "\n上次飞行 · 距 %.1f m · %.2f s" % [data.last_air_distance, data.last_air_time]

	if data.last_landing_speed_in > 1.0:
		_readout.text += "\n落地留速 %d%% (%.1f → %.1f m/s)" % [
			int(round(data.last_landing_retention * 100.0)), data.last_landing_speed_in, data.last_landing_speed_out,
		]


func _update_force_strip(data: Dictionary) -> void:
	var tier: String = data.speed_tier
	_tier.text = tier
	_tier.add_theme_color_override("font_color", TIER_COLORS[tier.substr(1, 1).to_int() - 1])
	_forces.text = "重力 %+.1f | 磁轨 %+.1f | 摩擦 −%.1f | 风阻 −%.1f m/s²" % [
		data.force_gravity_accel, data.force_mag_rail_accel, data.force_friction_decel, data.force_drag_decel,
	]
	_bounce.visible = data.last_hardened_bounce_speed > 0.0
	if _bounce.visible:
		_bounce.text = "上次钢化反弹 %.1f m/s" % data.last_hardened_bounce_speed
	var weapon := EquipmentRegistry.get_item(_player.get_active_weapon_id())
	var brush := _player.get_smart_brush_hud_state()
	var brush_status: String = brush.get("label", "已启用") if brush.get("active", false) else "未选中"
	_equipment_status.text = "%s · 智能笔刷 %s\n磁力枪 · %s" % [
		weapon.get("name", "无武器"), brush_status, ArenaPhysicsConfig.get_mag_gun_mode_name(),
	]


func _bind_kinetic_gauge() -> void:
	var gauge := KineticGauge.new()
	_root.add_child(gauge)
	gauge.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	gauge.offset_left = -250.0
	gauge.offset_right = 250.0
	gauge.offset_top = -144.0
	gauge.offset_bottom = -80.0
	_player.kinetic_state_changed.connect(
		func(kinetic: float, charge: float, charging: bool, ready: bool, cooldown: float, charge_time: float) -> void:
			gauge.kinetic = kinetic
			gauge.charge = charge
			gauge.charging = charging
			gauge.wave_ready = ready
			gauge.cooldown = cooldown
			gauge.charge_time = charge_time
	)


func _build_equipment() -> void:
	_equipment_drawer = _panel()
	_equipment_drawer.mouse_filter = Control.MOUSE_FILTER_STOP
	_equipment_drawer.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_equipment_drawer.offset_left = -350.0
	_equipment_drawer.offset_right = 350.0
	_equipment_drawer.offset_top = -225.0
	_equipment_drawer.offset_bottom = 225.0
	var scroll := ScrollContainer.new()
	_equipment_drawer.add_child(scroll)
	_equipment = EquipmentPanel.new()
	_equipment.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_equipment)
	_equipment_drawer.hide()


func is_equipment_open() -> bool:
	return _equipment_drawer.visible


func set_equipment_open(open: bool) -> void:
	_equipment_drawer.visible = open


func cycle_mag_gun_mode() -> void:
	ArenaPhysicsConfig.mag_gun_mode = (ArenaPhysicsConfig.mag_gun_mode + 1) % 3
	_sync_mag_gun_controls()
	_show_feedback("磁力枪模式：%s" % ArenaPhysicsConfig.get_mag_gun_mode_name())



func toggle_ab() -> void:
	_run_tuning_action("toggle")


func _run_tuning_action(action: String) -> void:
	if _player == null:
		return
	var result := TuningPresets.run_preset_action(_player.movement_config, action, _tuning_slot)
	_tuning_slot = result.slot
	if result.ok:
		_sync_parameters()
	_show_feedback(result.message)


func _show_feedback(message: String) -> void:
	_feedback.text = message
	_feedback_remaining = 1.8
	_feedback.show()


func is_drawer_open() -> bool:
	return _drawer.visible


func set_drawer_open(open: bool) -> void:
	_drawer.visible = open


func _build_telemetry() -> void:
	var panel: PanelContainer = _panel()
	panel.position = Vector2(18, 18)
	panel.custom_minimum_size.x = 270
	var content: VBoxContainer = VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 7)
	panel.add_child(content)

	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(row)
	_speed = _label(row, "0.0 m/s", 32, ACCENT)
	_speed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_state = _label(row, "AIR", 16, MUTED)
	_state.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	_speed_bar = ProgressBar.new()
	_speed_bar.show_percentage = false
	_speed_bar.custom_minimum_size.y = 6
	_speed_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_bar.add_theme_stylebox_override("background", _style(Color(0.17, 0.25, 0.29), 0, 3))
	_speed_bar.add_theme_stylebox_override("fill", _style(ACCENT, 0, 3))
	content.add_child(_speed_bar)

	_readout = _label(content, "", 16)
	_readout.add_theme_constant_override("line_spacing", 5)
	_label(content, "F1–F4 传区  ·  Backspace 清峰值", 13, MUTED)
	_force_strip = VBoxContainer.new()
	_force_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(_force_strip)
	_tier = _label(_force_strip, "T1 基础", 18, TEXT)
	_forces = _label(_force_strip, "", 14)
	_bounce = _label(_force_strip, "", 14, MUTED)
	_equipment_status = _label(_force_strip, "", 14, MUTED)
	_feedback = _label(content, "", 16, ACCENT)
	_feedback.hide()


func _build_crosshair() -> void:
	_crosshair = _label(_root, "+", 20, Color(0.87, 0.97, 1.0, 0.85))
	_crosshair.add_theme_color_override("font_outline_color", Color(0.03, 0.06, 0.08, 0.8))
	_crosshair.add_theme_constant_override("outline_size", 3)
	_crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crosshair.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_crosshair.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_crosshair.grow_vertical = Control.GROW_DIRECTION_BOTH


func _build_sculpt_bar() -> void:
	var panel: PanelContainer = _panel()
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_left = 18.0
	panel.offset_right = -18.0
	panel.offset_bottom = -18.0
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN

	var content: VBoxContainer = VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 6)
	panel.add_child(content)
	var tools: HBoxContainer = HBoxContainer.new()
	tools.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tools.alignment = BoxContainer.ALIGNMENT_CENTER
	tools.add_theme_constant_override("separation", 8)
	content.add_child(tools)
	for tool: String in SCULPT_LABELS:
		var tile: PanelContainer = PanelContainer.new()
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tools.add_child(tile)
		_tools.append(_label(tile, tool, 17))

	var controls: Label = _label(content, "左键武器 · 右键智能笔刷 · Q 钢化 · 点按E磁力球 · 按住E钩爪 · B 装备 · Tab/F 调参 · F7 切磁力模式 · F8 切A/B · F1–F4 传区 · R 重置", 14, MUTED)
	controls.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _build_drawer() -> void:
	_drawer = _panel()
	_drawer.mouse_filter = Control.MOUSE_FILTER_STOP
	_drawer.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	_drawer.offset_left = -393.0
	_drawer.offset_right = -18.0
	_drawer.offset_top = 18.0
	_drawer.offset_bottom = -124.0

	var layout: VBoxContainer = VBoxContainer.new()
	layout.add_theme_constant_override("separation", 8)
	_drawer.add_child(layout)
	_label(layout, "运动调参   Tab", 23, ACCENT)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(scroll)
	var content: VBoxContainer = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 8)
	scroll.add_child(content)

	_label(content, "预设与 A/B 对比", 16, ACCENT)
	TuningPresets.build_preset_buttons(content, _run_tuning_action)
	_label(content, "宏观手感旋钮（联动派生）", 16, ACCENT)
	for spec: Array in TuningPresets.MACRO_CONTROLS:
		_add_parameter_slider(content, spec)
	_label(content, "磁力枪模式", 16, ACCENT)
	_mag_mode_button = Button.new()
	_mag_mode_button.pressed.connect(cycle_mag_gun_mode)
	content.add_child(_mag_mode_button)
	for spec: Array in MAG_GUN_PARAMETERS:
		_add_parameter_slider(content, spec)
	var diagnostics := CheckBox.new()
	diagnostics.text = "实时受力诊断条"
	diagnostics.button_pressed = true
	diagnostics.toggled.connect(_force_strip.set_visible)
	content.add_child(diagnostics)
	content.add_child(HSeparator.new())

	_slide_toggle = CheckBox.new()
	_slide_toggle.text = "Layer 1 · 重力滑行 Gravity Slide"
	_slide_toggle.toggled.connect(_set_gravity_slide)
	content.add_child(_slide_toggle)
	_launch_toggle = CheckBox.new()
	_launch_toggle.text = "Layer 2 · 坡面自然弹射 Natural Launch"
	_launch_toggle.toggled.connect(_set_natural_launch)
	content.add_child(_launch_toggle)
	_landing_toggle = CheckBox.new()
	_landing_toggle.text = "Layer 3 · 落地动量转换 Landing Conversion"
	_landing_toggle.toggled.connect(_set_landing_conversion)
	content.add_child(_landing_toggle)
	_mag_curve_toggle = CheckBox.new()
	_mag_curve_toggle.text = "Layer 4 · 磁力曲面滑行 Magnetic Curve"
	_mag_curve_toggle.toggled.connect(_set_magnetic_curve)
	content.add_child(_mag_curve_toggle)
	_label(content, "Layer 5 · 墙面跑酷（计划）\nLayer 6 · 倾斜转弯（计划）", 13, MUTED)

	content.add_child(HSeparator.new())
	for parameter: Array in PARAMETERS:
		_add_parameter_slider(content, parameter)

	layout.add_child(HSeparator.new())
	var buttons: GridContainer = GridContainer.new()
	buttons.columns = 2
	layout.add_child(buttons)
	_button(buttons, "恢复默认", _reset_defaults)
	_button(buttons, "R 重置地形", func() -> void: terrain_reset_requested.emit())
	for zone: int in range(ZONES.size()):
		_button(buttons, "F%d %s" % [zone + 1, ZONES[zone]], zone_requested.emit.bind(zone))


func _add_parameter_slider(parent: VBoxContainer, parameter: Array) -> void:
	var key: StringName = parameter[0]
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var caption: Label = _label(row, parameter[1], 14)
	caption.custom_minimum_size.x = 120

	var slider: HSlider = HSlider.new()
	slider.min_value = parameter[2]
	slider.max_value = parameter[3]
	slider.step = parameter[4]
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(_set_parameter.bind(key, int(parameter[5])))
	row.add_child(slider)
	_sliders[key] = slider
	var value: Label = _label(row, "", 14, ACCENT)
	value.custom_minimum_size.x = 54
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_values[key] = value


func _set_parameter(value: float, key: StringName, decimals: int) -> void:
	if key == &"mag_gun_capped_speed":
		ArenaPhysicsConfig.mag_gun_capped_speed = value
	elif key == &"mag_grapple_slingshot_accel":
		ArenaPhysicsConfig.mag_grapple_slingshot_accel = value
	elif _player != null:
		_player.movement_config.set(key, value)
		if String(key).begins_with("macro_"):
			_player.movement_config.apply_macro_tuning(true)
			_sync_parameters()
			return
	var label: Label = _values[key]
	label.text = String.num(value, decimals).pad_decimals(decimals)


func _set_gravity_slide(enabled: bool) -> void:
	if _player != null:
		_player.movement_config.enable_gravity_slide = enabled


func _set_natural_launch(enabled: bool) -> void:
	if _player != null:
		_player.movement_config.enable_natural_launch = enabled


func _set_landing_conversion(enabled: bool) -> void:
	if _player != null:
		_player.movement_config.enable_landing_conversion = enabled


func _set_magnetic_curve(enabled: bool) -> void:
	if _player != null:
		_player.movement_config.enable_magnetic_curve = enabled


func _sync_parameters() -> void:
	_sync_mag_gun_controls()
	_mag_curve_toggle.set_pressed_no_signal(_player.movement_config.enable_magnetic_curve)
	_landing_toggle.set_pressed_no_signal(_player.movement_config.enable_landing_conversion)
	_launch_toggle.set_pressed_no_signal(_player.movement_config.enable_natural_launch)
	_slide_toggle.set_pressed_no_signal(_player.movement_config.enable_gravity_slide)
	for parameter: Array in ALL_PARAMETERS:
		var key: StringName = parameter[0]
		var value: float = _player.movement_config.get(key)
		var slider: HSlider = _sliders[key]
		var label: Label = _values[key]
		slider.set_value_no_signal(value)
		label.text = String.num(value, parameter[5]).pad_decimals(parameter[5])


func _sync_mag_gun_controls() -> void:
	_mag_mode_button.text = ArenaPhysicsConfig.get_mag_gun_mode_name()
	var values := {
		&"mag_gun_capped_speed": ArenaPhysicsConfig.mag_gun_capped_speed,
		&"mag_grapple_slingshot_accel": ArenaPhysicsConfig.mag_grapple_slingshot_accel,
	}
	for spec: Array in MAG_GUN_PARAMETERS:
		var key: StringName = spec[0]
		_sliders[key].set_value_no_signal(values[key])
		_values[key].text = String.num(values[key], spec[5]).pad_decimals(spec[5])



func _reset_defaults() -> void:
	_run_tuning_action("default")


func _set_active_tool(shape: int) -> void:
	for i: int in range(_tools.size()):
		var active: bool = i == shape
		var tool: Label = _tools[i]
		tool.add_theme_color_override("font_color", Color(0.05, 0.17, 0.21) if active else TEXT)
		tool.get_parent().add_theme_stylebox_override("panel", _style(ACCENT if active else Color(0.14, 0.23, 0.28), 7, 4))


func _on_mouse_capture_changed(captured: bool) -> void:
	_crosshair.visible = captured and not is_drawer_open() and not is_equipment_open()


func _panel() -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _style(Color(0.042, 0.077, 0.106, 0.94), 13, 8))
	_root.add_child(panel)
	return panel


func _label(parent: Control, value: String, font_size: int, color: Color = TEXT) -> Label:
	var label: Label = Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _button(parent: Control, caption: String, action: Callable) -> void:
	var button: Button = Button.new()
	button.text = caption
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	parent.add_child(button)


func _style(background: Color, padding: int, radius: int) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = background
	box.set_corner_radius_all(radius)
	box.content_margin_left = padding
	box.content_margin_right = padding
	box.content_margin_top = padding
	box.content_margin_bottom = padding
	return box
