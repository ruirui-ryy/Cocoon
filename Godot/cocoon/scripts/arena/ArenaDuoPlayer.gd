extends Player

const TOOL_ACTIONS: Array[StringName] = [
	&"sculpt_raise", &"sculpt_demagnetize", &"interact", &"slice_sand",
]

var arena: Node
var is_replica := false
var network_mode := 0
var network_shape := 0
var _remote_keys: Array[int] = []
var _held_tools := 0
var _pressed_tools := 0


func _ready() -> void:
	if is_replica:
		camera.current = false
		return
	super()


func _unhandled_input(event: InputEvent) -> void:
	if not is_replica:
		super(event)


func _adjust_brush(decreasing: bool) -> void:
	if arena != null and not multiplayer.is_server():
		arena.send_brush_adjustment(decreasing)
		return
	super(decreasing)


func adjust_remote_brush(decreasing: bool) -> void:
	if _held_chunk != null:
		_hold_distance = clampf(_hold_distance + (-0.6 if decreasing else 0.6), 2.8, 10.5)
	elif _get_sculpt_mode() == 0:
		network_shape = posmod(network_shape + (1 if decreasing else -1), 3)
	else:
		_adjust_brush_radius(-brush_radius_step if decreasing else brush_radius_step)


func _handle_interaction_and_sculpting(delta: float) -> void:
	if arena == null:
		return
	if not multiplayer.is_server():
		return
	if arena.can_use_terrain_tool(self):
		super(delta)
		arena.update_tool_owner(self)


func step_network_tools(delta: float) -> void:
	_secondary_lockout = maxf(_secondary_lockout - delta, 0.0)
	_primary_lockout = maxf(_primary_lockout - delta, 0.0)
	_demag_sfx_cooldown = maxf(_demag_sfx_cooldown - delta, 0.0)
	_pressed_tools = 0
	if not _remote_keys.is_empty():
		var next: int = _remote_keys.pop_front()
		_pressed_tools = next & ~_held_tools
		_held_tools = next
	_handle_interaction_and_sculpting(delta)


func queue_tool_state(keys: int) -> void:
	if _remote_keys.size() < 24:
		_remote_keys.append(keys)


func clear_network_tools() -> void:
	_remote_keys.clear()
	_pressed_tools = 0
	_held_tools = 0
	cancel_tool_action()


func has_terrain_gesture() -> bool:
	return _is_magnetic_lifting or _vec_drag_kind != VEC_DRAG_NONE


func terrain_preview() -> Array:
	if _vec_drag_kind == VEC_DRAG_SCULPT:
		var points := _vec_points.duplicate()
		if points.is_empty() or points[-1].distance_squared_to(_vec_end_world) > 0.0625:
			points.append(_vec_end_world)
		return [1, _get_sculpt_shape(), points, _vec_start_world, _vec_end_world, _vec_target_top_y]
	if _vec_drag_kind == VEC_DRAG_TRENCH:
		return [2, _vec_points, clampf(brush_radius * 0.52, 0.9, 2.4)]
	if _is_magnetic_lifting:
		return [3, _lift_anchor_world, _lift_last_y]
	if _is_slicing and _slice_valid:
		return [4, _slice_hit_pos, _slice_cut_y]
	return []


func _tool_enabled() -> bool:
	return true if is_replica else super()


func _tool_action_pressed(action: StringName) -> bool:
	return _has_key(_held_tools, action) if is_replica else super(action)


func _tool_action_just_pressed(action: StringName) -> bool:
	return _has_key(_pressed_tools, action) if is_replica else super(action)


func _get_sculpt_mode() -> int:
	return network_mode if is_replica else super()


func _get_sculpt_shape() -> int:
	return network_shape if is_replica else super()


func _has_key(mask: int, action: StringName) -> bool:
	var index := TOOL_ACTIONS.find(action)
	return index >= 0 and (mask & (1 << index)) != 0
