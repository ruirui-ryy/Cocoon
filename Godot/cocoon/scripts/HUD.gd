class_name DemoHUD
extends CanvasLayer

const UI = preload("res://scripts/CocoonUI.gd")
const CONTROLS := "WASD 移动  ·  鼠标瞄准\n左键抬砂  ·  右键消磁  ·  滚轮切换笔刷\n按 E 抓举铁砂或粉化铁箱"
const FOOTER := "R 重来  ·  Enter 自由探索  ·  Esc 暂停"

var _keys_label: Label
var _readout_label: Label
var _status_label: Label
var _prompt_label: Label
var _banner_label: Label
var _banner_card: PanelContainer
var _prompt_card: PanelContainer
var _help: Label
var _prompt_text: String = ""

var _brush_radius: float = 3.0
var _mouse_captured: bool = true
var _is_powered: bool = false
var _jackal_status: String = "低功耗巡逻"
var _speed: float = 0.0
var _is_sliding: bool = false
var _banner_timer: float = 0.0


func _ready() -> void:
	_build_ui()
	GameState.input_method_changed.connect(_refresh_input_text)
	_refresh_input_text(GameState.using_controller)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.sculpt_shape_changed.connect(_on_sculpt_changed)
		gs.sculpt_mode_changed.connect(_on_sculpt_changed)
	_refresh_info_text()


func _process(delta: float) -> void:
	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0 and _banner_label != null:
			_banner_card.hide()


func set_brush_radius(radius: float) -> void:
	_brush_radius = radius
	_refresh_info_text()


func set_mouse_captured(captured: bool) -> void:
	_mouse_captured = captured
	_refresh_info_text()


func set_power_status(powered: bool) -> void:
	_is_powered = powered
	_status_label.add_theme_color_override("font_color", UI.TEAL if powered else UI.AMBER)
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
	_prompt_text = prompt_text
	_prompt_label.text = UI.controls_for_gamepad(prompt_text) if GameState.using_controller else prompt_text
	_prompt_card.visible = not prompt_text.is_empty()


func show_banner(text: String, color: Color, duration: float = 2.4) -> void:
	if _banner_label == null:
		return
	_banner_label.text = text
	_banner_label.add_theme_color_override("font_color", color)
	_banner_card.show()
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
		_status_label.text = "电路  %s\n磁豺  %s" % [circuit_tag, _jackal_status]


func _build_ui() -> void:
	var root := UI.root(self)
	var mission := UI.panel()
	root.add_child(mission)
	UI.anchor(mission, 0.0, 0.0, 0.0, 0.0, Vector4(26, 24, 295, 24))
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 7)
	mission.add_child(info)
	info.add_child(UI.label("磁豺电路", 25))
	_status_label = UI.label("", 16, UI.AMBER)
	info.add_child(_status_label)
	_keys_label = UI.label("", 14, UI.MUTED)
	_keys_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(_keys_label)

	var readout_card := UI.panel()
	root.add_child(readout_card)
	UI.anchor(readout_card, 1.0, 0.0, 1.0, 0.0, Vector4(-210, 24, -26, 24))
	_readout_label = UI.label("", 17)
	_readout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	readout_card.add_child(_readout_label)
	UI.reticle(root)

	_banner_card = UI.panel(UI.AMBER)
	root.add_child(_banner_card)
	UI.anchor(_banner_card, 0.33, 0.0, 0.67, 0.0, Vector4(0, 24, 0, 24))
	_banner_label = UI.label("", 19)
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_card.add_child(_banner_label)
	_banner_card.hide()

	_prompt_card = UI.panel(UI.TEAL)
	root.add_child(_prompt_card)
	UI.anchor(_prompt_card, 0.25, 0.5, 0.75, 0.5, Vector4(0, 35, 0, 35))
	_prompt_label = UI.label("", 15)
	_prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_card.add_child(_prompt_label)
	_prompt_card.hide()

	var footer := CenterContainer.new()
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(footer)
	UI.anchor(footer, 0.0, 1.0, 1.0, 1.0, Vector4(26, -55, -26, -18))
	var footer_card := UI.panel(UI.EDGE, 10.0)
	footer.add_child(footer_card)
	_help = UI.label("", 13, UI.MUTED)
	footer_card.add_child(_help)


func _refresh_input_text(gamepad: bool) -> void:
	_keys_label.text = UI.controls_for_gamepad(CONTROLS) if gamepad else CONTROLS
	_help.text = UI.controls_for_gamepad(FOOTER) if gamepad else FOOTER
	_prompt_label.text = UI.controls_for_gamepad(_prompt_text) if gamepad else _prompt_text
