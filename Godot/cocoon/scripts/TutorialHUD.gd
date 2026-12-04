extends CanvasLayer

@onready var interface: Control = $Interface
@onready var lesson_label: Label = $Interface/Lesson
@onready var readout: Label = $Interface/Readout
@onready var controls: Label = $Interface/Controls/Margin/Keys
@onready var instruction: PanelContainer = $Interface/Instruction
@onready var objective: Label = $Interface/Instruction/Margin/Objective
@onready var help_label: Label = $Interface/Help

var _show_brush: bool = false


func _ready() -> void:
	interface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Set anchors explicitly so they survive scene conversion in the Windows export.
	_set_layout($Interface/Controls, Vector4.ZERO, Vector4(24, 62, 24, 62))
	_set_layout(readout, Vector4(1, 0, 1, 0), Vector4(-240, 23, -24, 23))
	_set_layout($Interface/Crosshair, Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-2.5, -2.5, 2.5, 2.5))
	instruction.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_set_layout(instruction, Vector4(0.13, 1, 0.87, 1), Vector4(0, -113, 0, -44))
	_set_layout($Interface/Help, Vector4(0, 1, 1, 1), Vector4(0, -35, 0, -10))


func _set_layout(control: Control, anchors: Vector4, offsets: Vector4) -> void:
	control.set_anchor_and_offset(SIDE_RIGHT, anchors.z, offsets.z)
	control.set_anchor_and_offset(SIDE_BOTTOM, anchors.w, offsets.w)
	control.set_anchor_and_offset(SIDE_LEFT, anchors.x, offsets.x)
	control.set_anchor_and_offset(SIDE_TOP, anchors.y, offsets.y)


func set_lesson(number: int, total: int, title: String, show_brush: bool) -> void:
	lesson_label.text = "%02d / %02d    %s" % [number, total, title]
	_show_brush = show_brush


func set_controls(message: String) -> void:
	controls.text = message


func set_objective(message: String) -> void:
	objective.text = message
	instruction.visible = not message.is_empty()


func set_help(message: String) -> void:
	if help_label != null:
		help_label.text = message


func set_readout(speed: float, sliding: bool, radius: float) -> void:
	var slide_status: String = "  ·  滑铲" if sliding else ""
	readout.text = "%.1f m/s%s" % [speed, slide_status]
	if _show_brush:
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and int(gs.get("sculpt_mode")) == 0:
			readout.text += "\n形态  【%s】" % str(gs.call("get_sculpt_shape_info").get("name", "磁墙"))
		else:
			readout.text += "\n笔刷半径  %.2f m" % radius
