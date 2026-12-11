extends RefCounted

enum MapId { CRATER_BOWL, SPIRAL_MESA, TWIN_PEAK }

const NAMES := ["同心陨坑碗", "螺旋阶梯高原", "双峰钟摆盆地"]
const SUBTITLES := ["断环外壁 · 赤沙星环", "三阶盘山 · 断桥水道", "双峰对滑 · 八字共振"]
const HORIZONTAL_SCALE := 1.55
const MESA_STEPS := [138.0, 88.0, 36.0]
const PEAK_X := 120.0

class StoneBox:
	var center: Vector3
	var size: Vector3
	var yaw: float

	func _init(at: Vector3, dimensions: Vector3, angle: float = 0.0) -> void:
		center = at
		size = dimensions
		yaw = angle


var id: MapId
var magnet_spawns: Array[Vector2] = []
var spawn: Vector2
var spawn_yaw: float
var monoliths: Array[Vector4] = [] # x, height, z, width
var stone_boxes: Array[StoneBox] = []
var rings: Array[Vector3] = []
var ring_rotations: Array[Vector3] = []
var ring_scale: float = 1.0
var crystals: Array[Vector3] = []
var gates: Array[Vector3] = [] # x, yaw in radians, z
var chain: Array[Vector2] = []


func _init(map_id: MapId) -> void:
	id = map_id
	match id:
		MapId.CRATER_BOWL:
			_build_crater()
		MapId.SPIRAL_MESA:
			_build_mesa()
		MapId.TWIN_PEAK:
			_build_twin_peak()

	spawn *= HORIZONTAL_SCALE
	if id == MapId.CRATER_BOWL:
		spawn.y = 162.0
	for i in magnet_spawns.size():
		magnet_spawns[i] *= HORIZONTAL_SCALE
	for i in monoliths.size():
		monoliths[i] *= Vector4(HORIZONTAL_SCALE, 1.0, HORIZONTAL_SCALE, HORIZONTAL_SCALE)
	for i in gates.size():
		gates[i] = _stretch(gates[i])
	for i in chain.size():
		chain[i] *= HORIZONTAL_SCALE


func _stretch(point: Vector3) -> Vector3:
	return point * Vector3(HORIZONTAL_SCALE, 1.0, HORIZONTAL_SCALE)


func height_at(x: float, z: float) -> float:
	var radius := Vector2(x, z).length()
	match id:
		MapId.CRATER_BOWL:
			var mound := 2.8 * (1.0 - smoothstep(0.0, 34.0, radius))
			var bowl := 20.0 * smoothstep(48.0, 182.0, radius)
			return 2.1 + mound + bowl + 0.38 * sin(x * 0.042) * cos(z * 0.052)
		MapId.SPIRAL_MESA:
			var spiral := _spiral_radius(radius, atan2(z, x))
			var angle := atan2(z, x)
			var height := 0.65 * sin(x * 0.030) * sin(z * 0.035)
			for i: int in range(MESA_STEPS.size()):
				var edge: float = MESA_STEPS[i]
				# Two broad recovery ramps per shelf. Their bearings rotate between shelves.
				var ramp := pow(0.5 + 0.5 * cos(2.0 * angle + float(i) * 1.55), 4.0)
				var half_width := lerpf(7.4, 21.7, ramp)
				height += (16.0 if i == 2 else 18.0) * (1.0 - smoothstep(edge - half_width, edge + half_width, spiral))
			return height
		MapId.TWIN_PEAK:
			var basin := 12.0 + 3.0 * sin(z * 0.044 + x * 0.012) + 3.0 * cos(x * 0.036 - z * 0.009)
			var peak_distance := Vector2(absf(x) - PEAK_X, z).length()
			return lerpf(basin, 46.0, 1.0 - smoothstep(1.55, 83.7, peak_distance))
	return 0.0


func is_magnetized(x: float, z: float) -> bool:
	var radius := Vector2(x, z).length()
	match id:
		MapId.CRATER_BOWL:
			var strip := absf(x - 14.0 * sin(z * 0.030)) < 5.6 and cos(z * 0.081) > -0.20
			return strip
		MapId.SPIRAL_MESA:
			var spiral := _spiral_radius(radius, atan2(z, x))
			var angle := atan2(z, x)
			for i: int in range(MESA_STEPS.size()):
				var ramp := pow(0.5 + 0.5 * cos(2.0 * angle + float(i) * 1.55), 4.0)
				var half_width := lerpf(7.4, 21.7, ramp)
				# Padding keeps the sampled edge and its neighboring mesh triangles magnetic.
				if absf(spiral - MESA_STEPS[i]) <= half_width + 6.2:
					return true
			return absf(sin(angle + radius * 0.028)) < 0.14 and cos(radius * 0.142) > -0.15
		MapId.TWIN_PEAK:
			var strip := absf(z - 12.4 * sin(x * 0.048)) < 5.4 and cos(x * 0.142) > -0.25
			return Vector2(absf(x) - PEAK_X, z).length() <= 89.9 or strip
	return false


func _rim_fraction(angle: float) -> float:
	# Smoothly eroded gaps interrupt the outer ridge at several bearings.
	return smoothstep(-0.48, 0.37, cos(angle * 4.0 + 0.55) + 0.27 * sin(angle * 7.0))


func _spiral_radius(radius: float, angle: float) -> float:
	return radius + 12.4 * sin(angle + radius * 0.017) * smoothstep(0.0, 18.6, radius)


func _surface(x: float, z: float, offset: float) -> Vector3:
	var point := _stretch(Vector3(x, 0.0, z))
	point.y = height_at(point.x, point.z) + offset
	return point


func _build_crater() -> void:
	spawn = Vector2(0, 106)
	spawn_yaw = 0.0
	monoliths.assign([
		Vector4(-41, 15, 93, 5), Vector4(-51, 11, 89, 4), Vector4(43, 17, 96, 5),
		Vector4(55, 12, 89, 4), Vector4(-90, 16, -45, 6), Vector4(86, 19, -45, 6),
		Vector4(-34, 12, -98, 4), Vector4(55, 13, -84, 5),
	])
	magnet_spawns.assign([
		Vector2(36, 0), Vector2(-36, 0), Vector2(0, -36),
		Vector2(26, 26), Vector2(-26, 26),
		Vector2(0, 62), Vector2(-60, -34), Vector2(60, -34),
	])


func _build_mesa() -> void:
	spawn = Vector2(0, 12)
	spawn_yaw = PI
	magnet_spawns.assign([Vector2(18, -16), Vector2(-20, 20), Vector2(49, 28), Vector2(-64, -34)])
	monoliths.assign([
		Vector4(-10, 11, -4, 3), Vector4(10, 9, -5, 3), Vector4(-42, 13, 19, 4),
		Vector4(35, 11, -51, 4), Vector4(57, 10, 22, 4), Vector4(-72, 11, -24, 5),
	])
	# Aqueduct decks over the west and southeast shelves, with a missing central span.
	_add_aqueduct(Vector3(-26, 46, 3), Vector3(-61, 46, 3), true)
	_add_aqueduct(Vector3(17, 23, 53), Vector3(17, 23, 96), false)
	rings.assign([_surface(0, -5, 4.4), _stretch(Vector3(-54, 49.5, 3)), _stretch(Vector3(17, 26.5, 86))])
	ring_rotations.assign([Vector3(0, 0, 0), Vector3(0.16, PI * 0.5, 0), Vector3(-0.20, 0, 0)])
	crystals.assign([_surface(0, -13, 1.2), _stretch(Vector3(-58, 47.2, 3)), _stretch(Vector3(17, 24.2, 92))])
	gates.assign([Vector3(2, 0, 60), Vector3(-18, -0.30, 75), Vector3(46, 0.88, 63)])
	chain.assign([Vector2(2, 48), Vector2(-24, 57), Vector2(-29, 76), Vector2(1, 83)])


func _add_aqueduct(start: Vector3, end: Vector3, broken: bool) -> void:
	start = _stretch(start)
	end = _stretch(end)
	var span := end - start
	var yaw := atan2(span.x, span.z)
	for t: float in [0.16, 0.50, 0.84]:
		if broken and is_equal_approx(t, 0.50):
			continue
		var top := start.lerp(end, t)
		var length := span.length() * (0.32 if broken else 0.36)
		stone_boxes.append(StoneBox.new(top - Vector3.UP, Vector3(9.92, 2.0, length), yaw))
		var base_y := height_at(top.x, top.z) - 1.0
		var pier_height := top.y - base_y - 1.0
		if pier_height > 0.0:
			stone_boxes.append(StoneBox.new(Vector3(top.x, base_y + pier_height * 0.5, top.z), Vector3(4.65, pier_height, 5.89), yaw))
		var side := Vector3(cos(yaw), 0.0, -sin(yaw)) * 4.5
		for sign_value: float in [-1.0, 1.0]:
			var rail := top + side * sign_value + Vector3.UP * 0.42
			stone_boxes.append(StoneBox.new(rail, Vector3(0.55, 0.84, length - 0.4), yaw))


func _build_twin_peak() -> void:
	spawn = Vector2(-66, 0)
	spawn_yaw = -PI * 0.5
	magnet_spawns.assign([Vector2(-47, -11), Vector2(47, 11), Vector2(0, 28), Vector2(0, -28)])
	monoliths.assign([
		Vector4(-80, 16, -3, 5), Vector4(80, 16, 3, 5),
		Vector4(-44, 9, 25, 4), Vector4(43, 9, -26, 4),
	])
	for side: float in [-1.0, 1.0]:
		var deck_center := _stretch(Vector3(side * 76, 45.2, 7))
		stone_boxes.append(StoneBox.new(deck_center, Vector3(12.4, 2.0, 9.3), side * 0.32))
		crystals.append(deck_center + Vector3.UP * 2.2)
		rings.append(deck_center + Vector3.UP * 5.3)
	rings.append(_surface(0, 1, 8.6))
	ring_rotations.assign([Vector3(0.2, PI * 0.5, 0), Vector3(-0.2, PI * 0.5, 0), Vector3(0.33, PI * 0.5, 0.15)])
	gates.assign([Vector3(-29, PI * 0.5, 1), Vector3(0, 1.13, -8), Vector3(26, 1.77, 6)])
	# Alternating diagonals connect the lobes across the center of the figure eight.
	chain.assign([Vector2(-29, 14), Vector2(-27, -14), Vector2(28, 14), Vector2(26, -14)])
