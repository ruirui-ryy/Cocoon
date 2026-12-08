extends SandTerrain

const Presets = preload("res://scripts/pvp/PvPMapPresets.gd")
const CELL_FIELDS := 5
const CELL_BYTES := 7
# 1,120 bytes of terrain plus headers fits within ENet's default MTU.
const CELLS_PER_CHUNK := 160

var preset: Presets
var revision := 0
var _dirty_rows: Dictionary = {}
var _published_cells: Dictionary = {}
var _wall_ids: Dictionary = {}
var _wall_order: Array[int] = []
var _published_walls: Array = []
var _next_wall_id := 1
var _record_changes := false


func restore_preset(authoritative: bool) -> void:
	_record_changes = false
	if _editable_cells.is_empty():
		set_terrain_preset(preset.elevation, preset.magnetized)
		_editable_cells.resize(grid_size * grid_size)
		for index in _editable_cells.size():
			var point := _vertices[index]
			_editable_cells[index] = int(not preset.protected_at(point.x, point.z))
	else:
		restore_terrain_preset()
	_dirty_rows.clear()
	_published_cells.clear()
	_wall_ids.clear()
	_wall_order.clear()
	_published_walls.clear()
	_next_wall_id = 1
	revision = 0
	_record_changes = authoritative


func advance(delta: float) -> void:
	_physics_process(delta)


func get_wall_at(point: Vector3) -> VerticalMagneticWall:
	return _vertical_wall_at(point)


func can_build_at(point: Vector3, radius: float = 0.0) -> bool:
	if not is_within_bounds(point) or preset.protected_at(point.x, point.z):
		return false
	if radius <= 0.0:
		return true
	for index in _cells_in_radius(Vector2(point.x, point.z), radius + cell_size * 0.72):
		if not _can_edit_cell(index):
			return false
	return true


func deploy_wall(point: Vector3, axis: Vector3) -> VerticalMagneticWall:
	if _wall_order.size() >= 24 or not can_build_at(point, 3.15):
		return null
	for existing: VerticalMagneticWall in _vertical_walls:
		var offset := existing.global_position - point
		if Vector2(offset.x, offset.z).length() < 3.0:
			return null
	var wall := place_vertical_magnetic_wall(point, axis)
	if wall != null:
		_wall_ids[_next_wall_id] = wall
		_wall_order.append(_next_wall_id)
		_next_wall_id += 1
	return wall


func is_tether_surface(point: Vector3) -> bool:
	# Preset routes provide an anchor only on meaningful inclines.
	return is_magnetized_at_world_pos(point) and get_normal_at_world_pos(point).y < 0.96


func _rebuild_mesh_region(min_x: int, max_x: int, min_z: int, max_z: int, immediate_collision: bool,
		visual_only: bool = false) -> void:
	super(min_x, max_x, min_z, max_z, immediate_collision, visual_only)
	if not _record_changes:
		return
	for row in range(min_z, max_z + 1):
		var previous: Vector2i = _dirty_rows.get(row, Vector2i(grid_size, -1))
		_dirty_rows[row] = Vector2i(mini(previous.x, min_x), maxi(previous.y, max_x))


func collect_changes() -> Dictionary:
	var cells := PackedFloat32Array()
	for row: int in _dirty_rows:
		var span: Vector2i = _dirty_rows[row]
		for x in range(span.x, span.y + 1):
			_record_cell(row * grid_size + x, cells)
	_dirty_rows.clear()

	var walls: Array = []
	for id in _wall_order.duplicate():
		var wall := _wall_ids[id] as VerticalMagneticWall
		if not is_instance_valid(wall) or wall.is_queued_for_deletion():
			_wall_ids.erase(id)
			_wall_order.erase(id)
			continue
		walls.append([id, wall.position, wall.rotation.y, wall.hardened, wall.unstable])

	if cells.is_empty() and walls == _published_walls:
		return {}
	revision += 1
	_published_walls = walls
	return {"cells": cells, "walls": walls}


func _record_cell(index: int, cells: PackedFloat32Array) -> void:
	var baseline := Vector4(_baseline_heights[index], _baseline_magnetized[index], 0.0, 0.0)
	var current := Vector4(heights[index], magnetized[index], hardened[index], unstable[index])
	if current == _published_cells.get(index, baseline):
		return
	if current == baseline:
		_published_cells.erase(index)
	else:
		_published_cells[index] = current
	_append_cell(cells, index, current)


func initial_state() -> Dictionary:
	var cells := PackedFloat32Array()
	for index: int in _published_cells:
		var cell: Vector4 = _published_cells[index]
		_append_cell(cells, index, cell)
	return {"cells": cells, "walls": _published_walls}


func _append_cell(cells: PackedFloat32Array, index: int, cell: Vector4) -> void:
	cells.append(index)
	cells.append(cell.x)
	cells.append(cell.y)
	cells.append(cell.z)
	cells.append(cell.w)


static func encode_chunk(cells: PackedFloat32Array, first: int, last: int) -> PackedByteArray:
	var data := PackedByteArray()
	@warning_ignore("integer_division")
	data.resize((last - first) / CELL_FIELDS * CELL_BYTES)
	var at := 0
	for i in range(first, last, CELL_FIELDS):
		data.encode_u16(at, int(cells[i]))
		data.encode_float(at + 2, cells[i + 1])
		# PvP presets and tools use boolean cell states.
		data[at + 6] = int(cells[i + 2]) | (int(cells[i + 3]) << 1) | (int(cells[i + 4]) << 2)
		at += CELL_BYTES
	return data


static func decode_chunk(data: PackedByteArray, cells: PackedFloat32Array) -> void:
	if data.size() % CELL_BYTES != 0:
		return
	for at in range(0, data.size(), CELL_BYTES):
		var flags := data[at + 6]
		cells.append(data.decode_u16(at))
		cells.append(data.decode_float(at + 2))
		cells.append(flags & 1)
		cells.append((flags >> 1) & 1)
		cells.append((flags >> 2) & 1)


func apply_state(version: int, cells: PackedFloat32Array, walls: Array) -> void:
	if not cells.is_empty():
		var min_x := grid_size
		var min_z := grid_size
		var max_x := 0
		var max_z := 0
		var height_changed := false
		for i in range(0, cells.size(), CELL_FIELDS):
			var index := int(cells[i])
			var x := index % grid_size
			@warning_ignore("integer_division")
			var z := index / grid_size
			min_x = mini(min_x, x)
			min_z = mini(min_z, z)
			max_x = maxi(max_x, x)
			max_z = maxi(max_z, z)
			var height := cells[i + 1]
			if heights[index] != height:
				height_changed = true
				heights[index] = height
			magnetized[index] = cells[i + 2]
			hardened[index] = cells[i + 3]
			unstable[index] = cells[i + 4]
			_uv2s[index] = Vector2(hardened[index], unstable[index])
		_rebuild_mesh_region(min_x, max_x, min_z, max_z, height_changed, not height_changed)

	var alive := {}
	for row: Array in walls:
		var id: int = row[0]
		var wall: VerticalMagneticWall = _wall_ids.get(id)
		if wall == null:
			var yaw: float = row[2]
			var center: Vector3 = row[1] - Vector3.UP * (VerticalMagneticWall.SIZE.y * 0.5 - 0.10)
			wall = place_vertical_magnetic_wall(to_global(center), global_basis * Vector3(cos(yaw), 0.0, -sin(yaw)))
			_wall_ids[id] = wall
		alive[id] = true
		if wall.hardened != row[3] or wall.unstable != row[4]:
			wall.hardened = row[3]
			wall.unstable = row[4]
			wall.update_magnetic_finish()
	for id: int in _wall_ids.keys():
		if not alive.has(id):
			_remove_vertical_wall(_wall_ids[id])
			_wall_ids.erase(id)
	revision = version
