class_name DemoHUD
extends CanvasLayer

var _info_label: Label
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


func show_banner(text: String, color: Color, duration: float = 3.0) -> void:
	if _banner_label == null:
		return
	_banner_label.text = text
	_banner_label.add_theme_color_override("font_color", color)
	_banner_label.visible = true
	_banner_timer = duration


func _refresh_info_text() -> void:
	if _info_label == null:
		return
	var mouse_state: String = "视角锁定 (ESC释放)" if _mouse_captured else "鼠标已释放 (ESC/左键恢复)"
	var circuit_state: String = "已通电 — 闸门开启!" if _is_powered else "未通电 (需用磁化铁砂连通电塔与闸门)"
	var slide_tag: String = " [滑沙冲刺加速中!]" if _is_sliding else ""
	_info_label.text = (
		"《星骸与光》铁砂导电 & 物理动量原型\n"
		+ "WASD 移动 | Shift 加速 | 空格 跳跃 | C / Ctrl 滑沙俯冲\n"
		+ "左键 磁化拉升(可顶飞) | 右键 消磁崩塌(可见滑坡浪) | 滚轮 调半径\n"
		+ "按住 E 上下拖 磁力收束拔高/放松(质量守恒) | 对准铁箱按 E 粉化 | R 重置\n"
		+ "速度: %.1f m/s%s | 笔刷: %.2f m | %s\n"
		+ "电路状态: %s\n"
		+ "磁感豺: %s"
	) % [_speed, slide_tag, _brush_radius, mouse_state, circuit_state, _jackal_status]


func _build_ui() -> void:
	var root: Control = Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Top-left controls & telemetry panel
	var panel: PanelContainer = PanelContainer.new()
	panel.position = Vector2(16.0, 16.0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.08, 0.11, 0.75)
	style.border_color = Color(0.22, 0.75, 0.92, 0.55)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	panel.add_theme_stylebox_override("panel", style)
	root.add_child(panel)

	_info_label = Label.new()
	_info_label.add_theme_font_size_override("font_size", 14)
	_info_label.add_theme_color_override("font_color", Color(0.92, 0.95, 0.98))
	panel.add_child(_info_label)

	# Screen-center crosshair
	var crosshair_holder: Control = Control.new()
	crosshair_holder.set_anchors_preset(Control.PRESET_CENTER)
	crosshair_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crosshair_holder)

	var h_bar: ColorRect = ColorRect.new()
	h_bar.color = Color(0.95, 0.98, 1.0, 0.88)
	h_bar.position = Vector2(-8.0, -1.0)
	h_bar.size = Vector2(16.0, 2.0)
	h_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crosshair_holder.add_child(h_bar)

	var v_bar: ColorRect = ColorRect.new()
	v_bar.color = Color(0.95, 0.98, 1.0, 0.88)
	v_bar.position = Vector2(-1.0, -8.0)
	v_bar.size = Vector2(2.0, 16.0)
	v_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crosshair_holder.add_child(v_bar)

	# Top-center event banner
	_banner_label = Label.new()
	_banner_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner_label.offset_left = -300.0
	_banner_label.offset_right = 300.0
	_banner_label.offset_top = 24.0
	_banner_label.offset_bottom = 64.0
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_size_override("font_size", 22)
	_banner_label.visible = false
	root.add_child(_banner_label)

	# Bottom-center interaction prompt
	_prompt_label = Label.new()
	_prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_label.offset_left = -220.0
	_prompt_label.offset_right = 220.0
	_prompt_label.offset_top = -90.0
	_prompt_label.offset_bottom = -56.0
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 18)
	_prompt_label.add_theme_color_override("font_color", Color(0.35, 0.92, 1.0))
	_prompt_label.visible = false
	root.add_child(_prompt_label)
