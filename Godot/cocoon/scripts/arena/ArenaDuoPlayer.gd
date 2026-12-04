extends Player

var is_replica: bool = false


func _ready() -> void:
	if is_replica:
		camera.current = false
		return
	super()


func _handle_interaction_and_sculpting(_delta: float) -> void:
	# The arena host applies both players' brushes to the shared terrain.
	pass


func _adjust_brush(decreasing: bool) -> void:
	_adjust_brush_radius(-brush_radius_step if decreasing else brush_radius_step)
