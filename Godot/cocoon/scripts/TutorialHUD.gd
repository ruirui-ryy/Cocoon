extends CanvasLayer

const UI = preload("res://scripts/CocoonUI.gd")

var _lesson: Label
var _chapter: Label
var _readout: Label
var _controls: Label
var _objective: Label
var _objective_card: PanelContainer
var _help: Label
var _show_brush: bool = false
var _keyboard_controls: String = ""
var _keyboard_objective: String = ""
var _keyboard_help: String = "R 重来  ·  Enter 自由探索  ·  Esc 暂停"
var _readout_text: String = ""


func _ready() -> void:
	var hud := UI.root(self)
	var lesson_card := UI.panel(UI.EDGE)
	hud.add_child(lesson_card)
	UI.anchor(lesson_card, 0.0, 0.0, 0.0, 0.0, Vector4(26, 24, 382, 24))
	var lesson_stack := VBoxContainer.new()
	lesson_stack.add_theme_constant_override("separation", 7)
	lesson_card.add_child(lesson_stack)
	_chapter = UI.label("", 13, UI.TEAL)
	lesson_stack.add_child(_chapter)
	_lesson = UI.label("", 25)
	_lesson.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lesson_stack.add_child(_lesson)
	_controls = UI.label("", 14, UI.MUTED)
	_controls.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lesson_stack.add_child(_controls)

	var readout_card := UI.panel()
	readout_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	hud.add_child(readout_card)
	UI.anchor(readout_card, 1.0, 0.0, 1.0, 0.0, Vector4(-200, 24, -26, 24))
	_readout = UI.label("", 16)
	_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	readout_card.add_child(_readout)

	UI.reticle(hud)

	_objective_card = UI.panel(UI.TEAL, 18.0)
	_objective_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hud.add_child(_objective_card)
	UI.anchor(_objective_card, 0.24, 1.0, 0.76, 1.0, Vector4(0, -100, 0, -62))
	var objective_stack := VBoxContainer.new()
	_objective_card.add_child(objective_stack)
	objective_stack.add_child(UI.label("当前目标", 13, UI.TEAL))
	_objective = UI.label("", 17)
	_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective_stack.add_child(_objective)
	_objective_card.hide()

	var footer := CenterContainer.new()
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(footer)
	UI.anchor(footer, 0.0, 1.0, 1.0, 1.0, Vector4(26, -55, -26, -18))
	var footer_card := UI.panel(UI.EDGE, 10.0)
	footer.add_child(footer_card)
	_help = UI.label("", 13, UI.MUTED)
	footer_card.add_child(_help)
	GameState.input_method_changed.connect(_refresh_input_text)
	_refresh_input_text(GameState.using_controller)


func set_lesson(number: int, _total: int, title: String, show_brush: bool) -> void:
	_chapter.text = "基础教学  %d / 4" % number if number <= 4 else "挑战" if number > 5 else "挑战大厅"
	_lesson.text = title
	_show_brush = show_brush


func set_controls(message: String) -> void:
	_keyboard_controls = message
	_refresh_input_text(GameState.using_controller)


func set_objective(message: String) -> void:
	_keyboard_objective = message
	_objective_card.visible = not message.is_empty()
	_refresh_input_text(GameState.using_controller)


func set_help(message: String) -> void:
	_keyboard_help = message
	_refresh_input_text(GameState.using_controller)


func set_readout(speed: float, sliding: bool, radius: float) -> void:
	var text := "%.1f m/s%s" % [speed, "  ·  滑铲" if sliding else ""]
	if _show_brush:
		if GameState.sculpt_mode == GameState.SculptMode.PREVIEW_SCULPT:
			text += "\n%s" % GameState.get_sculpt_shape_info()["name"]
		else:
			text += "\n笔刷半径 %.2f m" % radius
	if text != _readout_text:
		_readout_text = text
		_readout.text = text


func _refresh_input_text(gamepad: bool) -> void:
	_controls.text = UI.controls_for_gamepad(_keyboard_controls) if gamepad else _keyboard_controls
	_objective.text = UI.controls_for_gamepad(_keyboard_objective) if gamepad else _keyboard_objective
	_help.text = UI.controls_for_gamepad(_keyboard_help) if gamepad else _keyboard_help
