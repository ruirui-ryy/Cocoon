class_name EndlessHUD
extends CanvasLayer

signal restart_requested

const SPEED_LINES_SHADER: Shader = preload("res://shaders/speed_lines.gdshader")
const BG_PANEL := Color(0.042, 0.077, 0.106, 0.94)
const ACCENT := Color(0.45, 0.93, 1.0)
const TEXT := Color(0.89, 0.95, 0.97)
const MUTED := Color(0.66, 0.77, 0.82)
const AMBER := Color(0.96, 0.68, 0.24)
const DANGER := Color(1.0, 0.28, 0.24)
const COMBO_COLOR := Color(1.0, 0.84, 0.36)
const SCULPT_LABELS := {
	Player.SculptShape.SMART: "[~] 智能",
	Player.SculptShape.WALL: "[1] 磁弧墙",
	Player.SculptShape.RAMP: "[2] 磁坡",
	Player.SculptShape.FINE_BRUSH: "[3] 细笔刷",
}
const CONTROLS_HINT := "LMB 航向塑形(左右调弧/上下调高) · P 慢放(默认开) · 1-3/滚轮 · RMB 吸砂 · Shift/Ctrl按住 或 C切换滑铲 · Space 跳 · R 重开 · ESC 菜单"
const SMART_CONTROLS_HINT := "LMB 智能塑形(点按放墙/拖拽调坡弯墙) · 1-3 手动 · ~ 智能 · RMB 取消/吸砂 · P 慢放 · Shift/Ctrl/C 滑铲 · Space 跳 · R 重开 · ESC 菜单"
const TRICK_DURATION := 1.6
const MAX_TRICKS := 3

var _player: Player
var _root: Control
var _crosshair: Label
var _crosshair_enabled: bool = true

# Top-left telemetry & score
var _speed_label: Label
var _speed_bar: ProgressBar
var _state_label: Label
var _distance_label: Label
var _score_label: Label
var _combo_label: Label
var _combo_bar: ProgressBar

# Top-center sandstorm warning & screen-edge flash
var _storm_label: Label
var _storm_bar: ProgressBar
var _storm_bar_fill: StyleBoxFlat
var _storm_dist: float = 100.0
var _edge_flash: Panel
var _edge_flash_style: StyleBoxFlat
var _speed_lines_mat: ShaderMaterial
var _pulse_time: float = 0.0

# Floating trick feed
var _trick_anchor: Control
var _active_tricks: Array[Dictionary] = []

# Bottom sculpt bar
var _tools: Dictionary = {}
var _controls_hint: Label

# Game Over overlay
var _game_over_backdrop: ColorRect
var _game_over_reason: Label
var _game_over_stats: Label


func _ready() -> void:
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	_build_edge_flash()
	_build_top_left_panel()
	_build_sandstorm_warning()
	_build_crosshair()
	_build_trick_feed()
	_build_sculpt_bar()
	_build_game_over_overlay()
	hide_game_over()


func bind_player(player: Player) -> void:
	_player = player
	if _player == null:
		return
	if not _player.sculpt_shape_changed.is_connected(_set_active_tool):
		_player.sculpt_shape_changed.connect(_set_active_tool)
	if not _player.mouse_capture_changed.is_connected(_on_mouse_capture_changed):
		_player.mouse_capture_changed.connect(_on_mouse_capture_changed)
	_tools[Player.SculptShape.SMART].get_parent().visible = _player.smart_brush_enabled
	_controls_hint.text = SMART_CONTROLS_HINT if _player.smart_brush_enabled else CONTROLS_HINT
	_set_active_tool(_player.sculpt_shape)
	_on_mouse_capture_changed(DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED)


func update_run_state(distance: float, score: int, combo: int, combo_ratio: float, storm_dist: float) -> void:
	_storm_dist = storm_dist
	if _distance_label != null:
		_distance_label.text = "%d m" % int(round(maxf(distance, 0.0)))
	if _score_label != null:
		_score_label.text = "%d" % score
	if _combo_label != null:
		_combo_label.text = "×%d" % maxi(combo, 1)
		_combo_label.add_theme_color_override("font_color", COMBO_COLOR if combo > 1 else MUTED)
	if _combo_bar != null:
		_combo_bar.value = clampf(combo_ratio, 0.0, 1.0) * 100.0
	if _storm_label != null and _storm_bar != null:
		var clamped_dist: float = maxf(storm_dist, 0.0)
		_storm_label.text = "沙暴距离: %d m" % int(round(clamped_dist))
		# Danger bar fills as sandstorm closes in (0..60m window).
		var danger_ratio: float = 1.0 - clampf(clamped_dist / 60.0, 0.0, 1.0)
		_storm_bar.value = danger_ratio * 100.0


func push_trick(text: String, accent: Color = ACCENT) -> void:
	if _trick_anchor == null:
		return
	while _active_tricks.size() >= MAX_TRICKS:
		var oldest: Dictionary = _active_tricks.pop_front()
		var old_lbl: Label = oldest["label"]
		if is_instance_valid(old_lbl):
			old_lbl.queue_free()

	# Bump existing popups upward slightly so new tricks stack cleanly.
	for item: Dictionary in _active_tricks:
		item["base_y"] = float(item["base_y"]) - 28.0

	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 20)
	lbl.add_theme_color_override("font_color", accent)
	lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.05, 0.07, 0.9))
	lbl.add_theme_constant_override("outline_size", 4)
	lbl.size = Vector2(360.0, 28.0)
	lbl.position = Vector2(-180.0, -48.0)
	_trick_anchor.add_child(lbl)

	_active_tricks.append({
		"label": lbl,
		"age": 0.0,
		"base_y": -48.0,
	})


func show_game_over(reason: String, stats: Dictionary) -> void:
	if _game_over_backdrop == null:
		return
	_game_over_reason.text = reason
	var distance_val: float = float(stats.get("distance", 0.0))
	var score_val: int = int(stats.get("score", 0))
	var peak_speed: float = float(stats.get("peak_speed", 0.0))
	var max_combo: int = int(stats.get("max_combo", 1))
	var best_score: int = int(stats.get("best_score", score_val))

	_game_over_stats.text = (
		"滑行距离    %d m\n"
		+ "本局得分    %d\n"
		+ "峰值速度    %.1f m/s\n"
		+ "最高连击    ×%d\n"
		+ "历史最高    %d"
	) % [int(round(distance_val)), score_val, peak_speed, max_combo, best_score]

	_game_over_backdrop.visible = true
	if _crosshair != null:
		_crosshair.visible = false


func hide_game_over() -> void:
	if _game_over_backdrop != null:
		_game_over_backdrop.visible = false
	if _crosshair != null:
		_crosshair.visible = _crosshair_enabled


func set_crosshair_visible(visible_flag: bool) -> void:
	_crosshair_enabled = visible_flag
	if _crosshair != null:
		var over_visible: bool = _game_over_backdrop != null and _game_over_backdrop.visible
		_crosshair.visible = _crosshair_enabled and not over_visible


func _process(delta: float) -> void:
	_pulse_time += delta
	_update_player_telemetry()
	_update_sandstorm_visuals()
	_update_trick_feed(delta)


func _update_player_telemetry() -> void:
	if _player == null:
		return
	var data: Dictionary = _player.get_movement_telemetry()
	var speed_3d: float = float(data.get("speed_3d", 0.0))
	_speed_label.text = "%.1f m/s" % speed_3d
	_speed_bar.max_value = _player.movement_config.slide_max_speed_safety
	_speed_bar.value = speed_3d

	var on_floor: bool = bool(data.get("on_floor", false))
	var is_sliding: bool = bool(data.get("is_sliding", false))
	var on_mag_curve: bool = bool(data.get("on_mag_curve", false))
	var air_origin: String = str(data.get("air_origin_kind", ""))

	var state_text: String = "SLIDE" if is_sliding else ("RUN" if on_floor else "AIR")
	var state_color: Color = ACCENT if is_sliding else MUTED
	if on_mag_curve:
		state_text = "MAG CURVE"
		state_color = COMBO_COLOR
	elif not on_floor and air_origin == "launch":
		state_text = "LAUNCH"
		state_color = ACCENT
	if _player.smart_brush_enabled and _player.sculpt_shape == Player.SculptShape.SMART:
		var smart := _player.get_smart_brush_hud_state()
		state_text = "智能笔刷 [%s]" % smart.label
		state_color = smart.color

	_state_label.text = state_text
	_state_label.add_theme_color_override("font_color", state_color)

	if _speed_lines_mat != null:
		var line_int: float = clampf((speed_3d - 18.0) / 18.0, 0.0, 1.0)
		if on_mag_curve:
			line_int = clampf(line_int + 0.22, 0.0, 1.0)
		_speed_lines_mat.set_shader_parameter("intensity", line_int)


func _update_sandstorm_visuals() -> void:
	if _storm_bar_fill == null or _storm_label == null:
		return
	if _storm_dist < 22.0:
		var pulse: float = 0.5 + 0.5 * sin(_pulse_time * 9.0)
		var danger_col := AMBER.lerp(DANGER, 0.55 + 0.45 * pulse)
		_storm_bar_fill.bg_color = danger_col
		_storm_label.add_theme_color_override("font_color", danger_col)
	else:
		_storm_bar_fill.bg_color = AMBER
		_storm_label.add_theme_color_override("font_color", TEXT)

	if _edge_flash != null and _edge_flash_style != null:
		if _storm_dist < 16.0:
			var intensity: float = clampf((16.0 - _storm_dist) / 16.0, 0.0, 1.0)
			var flash: float = 0.45 + 0.55 * (0.5 + 0.5 * sin(_pulse_time * 10.5))
			_edge_flash.visible = true
			_edge_flash_style.border_color = Color(1.0, 0.22, 0.18, intensity * flash * 0.55)
		else:
			_edge_flash.visible = false


func _update_trick_feed(delta: float) -> void:
	var i: int = _active_tricks.size() - 1
	while i >= 0:
		var item: Dictionary = _active_tricks[i]
		var lbl: Label = item["label"]
		var age: float = float(item["age"]) + delta
		item["age"] = age
		if not is_instance_valid(lbl) or age >= TRICK_DURATION:
			if is_instance_valid(lbl):
				lbl.queue_free()
			_active_tricks.remove_at(i)
		else:
			var t: float = age / TRICK_DURATION
			lbl.position.y = float(item["base_y"]) - t * 44.0
			var alpha: float = 1.0 if t < 0.55 else clampf(1.0 - (t - 0.55) / 0.45, 0.0, 1.0)
			lbl.modulate.a = alpha
		i -= 1


func _build_edge_flash() -> void:
	_edge_flash = Panel.new()
	_edge_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_edge_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_edge_flash_style = StyleBoxFlat.new()
	_edge_flash_style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	_edge_flash_style.set_border_width_all(18)
	_edge_flash_style.border_color = Color(1.0, 0.22, 0.18, 0.0)
	_edge_flash.add_theme_stylebox_override("panel", _edge_flash_style)
	_edge_flash.visible = false
	_root.add_child(_edge_flash)

	var speed_lines := ColorRect.new()
	speed_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	speed_lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_speed_lines_mat = ShaderMaterial.new()
	_speed_lines_mat.shader = SPEED_LINES_SHADER
	_speed_lines_mat.set_shader_parameter("intensity", 0.0)
	speed_lines.material = _speed_lines_mat
	_root.add_child(speed_lines)


func _build_top_left_panel() -> void:
	var panel := _panel()
	panel.position = Vector2(18.0, 18.0)
	panel.custom_minimum_size.x = 276.0

	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 7)
	panel.add_child(content)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(top_row)
	_speed_label = _label(top_row, "0.0 m/s", 30, ACCENT)
	_speed_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_state_label = _label(top_row, "RUN", 15, MUTED)
	_state_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	_speed_bar = ProgressBar.new()
	_speed_bar.show_percentage = false
	_speed_bar.custom_minimum_size.y = 6.0
	_speed_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_bar.add_theme_stylebox_override("background", _style(Color(0.17, 0.25, 0.29), 0, 3))
	_speed_bar.add_theme_stylebox_override("fill", _style(ACCENT, 0, 3))
	content.add_child(_speed_bar)

	var stats_row := HBoxContainer.new()
	stats_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_row.add_theme_constant_override("separation", 16)
	content.add_child(stats_row)

	var dist_box := VBoxContainer.new()
	dist_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dist_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_row.add_child(dist_box)
	_label(dist_box, "距离", 12, MUTED)
	_distance_label = _label(dist_box, "0 m", 20, TEXT)

	var score_box := VBoxContainer.new()
	score_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	score_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_row.add_child(score_box)
	_label(score_box, "得分", 12, MUTED)
	_score_label = _label(score_box, "0", 20, TEXT)

	var combo_box := VBoxContainer.new()
	combo_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	combo_box.custom_minimum_size.x = 64.0
	stats_row.add_child(combo_box)
	_label(combo_box, "连击", 12, MUTED)
	_combo_label = _label(combo_box, "×1", 20, MUTED)

	_combo_bar = ProgressBar.new()
	_combo_bar.show_percentage = false
	_combo_bar.max_value = 100.0
	_combo_bar.value = 0.0
	_combo_bar.custom_minimum_size.y = 4.0
	_combo_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combo_bar.add_theme_stylebox_override("background", _style(Color(0.17, 0.25, 0.29), 0, 2))
	_combo_bar.add_theme_stylebox_override("fill", _style(COMBO_COLOR, 0, 2))
	content.add_child(_combo_bar)


func _build_sandstorm_warning() -> void:
	var panel := _panel()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	panel.offset_left = -150.0
	panel.offset_right = 150.0
	panel.offset_top = 18.0
	panel.offset_bottom = 78.0

	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 6)
	panel.add_child(content)

	_storm_label = _label(content, "沙暴距离: 60 m", 16, TEXT)
	_storm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_storm_bar = ProgressBar.new()
	_storm_bar.show_percentage = false
	_storm_bar.max_value = 100.0
	_storm_bar.value = 0.0
	_storm_bar.custom_minimum_size.y = 8.0
	_storm_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_storm_bar.add_theme_stylebox_override("background", _style(Color(0.17, 0.22, 0.25), 0, 4))
	_storm_bar_fill = _style(AMBER, 0, 4)
	_storm_bar.add_theme_stylebox_override("fill", _storm_bar_fill)
	content.add_child(_storm_bar)


func _build_crosshair() -> void:
	_crosshair = _label(_root, "+", 20, Color(0.87, 0.97, 1.0, 0.85))
	_crosshair.add_theme_color_override("font_outline_color", Color(0.03, 0.06, 0.08, 0.8))
	_crosshair.add_theme_constant_override("outline_size", 3)
	_crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crosshair.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_crosshair.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_crosshair.grow_vertical = Control.GROW_DIRECTION_BOTH


func _build_trick_feed() -> void:
	_trick_anchor = Control.new()
	_trick_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_trick_anchor.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_root.add_child(_trick_anchor)


func _build_sculpt_bar() -> void:
	var panel := _panel()
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_left = 18.0
	panel.offset_right = -18.0
	panel.offset_bottom = -18.0
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN

	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 6)
	panel.add_child(content)

	var tools := HBoxContainer.new()
	tools.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tools.alignment = BoxContainer.ALIGNMENT_CENTER
	tools.add_theme_constant_override("separation", 8)
	content.add_child(tools)

	_tools.clear()
	for shape: int in SCULPT_LABELS:
		var tile := PanelContainer.new()
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tools.add_child(tile)
		_tools[shape] = _label(tile, SCULPT_LABELS[shape], 17)
		tile.visible = shape != Player.SculptShape.SMART

	_controls_hint = _label(content, CONTROLS_HINT, 14, MUTED)
	_controls_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_controls_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_set_active_tool(Player.SculptShape.WALL)


func _build_game_over_overlay() -> void:
	_game_over_backdrop = ColorRect.new()
	_game_over_backdrop.color = Color(0.02, 0.04, 0.06, 0.72)
	_game_over_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_game_over_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_game_over_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_game_over_backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(380.0, 0.0)
	var style := _style(BG_PANEL, 24, 10)
	style.border_color = Color(0.45, 0.93, 1.0, 0.35)
	style.set_border_width_all(1)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var header := _label(vbox, "滑行结束", 16, MUTED)
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_game_over_reason = _label(vbox, "被沙暴吞没", 28, DANGER)
	_game_over_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	vbox.add_child(HSeparator.new())

	_game_over_stats = _label(vbox, "", 17, TEXT)
	_game_over_stats.add_theme_constant_override("line_spacing", 6)

	vbox.add_child(HSeparator.new())

	var restart_btn := Button.new()
	restart_btn.text = "按 R 或 Space 立即重开"
	restart_btn.custom_minimum_size.y = 44.0
	restart_btn.add_theme_font_size_override("font_size", 17)
	restart_btn.add_theme_color_override("font_color", Color(0.05, 0.17, 0.21))
	restart_btn.add_theme_color_override("font_hover_color", Color(0.03, 0.12, 0.16))
	restart_btn.add_theme_stylebox_override("normal", _style(ACCENT, 10, 6))
	restart_btn.add_theme_stylebox_override("hover", _style(Color(0.62, 0.96, 1.0), 10, 6))
	restart_btn.add_theme_stylebox_override("pressed", _style(Color(0.32, 0.80, 0.88), 10, 6))
	restart_btn.pressed.connect(func() -> void: restart_requested.emit())
	vbox.add_child(restart_btn)


func _set_active_tool(shape: int) -> void:
	for tool_shape: int in _tools:
		var active: bool = tool_shape == shape
		var tool_lbl: Label = _tools[tool_shape]
		tool_lbl.add_theme_color_override("font_color", Color(0.05, 0.17, 0.21) if active else TEXT)
		var parent_panel: PanelContainer = tool_lbl.get_parent() as PanelContainer
		if parent_panel != null:
			parent_panel.add_theme_stylebox_override("panel", _style(ACCENT if active else Color(0.14, 0.23, 0.28), 7, 4))


func _on_mouse_capture_changed(captured: bool) -> void:
	set_crosshair_visible(captured)


func _panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _style(BG_PANEL, 13, 8))
	_root.add_child(panel)
	return panel


func _label(parent: Control, value: String, font_size: int, color: Color = TEXT) -> Label:
	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.text = value
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	parent.add_child(lbl)
	return lbl


func _style(background: Color, padding: int, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = background
	box.set_corner_radius_all(radius)
	box.content_margin_left = padding
	box.content_margin_right = padding
	box.content_margin_top = padding
	box.content_margin_bottom = padding
	return box
