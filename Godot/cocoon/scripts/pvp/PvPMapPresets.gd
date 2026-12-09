extends RefCounted

const RING := 0
const FOUNDRY := 1
const CORE_RADIUS := 5.0

var mode: int
var title: String
var half_size: Vector2
var team_size: int
var round_seconds: float
var wins_needed: int
var blast_range: float


func _init(map_mode: int) -> void:
	mode = map_mode
	var foundry := mode == FOUNDRY
	title = "双极熔炉 · Bipolar Foundry" if foundry else "断磁环 · Severed Ring"
	half_size = Vector2(77, 56) if foundry else Vector2(50, 40)
	team_size = 2 if foundry else 1
	round_seconds = 120.0 if foundry else 90.0
	wins_needed = 5 if foundry else 4
	blast_range = 48.0 if foundry else 30.0


func spawn(slot: int) -> Vector3:
	var side := -1.0 if slot < team_size else 1.0
	var lane := slot % team_size
	if mode == RING:
		return Vector3(side * 39.0, 8.08, 0)
	return Vector3(side * 60.0, 12.08, side * (5.0 if lane == 0 else -5.0))


func spawn_yaw(slot: int) -> float:
	return -PI / 2.0 if slot < team_size else PI / 2.0


func elevation(x: float, z: float) -> float:
	var ax := absf(x)
	var az := absf(z)
	var foundry := mode == FOUNDRY
	var h := 0.0
	if foundry:
		var trench := (1.0 - smoothstep(6.0, 22.0, ax)) * smoothstep(4.0, 11.0, az)
		# Four shallow recovery ramps cut across the sides of the cooling channel.
		var ramp_lane := minf(absf(az - 12.0), absf(az - 40.0))
		var recovery := (1.0 - smoothstep(2.2, 5.0, ramp_lane)) * smoothstep(1.0, 20.0, ax)
		h -= 8.0 * trench * (1.0 - recovery * 0.65)
		var furnace := smoothstep(34.0, 57.0, ax) * (1.0 - smoothstep(64.0, 70.0, ax))
		h += 12.0 * furnace * (1.0 - smoothstep(9.0, 23.0, az))
		var wing_edge := _lobe_edge(x, z)
		h += 2.4 * smoothstep(0.0, 4.7, wing_edge) * (1.0 - smoothstep(5.4, 12.0, wing_edge)) \
			* smoothstep(24.0, 35.0, ax) * smoothstep(12.0, 21.0, az)
	else:
		var chute := minf(absf(ax - 19.0) + (maxf(7.0 - z, 0.0) + maxf(z - 17.0, 0.0)) * 1.35,
			absf(z - 17.0) + maxf(ax - 19.0, 0.0))
		var exits := (1.0 - smoothstep(2.0, 5.0, absf(z - 17.0))) * smoothstep(16.0, 24.0, ax)
		h -= 4.0 * (1.0 - smoothstep(2.2, 8.0, chute)) * (1.0 - exits)
		var launch := smoothstep(21.0, 37.0, ax) * (1.0 - smoothstep(40.5, 44.0, ax))
		h += 8.0 * launch * (1.0 - smoothstep(5.0, 14.0, az))

	var branch := _side_route_weight(ax, az)
	var branch_height := lerpf(4.0, 12.0, smoothstep(26.0, 57.0, ax)) if foundry \
		else lerpf(2.0, 8.0, smoothstep(14.0, 37.0, ax))
	h = lerpf(h, branch_height, branch)
	var ring := _ring_distance(x, z)
	h += smoothstep(0.0, 6.0, ring) * 3.2
	return h


func side_route_z(x: float) -> float:
	var ax := absf(x)
	if mode == FOUNDRY:
		return lerpf(11.0, 16.0, 1.0 - smoothstep(26.0, 57.0, ax))
	return lerpf(7.0, 13.0, 1.0 - smoothstep(14.0, 37.0, ax))


func _side_route_weight(ax: float, az: float) -> float:
	var width := 1.0 - smoothstep(2.0, 4.8, absf(az - side_route_z(ax)))
	var approach := smoothstep(22.0, 29.0, ax) if mode == FOUNDRY else smoothstep(9.0, 16.0, ax)
	var exit := 1.0 - smoothstep(57.0, 64.0, ax) if mode == FOUNDRY else 1.0 - smoothstep(37.0, 42.0, ax)
	return width * approach * exit


func _ring_distance(x: float, z: float) -> float:
	# Rounded rectangular loop with long straights and room to carve the corners.
	var corner := 17.0
	var q := Vector2(absf(x), absf(z)) - (half_size - Vector2.ONE * (corner + 5.0))
	return q.max(Vector2.ZERO).length() + minf(maxf(q.x, q.y), 0.0) - corner


func _lobe_edge(x: float, z: float) -> float:
	return (Vector2((absf(x) - 32.0) / 32.0, z / 36.0).length() - 1.0) * 32.0


func magnetized(x: float, z: float) -> bool:
	if _ring_distance(x, z) >= -5.0 or _side_route_weight(absf(x), absf(z)) > 0.20:
		return true
	if mode == FOUNDRY:
		return absf(_lobe_edge(x, z)) <= 5.1 or (absf(z) < 8.0 and absf(x) > 16.0)
	return ((absf(x) > 24.0 and absf(z) < 7.0)
		or (absf(x) < 26.0 and absf(z - 17.0) < 4.0)
		or (absf(absf(x) - 19.0) < 4.0 and z > 3.0 and z < 19.0))


func protected_at(x: float, z: float) -> bool:
	var ax := absf(x)
	var az := absf(z)
	if ax > half_size.x - 2.0 or az > half_size.y - 2.0 or Vector2(x, z).length() < 7.0:
		return true
	if _ring_distance(x, z) >= -3.5:
		return true
	if mode == FOUNDRY:
		return ((ax > 50.0 and az < 13.0)
			or (ax < 23.0 and minf(absf(az - 12.0), absf(az - 40.0)) < 2.7)
			or (ax < 36.0 and absf(az - 24.0) < 3.5))
	return ((ax > 33.0 and az < 9.0)
		or (ax > 16.0 and ax < 29.0 and absf(z - 17.0) < 3.2)
		or (ax < 26.0 and absf(z + 16.0) < 3.2))


func boost_points() -> Array[Vector2]:
	var points: Array[Vector2] = []
	for side: float in [-1.0, 1.0]:
		if mode == RING:
			points.append_array([Vector2(side * 31, side * 18), Vector2(side * 15, 22)])
		else:
			points.append_array([Vector2(side * 50, -21), Vector2(side * 50, 21), Vector2(side * 28, 0)])
	return points


func fodder_points() -> Array[Vector2]:
	var points: Array[Vector2] = []
	for side: float in [-1.0, 1.0]:
		points.append(Vector2(side * (23 if mode == RING else 37), 1))
		points.append(Vector2(side * 14, 14 if mode == RING else -10))
	return points
