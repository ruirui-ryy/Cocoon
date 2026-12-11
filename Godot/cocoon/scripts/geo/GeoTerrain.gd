extends Node3D

signal flood_released

const TERRAIN_SHADER = preload("res://shaders/geo_terrain.gdshader")
const FLUID_SHADER = preload("res://shaders/geo_fluid.gdshader")

const SIDE := 257
const CELL := 2.0
const CELL_AREA := CELL * CELL
const EDGE := 256.0
const COUNT := SIDE * SIDE
const TILE_CELLS := 32
const TILES := 8
const TILE_SIDE := TILE_CELLS + 1
const STEP := 1.0 / 20.0
const FLUID_MESH_BUDGET_USEC := 1800
const MAX_SAND := 95.0
const STEAM_RADIUS := 12.0
const WATER_SOURCE := Vector2(-136.0, -144.0)
const LAVA_SOURCE := Vector2(136.0, -144.0)
const DIRECTIONS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
const OFFSETS := [-1, 1, -SIDE, SIDE]

var bedrock_h := PackedFloat32Array()
var sand_h := PackedFloat32Array()
var obsidian_h := PackedFloat32Array()
var solid_h := PackedFloat32Array()
var water := PackedFloat32Array()
var lava := PackedFloat32Array()
var water_flow := PackedVector2Array()
var spring_flow := 14.0
var vent_flow := 8.0
var erosion_enabled := true
var conserve_sand := false
var sand_stock := 0.0 # Sum of vertex depths. Multiply by CELL_AREA for cubic meters.
var edit_version := 0

class Steam:
	var remaining := 6.0
	var plume: GPUParticles3D

var _steam: Dictionary[Vector2i, Steam] = {}
var _steam_mesh: QuadMesh
var _steam_process: ParticleProcessMaterial
var _nodes: Array[MeshInstance3D] = []
var _dirty := PackedByteArray()
var _indices := PackedInt32Array()
var _fluid_normals := PackedVector3Array()
var _delta_depth := PackedFloat32Array()
var _delta_cells := PackedInt32Array()
# A nonempty rectangle records the portion of each simulation tile to visit.
var _active_water_tiles: Array[Rect2i] = []
var _active_lava_tiles: Array[Rect2i] = []
var _shown_water := PackedFloat32Array()
var _shown_lava := PackedFloat32Array()
var _surface_flags := PackedByteArray()
var _elapsed := 0.0
var _fluid_cursor := 0
var _headless := false


func _ready() -> void:
	_headless = DisplayServer.get_name() == "headless"
	for z in range(TILE_CELLS):
		for x in range(TILE_CELLS):
			var a := z * TILE_SIDE + x
			_indices.append_array(PackedInt32Array([a, a + 1, a + TILE_SIDE,
				a + 1, a + TILE_SIDE + 1, a + TILE_SIDE]))
	_fluid_normals.resize(TILE_SIDE * TILE_SIDE)
	_fluid_normals.fill(Vector3.UP)
	for layer in range(3):
		var material := ShaderMaterial.new()
		material.shader = TERRAIN_SHADER if layer == 0 else FLUID_SHADER
		if layer == 2:
			material.set_shader_parameter("molten", true)
		for tile in range(TILES * TILES):
			var node := MeshInstance3D.new()
			node.name = "%s_%02d" % [["Terrain", "Water", "Lava"][layer], tile]
			node.material_override = material
			if layer != 0:
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(node)
			_nodes.append(node)
	_dirty.resize(_nodes.size())
	_prepare_steam()
	reset_canyon()


func reset_canyon() -> void:
	for field in [bedrock_h, sand_h, obsidian_h, solid_h, water, lava,
			_delta_depth, _shown_water, _shown_lava, _surface_flags, water_flow]:
		field.resize(COUNT)
	obsidian_h.fill(0.0)
	water.fill(0.0)
	lava.fill(0.0)
	water_flow.fill(Vector2.ZERO)
	_shown_water.fill(0.0)
	_shown_lava.fill(0.0)
	_surface_flags.fill(0)
	for active in [_active_water_tiles, _active_lava_tiles]:
		active.resize(TILES * TILES)
		active.fill(Rect2i())
	_delta_depth.fill(0.0)
	_delta_cells.clear()
	for geyser in _steam.values():
		geyser.plume.queue_free()
	_steam.clear()
	sand_stock = 0.0
	_elapsed = 0.0
	_fluid_cursor = 0
	var noise := FastNoiseLite.new()
	noise.seed = 8421
	noise.frequency = 0.018
	for z in range(SIDE):
		var wz := z * CELL - EDGE
		for x in range(SIDE):
			var wx := x * CELL - EDGE
			var index := z * SIDE + x
			var rim := smoothstep(165.0, 254.0, maxf(absf(wx), absf(wz))) * 52.0
			var north := clampf((35.0 - wz) / 190.0, 0.0, 1.45)
			var center := _channel_center(wz)
			var channel := absf(absf(wx) - center)
			var incised := 1.0 - smoothstep(6.0, 28.0, channel)
			var valleys := 1.0 - smoothstep(-65.0, -10.0, wz)
			var divide := exp(-pow(wx / 29.0, 2.0)) * valleys
			var gorge_x := -15.0 + sin(wz * 0.025) * 24.0
			var gorge := smoothstep(56.0, 95.0, wz) * (1.0 - smoothstep(20.0, 72.0, absf(wx - gorge_x)))
			var overlook := exp(-pow(wx / 25.0, 2.0) - pow((wz - 35.0) / 19.0, 2.0))
			var relief := noise.get_noise_2d(wx, wz)
			var floor_y := -5.0 + north * 43.0 - maxf(0.0, wz) * 0.08
			var banks := (1.0 - incised * valleys) * (7.0 + relief * 9.0)
			bedrock_h[index] = floor_y + rim + banks + divide * 1.6 - gorge * 35.0 + overlook * 17.0
			sand_h[index] = (1.7 + banks * 0.55 + divide * 20.0 + overlook * 4.0) * (1.0 - gorge * 0.55)
			solid_h[index] = bedrock_h[index] + sand_h[index]
			if gorge > 0.72:
				water[index] = clampf(-31.0 - solid_h[index], 0.0, 18.0)
			if wz >= -148.0 and wz <= -52.0 and channel < 11.0:
				var rill := (1.0 - smoothstep(2.0, 11.0, channel)) * (1.0 - smoothstep(-85.0, -52.0, wz))
				if wx < 0.0:
					water[index] = 0.86 * rill
				else:
					lava[index] = 0.72 * rill
			if water[index] > 0.0:
				_activate(_active_water_tiles, index)
			if lava[index] > 0.0:
				_activate(_active_lava_tiles, index)
	# Let the spring and vent establish visible headwaters before handing over control.
	for tick in range(30):
		_step_fluids(STEP)
	_dirty.fill(1)
	for slot in range(_nodes.size()):
		_rebuild(slot)


func _channel_center(z: float) -> float:
	var north := clampf((35.0 - z) / 190.0, 0.0, 1.45)
	return 36.0 + north * 106.0 - sin((z + 144.0) * 0.044) * 9.0


func _physics_process(delta: float) -> void:
	_elapsed += minf(delta, STEP * 2.0)
	while _elapsed >= STEP:
		_elapsed -= STEP
		_step_fluids(STEP)
	_update_steam(delta)


func _process(_delta: float) -> void:
	# Solid edits appear in the current frame. Spread fluid uploads over render frames.
	for tile in range(TILES * TILES):
		if _dirty[tile]:
			_rebuild(tile)
	var rebuilt := 0
	var tile_count := TILES * TILES
	var deadline := Time.get_ticks_usec() + FLUID_MESH_BUDGET_USEC
	for scan in range(tile_count * 2):
		var slot := tile_count + _fluid_cursor
		_fluid_cursor = (_fluid_cursor + 1) % (tile_count * 2)
		if _dirty[slot]:
			_rebuild(slot)
			rebuilt += 1
			if rebuilt == 3 or Time.get_ticks_usec() >= deadline:
				break


func _index(x: int, z: int) -> int:
	return z * SIDE + x


func _grid(x: float, z: float) -> Vector2:
	return Vector2(clampf((x + EDGE) / CELL, 0.0, SIDE - 1),
		clampf((z + EDGE) / CELL, 0.0, SIDE - 1))


func _world(x: int, z: int) -> Vector2:
	return Vector2(x * CELL - EDGE, z * CELL - EDGE)


func _sample(field: PackedFloat32Array, x: float, z: float) -> float:
	var p := _grid(x, z)
	var ix := mini(int(p.x), SIDE - 2)
	var iz := mini(int(p.y), SIDE - 2)
	var i := _index(ix, iz)
	return lerpf(lerpf(field[i], field[i + 1], p.x - ix),
		lerpf(field[i + SIDE], field[i + SIDE + 1], p.x - ix), p.y - iz)


func get_height_at_world(x: float, z: float) -> float:
	return _sample(solid_h, x, z)


func get_mesh_height_at_world(x: float, z: float) -> float:
	# Keep the brush overlay on the rendered triangles, including across sharp saddles.
	var p := _grid(x, z)
	var ix := mini(int(p.x), SIDE - 2)
	var iz := mini(int(p.y), SIDE - 2)
	var i := _index(ix, iz)
	var u := p.x - ix
	var v := p.y - iz
	if u + v <= 1.0:
		return solid_h[i] * (1.0 - u - v) + solid_h[i + 1] * u + solid_h[i + SIDE] * v
	return solid_h[i + SIDE + 1] * (u + v - 1.0) + solid_h[i + 1] * (1.0 - v) + solid_h[i + SIDE] * (1.0 - u)


func get_normal_at_world(x: float, z: float) -> Vector3:
	var p := _grid(x, z)
	var ix := mini(int(p.x), SIDE - 2)
	var iz := mini(int(p.y), SIDE - 2)
	var i := _index(ix, iz)
	var dx := lerpf(solid_h[i + 1] - solid_h[i], solid_h[i + SIDE + 1] - solid_h[i + SIDE], p.y - iz)
	var dz := lerpf(solid_h[i + SIDE] - solid_h[i], solid_h[i + SIDE + 1] - solid_h[i + 1], p.x - ix)
	return Vector3(-dx, CELL, -dz).normalized()


func get_water_at_world(x: float, z: float) -> float:
	return _sample(water, x, z)


func get_lava_at_world(x: float, z: float) -> float:
	return _sample(lava, x, z)


func get_sand_at_world(x: float, z: float) -> float:
	return _sample(sand_h, x, z)


func get_obsidian_at_world(x: float, z: float) -> float:
	return _sample(obsidian_h, x, z)


func get_water_flow_at_world(x: float, z: float) -> Vector2:
	var p := _grid(x, z)
	var ix := mini(int(p.x), SIDE - 2)
	var iz := mini(int(p.y), SIDE - 2)
	var i := _index(ix, iz)
	return water_flow[i].lerp(water_flow[i + 1], p.x - ix).lerp(
		water_flow[i + SIDE].lerp(water_flow[i + SIDE + 1], p.x - ix), p.y - iz)


func raycast_terrain(origin: Vector3, direction: Vector3, max_dist: float) -> Dictionary:
	var dir := direction.normalized()
	if dir.is_zero_approx() or max_dist <= 0.0:
		return {}
	# Clip to the canyon footprint so clamped height samples cannot hit an imaginary extension.
	var near := 0.0
	var far := max_dist
	for axis in [0, 2]:
		if absf(dir[axis]) < 0.00001:
			if absf(origin[axis]) > EDGE:
				return {}
			continue
		var a: float = (-EDGE - origin[axis]) / dir[axis]
		var b: float = (EDGE - origin[axis]) / dir[axis]
		near = maxf(near, minf(a, b))
		far = minf(far, maxf(a, b))
	if near > far:
		return {}
	if dir.y > 0.0 and origin.y > 120.0:
		return {}
	var previous := near
	var distance := near
	while distance <= far:
		var point := origin + dir * distance
		if point.y <= get_height_at_world(point.x, point.z):
			for iteration in range(10):
				var middle := (previous + distance) * 0.5
				point = origin + dir * middle
				if point.y > get_height_at_world(point.x, point.z):
					previous = middle
				else:
					distance = middle
			point = origin + dir * distance
			point.y = get_height_at_world(point.x, point.z)
			return {"position": point, "normal": get_normal_at_world(point.x, point.z)}
		if distance == far:
			break
		previous = distance
		distance = minf(distance + clampf(distance * 0.05, 0.8, 4.5), far)
	return {}


func sculpt(center: Vector2, radius: float, amount: float, operation: StringName = &"add",
		target: float = 0.0, end: Vector2 = Vector2.ZERO, end_y: float = 0.0) -> void:
	var segment := operation == &"grade" or operation == &"trench"
	if not segment:
		end = center
	var start_cell := _grid(minf(center.x, end.x) - radius, minf(center.y, end.y) - radius)
	var end_cell := _grid(maxf(center.x, end.x) + radius, maxf(center.y, end.y) + radius).ceil()
	var axis := end - center
	var axis_length := axis.length_squared()
	var cells := PackedInt32Array()
	var changes := PackedFloat32Array()
	var water_before := PackedFloat32Array()
	var lava_before := PackedFloat32Array()
	var extracted := 0.0
	var requested := 0.0
	for z in range(int(start_cell.y), int(end_cell.y) + 1):
		for x in range(int(start_cell.x), int(end_cell.x) + 1):
			var p := _world(x, z)
			var t := clampf((p - center).dot(axis) / maxf(axis_length, 0.001), 0.0, 1.0)
			var weight := 1.0 - smoothstep(0.0, radius, p.distance_to(center + axis * t))
			if weight <= 0.0:
				continue
			var i := _index(x, z)
			var change := amount * weight
			match operation:
				&"add":
					# A light, simultaneous relaxation of the brush result, within its footprint.
					var average := 0.0
					for direction: Vector2i in DIRECTIONS:
						var nx := clampi(x + direction.x, 0, SIDE - 1)
						var nz := clampi(z + direction.y, 0, SIDE - 1)
						var neighbor_weight := 1.0 - smoothstep(0.0, radius, _world(nx, nz).distance_to(center))
						average += sand_h[_index(nx, nz)] + amount * neighbor_weight
					var relaxation := (average * 0.25 - sand_h[i] - change) * 0.08 * weight
					var limit := absf(change) * 0.08
					change += clampf(relaxation, -limit, limit)
				&"level":
					change = (target - solid_h[i]) * clampf(amount * weight, 0.0, 1.0)
				&"smooth":
					var average := (solid_h[_index(maxi(x - 1, 0), z)] + solid_h[_index(mini(x + 1, SIDE - 1), z)]
						+ solid_h[_index(x, maxi(z - 1, 0))] + solid_h[_index(x, mini(z + 1, SIDE - 1))]) * 0.25
					change = (average - solid_h[i]) * clampf(amount * weight, 0.0, 1.0)
				&"grade":
					change = (lerpf(target, end_y, t) - solid_h[i]) * weight
				&"trench":
					change = minf(0.0, lerpf(target, end_y, t) - solid_h[i]) * weight
			change = clampf(change, -sand_h[i], MAX_SAND - sand_h[i])
			if absf(change) > 0.0001:
				cells.append(i)
				changes.append(change)
				water_before.append(water[i])
				lava_before.append(lava[i])
				requested += maxf(0.0, change)
				extracted -= minf(0.0, change)
	var fraction := 1.0
	if conserve_sand and requested > 0.0:
		fraction = minf(1.0, (sand_stock + extracted) / requested)
	if conserve_sand:
		sand_stock = maxf(0.0, sand_stock + extracted - requested * fraction)
	for j in range(cells.size()):
		var i := cells[j]
		var change := changes[j]
		if change > 0.0:
			change *= fraction
		if absf(change) < 0.00001:
			continue
		sand_h[i] += change
		solid_h[i] += change
		_mark_solid(i)
	if not cells.is_empty():
		edit_version += 1
	# Route displaced fluid after the whole brush pass, so it sees the new surface.
	for j in range(cells.size()):
		if changes[j] > 0.0 and fraction > 0.0:
			var i := cells[j]
			_displace(water, _active_water_tiles, 1, i, minf(water_before[j], changes[j] * fraction))
			_displace(lava, _active_lava_tiles, 2, i, minf(lava_before[j], changes[j] * fraction))


func _displace(field: PackedFloat32Array, active: Array[Rect2i], layer: int, i: int, displaced: float) -> void:
	if displaced < 0.001:
		return
	var x := i % SIDE
	var z := floori(float(i) / SIDE)
	var weights := Vector4.ZERO
	var total := 0.0
	for k in range(4):
		var direction: Vector2i = DIRECTIONS[k]
		var p := Vector2i(x, z) + direction
		if p.x < 0 or p.x >= SIDE or p.y < 0 or p.y >= SIDE:
			continue
		var j: int = i + OFFSETS[k]
		weights[k] = 1.0 + maxf(0.0, solid_h[i] - solid_h[j])
		total += weights[k]
	field[i] -= displaced
	_mark_vertex(layer, x, z)
	for k in range(4):
		if weights[k] == 0.0:
			continue
		var j: int = i + OFFSETS[k]
		var share := displaced * weights[k] / total
		field[j] += share
		_activate(active, j)
		if layer == 1:
			water_flow[j] = (water_flow[j] + Vector2(DIRECTIONS[k]) * sqrt(share) * 9.0).limit_length(28.0)
		_mark_vertex(layer, j % SIDE, floori(float(j) / SIDE))


func flood_surge() -> void:
	for z in [-140.0, -132.0, -124.0, -116.0, -108.0]:
		_feed(water, _active_water_tiles, Vector2(-_channel_center(z), z), 42.0)
	flood_released.emit()


func _activate(active: Array[Rect2i], i: int) -> void:
	@warning_ignore("integer_division")
	var p := Vector2i(i % SIDE, i / SIDE)
	var tile := mini(p.y >> 5, TILES - 1) * TILES + mini(p.x >> 5, TILES - 1)
	var bounds := active[tile]
	if not bounds.has_area():
		active[tile] = Rect2i(p, Vector2i.ONE)
	elif not bounds.has_point(p):
		active[tile] = bounds.merge(Rect2i(p, Vector2i.ONE))


func _feed(field: PackedFloat32Array, active: Array[Rect2i], origin: Vector2, amount: float) -> void:
	if amount <= 0.0:
		return
	var p := Vector2i(_grid(origin.x, origin.y).round())
	# Preserve the volume and spread of the original 4 m source stencil.
	var depth := amount * (16.0 / CELL_AREA)
	var i := _index(p.x, p.y)
	field[i] += depth * 0.24
	_activate(active, i)
	for direction: Vector2i in DIRECTIONS:
		for distance in range(1, 3):
			var q := p + direction * distance
			i = _index(q.x, q.y)
			field[i] += depth * (0.11 if distance == 1 else 0.08)
			_activate(active, i)


func _step_fluids(delta: float) -> void:
	var dt := clampf(delta, 0.0, STEP)
	_feed(water, _active_water_tiles, WATER_SOURCE, spring_flow * dt)
	_feed(lava, _active_lava_tiles, LAVA_SOURCE, vent_flow * dt)
	_transport(water, _active_water_tiles, dt, 6.0, 0.52, true)
	_transport(lava, _active_lava_tiles, dt, 0.87, 0.20, false)
	for tile in range(TILES * TILES):
		var water_bounds := _active_water_tiles[tile]
		var lava_bounds := _active_lava_tiles[tile]
		var bounds := water_bounds
		if lava_bounds.has_area():
			bounds = bounds.merge(lava_bounds) if bounds.has_area() else lava_bounds
		if not bounds.has_area():
			continue
		var keep_water := false
		var keep_lava := false
		for z in range(bounds.position.y, bounds.end.y):
			var row := _index(bounds.position.x, z)
			for i in range(row, row + bounds.size.x):
				var wet := water[i]
				var hot := lava[i]
				if erosion_enabled and wet > 0.24 and water_flow[i].length_squared() > 66.0 \
						and sand_h[i] > 0.0 and obsidian_h[i] < 0.13:
					var p := _world(i % SIDE, i / SIDE)
					var downhill := get_normal_at_world(p.x, p.y)
					if downhill.y < 0.82:
						var lost := minf(sand_h[i], dt * 0.36 * (1.0 - downhill.y))
						sand_h[i] -= lost
						solid_h[i] -= lost
						_mark_solid(i)
				if wet > 0.08 and hot > 0.08:
					var mixed := minf(wet, hot) * minf(dt * 5.0, 1.0)
					water[i] -= mixed
					lava[i] -= mixed
					var solidified := (1.0 - smoothstep(13.0, 24.0, obsidian_h[i])) * mixed * 1.25
					if solidified > 0.0:
						obsidian_h[i] += solidified
						solid_h[i] += solidified
						_mark_solid(i)
					_refresh_steam(i)
					wet = water[i]
					hot = lava[i]
				var flags := int(wet >= 0.055) | (int(hot >= 0.055) << 1)
				if flags != _surface_flags[i]:
					_surface_flags[i] = flags
					_mark_vertex(0, i % SIDE, floori(float(i) / SIDE))
				var shown_water := _shown_water[i]
				if absf(wet - shown_water) >= 0.036 or (wet >= 0.04) != (shown_water >= 0.04):
					_mark_vertex(1, i % SIDE, floori(float(i) / SIDE))
				var shown_lava := _shown_lava[i]
				if absf(hot - shown_lava) >= 0.042 or (hot >= 0.04) != (shown_lava >= 0.04):
					_mark_vertex(2, i % SIDE, floori(float(i) / SIDE))
				keep_water = keep_water or wet > 0.0001 or water_flow[i] != Vector2.ZERO
				keep_lava = keep_lava or hot > 0.0001
		if not keep_water:
			_active_water_tiles[tile] = Rect2i()
		if not keep_lava:
			_active_lava_tiles[tile] = Rect2i()


func _transport(field: PackedFloat32Array, active: Array[Rect2i],
		dt: float, rate: float, fraction: float, is_water: bool) -> void:
	if dt <= 0.0:
		return
	for tile in range(TILES * TILES):
		var bounds := active[tile]
		if not bounds.has_area():
			continue
		for z in range(bounds.position.y, bounds.end.y):
			var row := _index(bounds.position.x, z)
			for i in range(row, row + bounds.size.x):
				var depth := field[i]
				if depth <= 0.0001:
					if is_water and water_flow[i] != Vector2.ZERO:
						water_flow[i] *= 0.65
						if water_flow[i].length_squared() < 0.0001:
							water_flow[i] = Vector2.ZERO
					continue
				var x := i % SIDE
				var surface := solid_h[i] + depth
				var flow := Vector4.ZERO
				var total := 0.0
				var velocity := water_flow[i] if is_water else Vector2.ZERO
				for k in range(4):
					var j: int = i + OFFSETS[k]
					if j < 0 or j >= COUNT or (k == 0 and x == 0) or (k == 1 and x == SIDE - 1):
						continue
					var sill := maxf(solid_h[i], solid_h[j])
					var head := surface - maxf(sill, solid_h[j] + field[j])
					if is_water and surface > sill:
						var momentum := velocity[k >> 1] * (-0.036 if k % 2 == 0 else 0.036)
						head += clampf(momentum, -0.48, minf(0.60, surface - sill))
					flow[k] = maxf(head, 0.0) * rate * dt
					total += flow[k]
				var scale := minf(1.0, depth * fraction / maxf(total, 0.00001))
				if total > 0.0:
					_accumulate_depth(i, -total * scale)
				for k in range(4):
					if flow[k] > 0.0:
						_accumulate_depth(i + OFFSETS[k], flow[k] * scale)
				if is_water:
					var current := Vector2(flow.y - flow.x, flow.w - flow.z) * (CELL * scale / (depth * dt))
					water_flow[i] = velocity.lerp(current.limit_length(27.0), 0.30)
	# Apply only touched cells, including the one-cell spill across tile boundaries.
	# Newly wet tiles participate in the surface pass now and in transport next tick.
	for i in _delta_cells:
		var change := _delta_depth[i]
		if change == 0.0:
			continue
		var previous := field[i]
		field[i] = maxf(previous + change, 0.0)
		_delta_depth[i] = 0.0
		if previous <= 0.0001 and change > 0.0:
			_activate(active, i)
	_delta_cells.clear()


func _accumulate_depth(i: int, change: float) -> void:
	if _delta_depth[i] == 0.0:
		_delta_cells.append(i)
	_delta_depth[i] += change


func _mark_solid(i: int) -> void:
	var x := i % SIDE
	var z := floori(float(i) / SIDE)
	_mark_vertex(0, x, z)
	# Central differences at a tile boundary depend on adjacent grid points.
	_mark_vertex(0, maxi(x - 1, 0), z)
	_mark_vertex(0, mini(x + 1, SIDE - 1), z)
	_mark_vertex(0, x, maxi(z - 1, 0))
	_mark_vertex(0, x, mini(z + 1, SIDE - 1))
	if water[i] >= 0.04 or _shown_water[i] >= 0.04:
		_mark_vertex(1, x, z)
	if lava[i] >= 0.04 or _shown_lava[i] >= 0.04:
		_mark_vertex(2, x, z)


func _mark_vertex(layer: int, x: int, z: int) -> void:
	var right := mini(x >> 5, TILES - 1)
	var bottom := mini(z >> 5, TILES - 1)
	var left := maxi((x - 1) >> 5, 0)
	var top := maxi((z - 1) >> 5, 0)
	var offset := layer * TILES * TILES
	for tz in range(top, bottom + 1):
		for tx in range(left, right + 1):
			_dirty[offset + tz * TILES + tx] = 1


func _rebuild(slot: int) -> void:
	_dirty[slot] = 0
	var layer := slot / (TILES * TILES)
	var tile := slot % (TILES * TILES)
	var x0 := (tile % TILES) * TILE_CELLS
	var z0 := (tile / TILES) * TILE_CELLS
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	if layer == 0:
		for z in range(z0, z0 + TILE_SIDE):
			for x in range(x0, x0 + TILE_SIDE):
				var i := _index(x, z)
				var dx := solid_h[_index(mini(x + 1, SIDE - 1), z)] - solid_h[_index(maxi(x - 1, 0), z)]
				var dz := solid_h[_index(x, mini(z + 1, SIDE - 1))] - solid_h[_index(x, maxi(z - 1, 0))]
				normals.append(Vector3(-dx, CELL * 2.0, -dz).normalized())
				var wetness := 0.72 if _surface_flags[i] & 1 else 0.0
				var heat := 0.86 if _surface_flags[i] & 2 else 0.0
				colors.append(Color(clampf(sand_h[i] / 4.0, 0.0, 1.0),
					clampf(obsidian_h[i] / 1.3, 0.0, 1.0), wetness, heat))
				vertices.append(Vector3(x * CELL - EDGE, solid_h[i], z * CELL - EDGE))
	else:
		var is_water := layer == 1
		var field := water if is_water else lava
		var shown := _shown_water if is_water else _shown_lava
		var visible_fluid := false
		for z in range(z0, z0 + TILE_SIDE):
			var world_z := z * CELL - EDGE
			var row := z * SIDE
			for x in range(x0, x0 + TILE_SIDE):
				var i := row + x
				var depth := field[i]
				shown[i] = depth
				var wet := depth >= 0.04
				visible_fluid = visible_fluid or wet
				var height := solid_h[i] + (depth + 0.025 if wet else -0.1)
				var speed := water_flow[i].length() if is_water else 0.0
				uvs.append(Vector2(depth, minf(speed / 12.0, 1.0)))
				vertices.append(Vector3(x * CELL - EDGE, height, world_z))
		if not visible_fluid:
			_nodes[slot].mesh = null
			return
		normals = _fluid_normals
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = _indices
	if layer == 0:
		arrays[Mesh.ARRAY_COLOR] = colors
	else:
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_nodes[slot].mesh = mesh


func _prepare_steam() -> void:
	var cloud := GradientTexture2D.new()
	cloud.width = 64
	cloud.height = 64
	cloud.fill = GradientTexture2D.FILL_RADIAL
	cloud.fill_from = Vector2(0.5, 0.5)
	cloud.fill_to = Vector2(0.98, 0.5)
	cloud.gradient = Gradient.new()
	cloud.gradient.colors = PackedColorArray([Color(0.93, 0.98, 1.0, 0.42),
		Color(0.88, 0.94, 1.0, 0.12), Color(0.86, 0.93, 1.0, 0.0)])
	cloud.gradient.offsets = PackedFloat32Array([0.0, 0.53, 1.0])
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.albedo_texture = cloud
	_steam_mesh = QuadMesh.new()
	_steam_mesh.size = Vector2(7.0, 7.0)
	_steam_mesh.material = material
	_steam_process = ParticleProcessMaterial.new()
	_steam_process.direction = Vector3.UP
	_steam_process.spread = 13.0
	_steam_process.gravity = Vector3(0.0, 2.5, 0.0)
	_steam_process.initial_velocity_min = 8.0
	_steam_process.initial_velocity_max = 18.0
	_steam_process.scale_min = 0.55
	_steam_process.scale_max = 1.65
	_steam_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_steam_process.emission_sphere_radius = 2.5


func _refresh_steam(i: int) -> void:
	var p := _world(i % SIDE, floori(float(i) / SIDE))
	var key := Vector2i((p / 8.0).round())
	var geyser := _steam.get(key) as Steam
	if geyser == null:
		if _steam.size() >= 48:
			return
		geyser = Steam.new()
		geyser.plume = GPUParticles3D.new()
		geyser.plume.amount = 25
		geyser.plume.lifetime = 2.8
		geyser.plume.visibility_aabb = AABB(Vector3(-17, -3, -17), Vector3(34, 72, 34))
		geyser.plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		geyser.plume.process_material = _steam_process
		geyser.plume.draw_pass_1 = _steam_mesh
		geyser.plume.emitting = not _headless
		geyser.plume.position = Vector3(p.x, solid_h[i] + 0.65, p.y)
		add_child(geyser.plume)
		_steam[key] = geyser
	else:
		geyser.plume.position.y = maxf(geyser.plume.position.y, solid_h[i] + 0.65)
	geyser.remaining = 6.0


func _update_steam(delta: float) -> void:
	for key in _steam.keys():
		var geyser := _steam[key]
		geyser.remaining -= delta
		if geyser.remaining <= 0.0:
			geyser.plume.queue_free()
			_steam.erase(key)
		elif not _headless:
			geyser.plume.emitting = geyser.remaining > 1.6


func get_steam_updraft_at(pos: Vector3) -> float:
	var lift := 0.0
	for geyser: Steam in _steam.values():
		var offset := pos - geyser.plume.position
		if offset.y >= -2.0 and offset.y < 52.0:
			var radius := STEAM_RADIUS + maxf(offset.y, 0.0) * 0.07
			var distance := Vector2(offset.x, offset.z).length()
			if distance < radius:
				lift = maxf(lift, lerpf(42.0, 34.0, distance / radius))
	return lift
