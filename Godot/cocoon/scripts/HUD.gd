class_name DemoHUD
extends CanvasLayer

var _lesson_label: Label
var _keys_label: Label
var _readout_label: Label
var _status_label: Label
var _prompt_label: Label
var _banner_label: Label

var _brush_radius: float = 3.0
var _mouse_captured: bool = true
var _is_powered: bool = false
var _jackal_status: String = "低功耗巡逻"
var _speed: float = 0.0
var _is_sliding: bool = false
var _banner_timer: float = 0.0


func _ready() -> void:
	_build_ui()
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.sculpt_shape_changed.connect(_on_sculpt_changed)
		gs.sculpt_mode_changed.connect(_on_sculpt_changed)
	_refresh_info_text()


func _process(delta: float) -> void:
	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0 and _banner_label != null:
			_banner_label.visible = false


func set_brush_radius(radius: float) -> void:
	_brush_radius = radius
	_refresh_info_text()


func set_mouse_captured(captured: bool) -> void:
	_mouse_captured = captured
	_refresh_info_text()


func set_power_status(powered: bool) -> void:
	_is_powered = powered
	_refresh_info_text()


func set_jackal_status(status_text: String) -> void:
	_jackal_status = status_text
	_refresh_info_text()


func set_speed(speed: float, is_sliding: bool) -> void:
	if absf(speed - _speed) < 0.08 and is_sliding == _is_sliding:
		return
	_speed = speed
	_is_sliding = is_sliding
	_refresh_info_text()


func set_target_prompt(prompt_text: String) -> void:
	if _prompt_label == null:
		return
	_prompt_label.text = prompt_text
	_prompt_label.visible = not prompt_text.is_empty()


func show_banner(text: String, color: Color, duration: float = 2.4) -> void:
	if _banner_label == null:
		return
	_banner_label.text = text
	_banner_label.add_theme_color_override("font_color", color)
	_banner_label.visible = true
	_banner_timer = duration


func _on_sculpt_changed(_v: int) -> void:
	_refresh_info_text()


func _refresh_info_text() -> void:
	if _readout_label != null:
		var slide_status: String = "  ·  滑铲" if _is_sliding else ""
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and int(gs.get("sculpt_mode")) == 0:
			_readout_label.text = "%.1f m/s%s\n形态  【%s】" % [_speed, slide_status, str(gs.call("get_sculpt_shape_info").get("name", "磁墙"))]
		else:
			_readout_label.text = "%.1f m/s%s\n笔刷半径  %.2f m" % [_speed, slide_status, _brush_radius]
	if _status_label != null:
		var circuit_tag: String = "已通电" if _is_powered else "未通电"
		_status_label.text = "电路: %s   ·   磁豺: %s" % [circuit_tag, _jackal_status]


func _build_ui() -> void:
	var root: Control = Control.new()
	root.name = "Interface"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Top-left title matching TutorialHUD
	_lesson_label = Label.new()
	_lesson_label.position = Vector2(24.0, 18.0)
	_lesson_label.text = "实战   ·   磁豺电路"
	_lesson_label.add_theme_color_override("font_color", Color(0.76, 0.97, 1.0))
	_lesson_label.add_theme_color_override("font_outline_color", Color(0.03, 0.06, 0.08))
	_lesson_label.add_theme_constant_override("outline_size", 7)
	_lesson_label.add_theme_font_size_override("font_size", 26)
	root.add_child(_lesson_label)

	# Top-left compact controls panel
	var panel: PanelContainer = PanelContainer.new()
	panel.position = Vector2(24.0, 62.0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.026, 0.047, 0.06, 0.9)
	style.border_width_top = 2
	style.border_color = Color(0.33, 0.74, 0.78, 0.9)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	panel.add_theme_stylebox_override("panel", style)
	root.add_child(panel)

	_keys_label = Label.new()
	_keys_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_keys_label.add_theme_font_size_override("font_size", 15)
	_keys_label.add_theme_color_override("font_color", Color(0.89, 0.95, 0.97))
	_keys_label.text = (
		"WASD  移动   ·   空格  跳跃   ·   Shift / C / Ctrl  滑铲\n"
		+ "滚轮  切换 磁墙/磁坡/细笔刷\n"
		+ "左键  磁化抬砂   ·   右键  消磁\n"
		+ "E  拔高/压扁铁砂 或 粉化铁箱"
	)
	panel.add_child(_keys_label)

	# Top-right readout + compact circuit/jackal status
	_readout_label = Label.new()
	_readout_label.set_anchor_and_offset(SIDE_LEFT, 1.0, -260.0)
	_readout_label.set_anchor_and_offset(SIDE_RIGHT, 1.0, -24.0)
	_readout_label.set_anchor_and_offset(SIDE_TOP, 0.0, 23.0)
	_readout_label.set_anchor_and_offset(SIDE_BOTTOM, 0.0, 80.0)
	_readout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_readout_label.add_theme_color_override("font_outline_color", Color(0.03, 0.06, 0.08))
	_readout_label.add_theme_constant_override("outline_size", 6)
	_readout_label.add_theme_font_size_override("font_size", 18)
	root.add_child(_readout_label)

	_status_label = Label.new()
	_status_label.set_anchor_and_offset(SIDE_LEFT, 1.0, -380.0)
	_status_label.set_anchor_and_offset(SIDE_RIGHT, 1.0, -24.0)
	_status_label.set_anchor_and_offset(SIDE_TOP, 0.0, 74.0)
	_status_label.set_anchor_and_offset(SIDE_BOTTOM, 0.0, 108.0)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_label.add_theme_color_override("font_color", Color(0.72, 0.92, 0.96))
	_status_label.add_theme_color_override("font_outline_color", Color(0.03, 0.06, 0.08))
	_status_label.add_theme_constant_override("outline_size", 5)
	_status_label.add_theme_font_size_override("font_size", 15)
	root.add_child(_status_label)

	# 5x5 Crosshair matching TutorialHUD
	var crosshair: ColorRect = ColorRect.new()
	crosshair.set_anchor_and_offset(SIDE_LEFT, 0.5, -2.5)
	crosshair.set_anchor_and_offset(SIDE_RIGHT, 0.5, 2.5)
	crosshair.set_anchor_and_offset(SIDE_TOP, 0.5, -2.5)
	crosshair.set_anchor_and_offset(SIDE_BOTTOM, 0.5, 2.5)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crosshair.color = Color(0.84, 0.99, 1.0, 0.9)
	root.add_child(crosshair)

	# Top-center transient event banner
	_banner_label = Label.new()
	_banner_label.set_anchor_and_offset(SIDE_LEFT, 0.5, -280.0)
	_banner_label.set_anchor_and_offset(SIDE_RIGHT, 0.5, 280.0)
	_banner_label.set_anchor_and_offset(SIDE_TOP, 0.0, 22.0)
	_banner_label.set_anchor_and_offset(SIDE_BOTTOM, 0.0, 62.0)
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_label.add_theme_color_override("font_outline_color", Color(0.03, 0.06, 0.08))
	_banner_label.add_theme_constant_override("outline_size", 6)
	_banner_label.add_theme_font_size_override("font_size", 20)
	_banner_label.visible = false
	root.add_child(_banner_label)

	# Bottom-center interaction prompt
	_prompt_label = Label.new()
	_prompt_label.set_anchor_and_offset(SIDE_LEFT, 0.5, -260.0)
	_prompt_label.set_anchor_and_offset(SIDE_RIGHT, 0.5, 260.0)
	_prompt_label.set_anchor_and_offset(SIDE_TOP, 1.0, -82.0)
	_prompt_label.set_anchor_and_offset(SIDE_BOTTOM, 1.0, -48.0)
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_color_override("font_outline_color", Color(0.03, 0.06, 0.08))
	_prompt_label.add_theme_constant_override("outline_size", 5)
	_prompt_label.add_theme_font_size_override("font_size", 17)
	_prompt_label.add_theme_color_override("font_color", Color(0.76, 0.97, 1.0))
	_prompt_label.visible = false
	root.add_child(_prompt_label)

	# Bottom help bar matching TutorialHUD
	var help_label: Label = Label.new()
	help_label.set_anchor_and_offset(SIDE_LEFT, 0.0, 0.0)
	help_label.set_anchor_and_offset(SIDE_RIGHT, 1.0, 0.0)
	help_label.set_anchor_and_offset(SIDE_TOP, 1.0, -35.0)
	help_label.set_anchor_and_offset(SIDE_BOTTOM, 1.0, -10.0)
	help_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help_label.add_theme_color_override("font_color", Color(0.82, 0.87, 0.89))
	help_label.add_theme_color_override("font_outline_color", Color(0.03, 0.06, 0.08))
	help_label.add_theme_constant_override("outline_size", 5)
	help_label.add_theme_font_size_override("font_size", 15)
	help_label.text = "R 重来     ·     Enter 自由探索     ·     Esc 暂停"
	root.add_child(help_label)
