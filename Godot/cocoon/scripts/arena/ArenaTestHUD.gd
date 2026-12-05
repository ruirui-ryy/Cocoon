class_name ArenaTestHUD
extends CanvasLayer

signal full_reset_requested
signal respawn_enemies_requested
signal reset_terrain_requested
signal preset_ramps_requested
signal god_mode_toggled(enabled: bool)
signal auto_respawn_toggled(enabled: bool)
signal magnet_hazard_toggled(enabled: bool)
signal tuning_changed
signal return_title_requested
signal open_formal_arena_requested
signal panel_visibility_changed(is_open: bool)

const ArenaHitmarkerScript = preload("res://scripts/arena/ArenaHitmarker.gd")
const UI = preload("res://scripts/CocoonUI.gd")
const GROUPS = {
	"推吸原语": {
		"blast_cooldown": [0.25, 1.50, 0.05], "push_blast_impulse": [300, 1400, 20],
		"pull_blast_impulse": [300, 1400, 20], "blast_range": [8.0, 26.0, 0.5],
		"blast_cone_angle_deg": [12.0, 48.0, 1.0], "wall_launch_speed": [14.0, 40.0, 1.0]},
	"动能炮与霰弹": {
		"cannon_cooldown": [0.25, 1.50, 0.05], "charge_time_max": [0.30, 1.50, 0.05],
		"charge_time_min": [0.05, 0.60, 0.05], "shrapnel_speed": [18.0, 60.0, 1.0],
		"shrapnel_spread_deg": [4.0, 24.0, 0.5], "shrapnel_pellet_damage": [4.0, 35.0, 1.0],
		"shrapnel_muzzle_ignore_dist": [0.0, 3.0, 0.1], "shrapnel_homing_cone_deg": [5.0, 35.0, 1.0],
		"shrapnel_homing_turn_deg_per_sec": [30.0, 260.0, 5.0], "shrapnel_homing_max_angle_deg": [5.0, 45.0, 1.0],
		"shrapnel_trail_fade_time": [0.05, 0.60, 0.02], "shrapnel_trail_max_length": [2.0, 16.0, 0.5]},
	"动能沙浪": {
		"sand_wave_speed": [8.0, 28.0, 0.5], "sand_wave_distance": [6.0, 24.0, 0.5],
		"sand_wave_half_width": [1.5, 6.0, 0.25], "sand_wave_height": [0.5, 2.5, 0.05],
		"sand_wave_damage": [10.0, 100.0, 2.0]},
	"统一碰撞": {
		"damage_k": [0.004, 0.040, 0.001], "armor_break_energy": [1500, 10000, 250],
		"min_impact_speed": [2, 10, 0.5], "restitution": [0.05, 0.85, 0.05]},
	"单位质量": {
		"fodder_mass": [15, 80, 5], "jackal_mass": [30, 150, 5],
		"roller_mass": [60, 260, 10], "drone_mass": [20, 100, 5]},
	"松砂流平": {
		"leveling_flow_speed": [0.04, 1.50, 0.02], "leveling_slope_threshold_deg": [0.0, 10.0, 0.1]}
}

var _hitmarker: Control
var _time := UI.label("")
var _roster := UI.label("")
var _collision := UI.label("", 14)
var _sand := UI.label("", 14)
var _health := UI.label("")
var _meter := UI.shield_meter()
var _movement := UI.label("", 14)
var _prompt := UI.label("")
var _banner := UI.label("")
var _banner_time := 0.0
var _gauge: KineticGauge
var _tuning_dim := ColorRect.new()
var _leveling: CheckBox
var _vfx_homing: CheckBox
var _vfx_persistent: CheckBox
var _vfx_dark_smoke: CheckBox
var _vfx_detonation_beam: CheckBox
var _hazard: CheckBox
var _config_script: Script = ArenaPhysicsConfig
var _sliders := {}
var _values := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := UI.root(self)
	UI.reticle(root)
	_hitmarker = ArenaHitmarkerScript.new()
	root.add_child(_hitmarker)
	var info := _card(root, 0, 0, Vector4(16, 16, 480, 16))
	info.add_child(UI.label("高密度物理测试场 (36m × 36m)", 18, UI.TEAL))
	for line in [_time, _roster, _collision, _sand]:
		info.add_child(line)
	var status := _card(root, 0, 1, Vector4(16, -172, 266, -66))
	for control in [_health, _meter, _movement]:
		status.add_child(control)
	_gauge = KineticGauge.new()
	root.add_child(_gauge)
	_gauge.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_gauge.offset_left = -300.0
	_gauge.offset_right = 300.0
	_gauge.offset_top = -82.0
	_gauge.offset_bottom = -12.0
	_card(root, 0.5, 0.5, Vector4(-170, 35, 170, 35)).add_child(_prompt)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	set_target_prompt("")
	_card(root, 0.5, 0, Vector4(-110, 18, 110, 18)).add_child(_banner)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.get_parent().get_parent().hide()
	_build_tuning(root)


func _card(root: Control, x: float, y: float, margins: Vector4) -> VBoxContainer:
	var panel := UI.panel(UI.EDGE, 10)
	root.add_child(panel)
	UI.anchor(panel, x, y, x, y, margins)
	var box := VBoxContainer.new()
	panel.add_child(box)
	return box


func _build_tuning(root: Control) -> void:
	root.add_child(_tuning_dim)
	_tuning_dim.color = UI.SCRIM
	_tuning_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := UI.panel(UI.TEAL)
	_tuning_dim.add_child(panel)
	UI.anchor(panel, 0.10, 0.07, 0.90, 0.93, Vector4.ZERO)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	box.add_child(UI.label("物理参数调试", 22, UI.TEAL))
	var actions := HFlowContainer.new()
	box.add_child(actions)
	_button(actions, "重置全部 (R)", full_reset_requested.emit)
	_button(actions, "刷新敌群 (F2 保留地形)", respawn_enemies_requested.emit)
	_button(actions, "重置地形 (F3)", reset_terrain_requested.emit)
	_button(actions, "生成双磁坡预设", preset_ramps_requested.emit)
	_button(actions, "恢复默认参数", _defaults)
	var modes := HFlowContainer.new()
	box.add_child(modes)
	_check(modes, "无敌模式 (5分钟耐久测试)", god_mode_toggled.emit)
	_check(modes, "自动补怪 (持续保持高密度)", auto_respawn_toggled.emit)
	_leveling = _check(modes, "启用松砂重力流平", _toggle_leveling)
	_hazard = _check(modes, "磁体危险规则 (撞击红热 · E 拉回)", magnet_hazard_toggled.emit)
	_hazard.set_pressed_no_signal(true)
	box.add_child(UI.label("霰弹视觉与索敌开关 (A/B 调试)", 17, UI.AMBER))
	var vfx_row := HFlowContainer.new()
	box.add_child(vfx_row)
	_vfx_persistent = _check(vfx_row, "1. 滞留弹道拖尾 (Ribbon)", func(enabled: bool):
		ArenaPhysicsConfig.shrapnel_persistent_trails = enabled
		tuning_changed.emit()
	)
	_vfx_dark_smoke = _check(vfx_row, "2. 双层黑烟外廓 + 柔和火星", func(enabled: bool):
		ArenaPhysicsConfig.shrapnel_dark_smoke_layer = enabled
		tuning_changed.emit()
	)
	_vfx_detonation_beam = _check(vfx_row, "3. 左肩炮动能引爆束", func(enabled: bool):
		ArenaPhysicsConfig.shrapnel_detonation_beam = enabled
		tuning_changed.emit()
	)
	_vfx_homing = _check(vfx_row, "4. 轻度电磁微弯索敌", func(enabled: bool):
		ArenaPhysicsConfig.shrapnel_homing_enabled = enabled
		tuning_changed.emit()
	)
	for group: String in GROUPS:
		box.add_child(UI.label(group, 17, UI.AMBER))
		for key: String in GROUPS[group]:
			_add_slider(box, key, GROUPS[group][key])
	var footer := HFlowContainer.new()
	box.add_child(footer)
	_button(footer, "关闭面板 (Tab/F1)", panel_visibility_changed.emit.bind(false))
	_button(footer, "进入正式竞技场", open_formal_arena_requested.emit)
	_button(footer, "返回标题", return_title_requested.emit)
	refresh_tuning_controls()
	_tuning_dim.hide()


func _button(row: Container, caption: String, action: Callable) -> void:
	var button := UI.button(caption)
	row.add_child(button)
	button.pressed.connect(action)


func _check(row: Container, caption: String, action: Callable) -> CheckBox:
	var check := CheckBox.new()
	check.text = caption
	row.add_child(check)
	check.toggled.connect(action)
	return check


func _add_slider(box: Container, key: String, limits: Array) -> void:
	var row := HBoxContainer.new()
	box.add_child(row)
	var name_label := UI.label(key, 15)
	name_label.custom_minimum_size.x = 235
	row.add_child(name_label)
	var slider := HSlider.new()
	slider.min_value = limits[0]
	slider.max_value = limits[1]
	slider.step = limits[2]
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var value := UI.label("", 15, UI.TEAL)
	value.custom_minimum_size.x = 56
	row.add_child(value)
	_sliders[key] = slider
	_values[key] = value
	slider.value_changed.connect(func(number: float):
		_config_script.set(key, number)
		value.text = String.num(number, 3)
		tuning_changed.emit()
	)


func refresh_tuning_controls() -> void:
	for key: String in _sliders:
		var actual: float = _config_script.get(key)
		_sliders[key].set_value_no_signal(actual)
		_values[key].text = String.num(actual, 3)
	_vfx_homing.set_pressed_no_signal(ArenaPhysicsConfig.shrapnel_homing_enabled)
	_vfx_persistent.set_pressed_no_signal(ArenaPhysicsConfig.shrapnel_persistent_trails)
	_vfx_dark_smoke.set_pressed_no_signal(ArenaPhysicsConfig.shrapnel_dark_smoke_layer)
	_vfx_detonation_beam.set_pressed_no_signal(ArenaPhysicsConfig.shrapnel_detonation_beam)
	_leveling.set_pressed_no_signal(ArenaPhysicsConfig.leveling_enabled)


func _defaults() -> void:
	ArenaPhysicsConfig.reset_defaults()
	refresh_tuning_controls()
	tuning_changed.emit()


func _toggle_leveling(enabled: bool) -> void:
	ArenaPhysicsConfig.leveling_enabled = enabled
	tuning_changed.emit()


func set_tuning_visible(visible_flag: bool) -> void:
	if visible_flag:
		refresh_tuning_controls()
	_tuning_dim.visible = visible_flag


func is_tuning_visible() -> bool:
	return _tuning_dim.visible


func _input(event: InputEvent) -> void:
	if is_tuning_visible() and event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_TAB, KEY_F1: panel_visibility_changed.emit(false)
			KEY_F2: respawn_enemies_requested.emit()
			KEY_F3: reset_terrain_requested.emit()
			KEY_R: full_reset_requested.emit()
			_: return
		get_viewport().set_input_as_handled()


func update_telemetry(elapsed: float, kills: int, counts: Dictionary, report: Dictionary, stats: Dictionary, baseline: float) -> void:
	_time.text = "%02d:%02d · 击杀 %d" % [floori(elapsed / 60), int(elapsed) % 60, kills]
	_roster.text = "噬铁虫 %d · 磁豺 %d · 重球 %d · 无人机 %d" % [
		counts.get(ArenaFodder, 0), counts.get(ArenaJackal, 0), counts.get(ArenaRoller, 0), counts.get(ArenaDrone, 0)]
	_collision.text = "最近碰撞: —"
	if not report.is_empty():
		_collision.text = "最近碰撞: %s -> %s | vn=%.1f μ=%.0f E=%.0f D=%.1f%s" % [
			report.a_name, report.b_name, report.vn, report.mu, report.energy,
			report.damage_a + report.damage_b, " [破甲]" if report.armor_broken else ""]
	_sand.text = "砂体: ΔV=%.2f m³ · 起伏RMS=%.3f m · 均坡=%.1f°" % [
		stats.total_volume - baseline, stats.rms_height, stats.rms_slope_deg]


func set_hp(value: float, maximum: float, god_mode: bool) -> void:
	UI.set_shield_meter(_meter, value, maximum)
	_health.text = "护盾 %.0f / %.0f%s" % [value, maximum, " [无敌]" if god_mode else ""]


func set_readout(speed: float, sliding: bool, brush_radius: float) -> void:
	var tool := str(GameState.get_sculpt_shape_info().name) if GameState.sculpt_mode == 0 else "笔刷 %.2f m" % brush_radius
	_movement.text = "%.1f m/s%s · %s" % [speed, " · 滑铲" if sliding else "", tool]


func set_target_prompt(prompt: String) -> void:
	_prompt.text = UI.controls_for_input(prompt, GameState.using_controller)
	_prompt.get_parent().get_parent().visible = not prompt.is_empty()


func set_kinetic_state(kinetic_ratio: float, charge_ratio: float, is_charging: bool, wave_ready: bool, cooldown_ratio: float, charge_time: float) -> void:
	if _gauge == null:
		return
	_gauge.kinetic = clampf(kinetic_ratio, 0.0, 1.0)
	_gauge.charge = clampf(charge_ratio, 0.0, 1.0)
	_gauge.charging = is_charging
	_gauge.wave_ready = wave_ready
	_gauge.cooldown = clampf(cooldown_ratio, 0.0, 1.0)
	_gauge.charge_time = charge_time
	_gauge.queue_redraw()


func show_banner(text: String, color: Color, duration: float) -> void:
	_banner.text = text
	_banner.modulate = color
	_banner_time = duration
	_banner.get_parent().get_parent().visible = duration > 0.0


func _process(delta: float) -> void:
	if _banner_time > 0.0:
		_banner_time -= delta
		if _banner_time <= 0.0:
			_banner.get_parent().get_parent().hide()


func trigger_hitmarker(strength: float = 1.0, armored: bool = false, killed: bool = false) -> void:
	if _hitmarker != null:
		_hitmarker.trigger(strength, armored, killed)
