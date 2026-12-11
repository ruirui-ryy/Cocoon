extends RefCounted

const NAMES := ["赤沙裂谷", "星环群岛", "双脊裂壑", "阶梯遗迹"]
const FOG := [Color("bd674d"), Color("8575b8"), Color("b59076"), Color("ad829c")]
const SUN := [Color("ffd0a1"), Color("c6d8ff"), Color("ffe2b6"), Color("ffc4a2")]
const ARC_RADIUS := 40.0
const ARC_SPAN := 0.88
const UPGRADES := [
	{"id": "cannon_dmg", "name": "动能过载", "desc": "动能炮与弹片伤害 +25%"},
	{"id": "rail_speed", "name": "磁轨超频", "desc": "磁轨助推上限 +4 m/s"},
	{"id": "shield_cap", "name": "动量护盾", "desc": "护盾上限 +30 并回满"},
	{"id": "mag_range", "name": "牵引增幅", "desc": "磁力枪射程 +18% · 拉力 +15%"},
	{"id": "sculpt_boost", "name": "塑形共鸣", "desc": "塑形磁坡高度上限 +15%"},
]

var seed_value: int
var biome: int
var spawn: Vector2
var spawn_yaw: float
var portal_pos: Vector2
var relic_sites: Array[Dictionary] = []
var hardened_arcs: Array[Dictionary] = []
var hardened_spires: Array[Dictionary] = []
var magnet_spawns: Array[Vector2] = []
var monoliths: Array[Vector4] = []
var rings: Array[Vector3] = []
var ring_rotations: Array[Vector3] = []
var _angle: float
var _phase: float
var _basin: Vector2
var _peaks: Array[Vector4] = []
var _launch_ramps: Array[Vector2] = []


func _init(map_seed: int) -> void:
	seed_value = map_seed
	biome = posmod(map_seed, NAMES.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed
	_angle = rng.randf_range(-PI, PI)
	_phase = rng.randf_range(-0.7, 0.7)
	match biome:
		1: _basin = Vector2(0.0, -36.0)
		3: _basin = Vector2(0.0, 116.0)
		_: _basin = Vector2(_bend(85.0), 85.0)
	for side: float in [-1.0, 1.0]:
		for end: float in [-1.0, 1.0]:
			var z := end * rng.randf_range(75.0, 99.0)
			var x := side * rng.randf_range(82.0, 96.0)
			if biome in [0, 2]:
				x += _bend(z)
			_peaks.append(Vector4(x, z, rng.randf_range(43.0, 53.5), rng.randf_range(62.0, 73.0)))
	for peak in _peaks:
		var center := Vector2(peak.x, peak.y)
		_launch_ramps.append(center.move_toward(Vector2.ZERO, 50.0))
	_analyze(rng)


func _bend(z: float) -> float:
	return 24.0 * sin(z * 0.019 + _phase)


func _terrace_coordinate(p: Vector2) -> float:
	var r := p.length()
	return r + 15.0 * sin(p.angle() + r * 0.026 + _phase) * _smooth_band(0.0, 47.0, r)


func height_at(x: float, z: float) -> float:
	var p := Vector2(x, z).rotated(-_angle)
	var r := p.length()
	var lane := absf(p.x - _bend(p.y))
	var height := 2.0 + 0.65 * sin(p.x * 0.042 + _phase) * cos(p.y * 0.038)
	match biome:
		0:
			height += 17.0 * smoothstep(22.0, 79.0, lane)
		1:
			height += 23.0 * smoothstep(105.0, 173.0, r)
		2:
			height += 24.0 * exp(-pow((lane - 83.0) / 39.0, 2.0))
			height += 7.0 * exp(-pow((p.y + 33.0) / 24.0, 2.0))
		3:
			var terrace := _terrace_coordinate(p)
			for edge: float in [32.0, 66.0, 103.0]:
				height += 15.0 * (1.0 - _smooth_band(edge - 28.0, edge + 28.0, terrace))
	for peak in _peaks:
		var distance := p.distance_to(Vector2(peak.x, peak.y))
		var crown := 1.0 - _smooth_band(0.0, peak.w, distance)
		height = lerpf(height, peak.z, crown)
	for ramp in _launch_ramps:
		var offset := p - ramp
		var along := offset.dot(ramp.normalized())
		var across := offset.dot(ramp.normalized().orthogonal())
		var lip := smoothstep(-35.0, 5.0, along) * (1.0 - smoothstep(5.0, 28.0, along))
		height += 3.0 * lip * (1.0 - smoothstep(7.0, 25.0, absf(across)))
	height = lerpf(2.0, height, _smooth_band(31.0, 94.0, p.distance_to(_basin)))
	return height + 23.0 * _smooth_band(151.0, 207.0, r)


func is_magnetized(x: float, z: float) -> bool:
	var p := Vector2(x, z).rotated(-_angle)
	var lane := absf(p.x - _bend(p.y))
	match biome:
		0: return lane < 13.0 or absf(lane - 53.0) < 9.0
		1: return absf(p.length() - 136.0) < 13.0 or lane < 12.0
		2: return lane < 14.0 or absf(lane - 61.0) < 10.0
		3:
			var terrace := _terrace_coordinate(p)
			return absf(terrace - 32.0) < 9.0 or absf(terrace - 66.0) < 9.0 or absf(terrace - 103.0) < 9.0
	return false


# The first two derivatives meet the flat sections continuously at each end.
static func _smooth_band(low: float, high: float, value: float) -> float:
	var t := clampf((value - low) / (high - low), 0.0, 1.0)
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


func _height(p: Vector2) -> float:
	return height_at(p.x, p.y)


func _analyze(rng: RandomNumberGenerator) -> void:
	var basin_center := _basin.rotated(_angle)
	var best_clearance := INF
	for x in range(-8, 9, 4):
		for z in range(-8, 9, 4):
			var p := basin_center + Vector2(x, z)
			var relief := 0.0
			for sample in range(16):
				relief = maxf(relief, absf(_height(p + Vector2.from_angle(sample * TAU / 16.0) * 30.0) - _height(p)))
			var score := relief + 0.02 * p.distance_to(basin_center)
			if score < best_clearance:
				best_clearance = score
				portal_pos = p
	var upgrades := UPGRADES.duplicate()
	for peak in _peaks:
		var center := Vector2(peak.x, peak.y).rotated(_angle)
		var summit := center
		for x in range(-8, 9, 4):
			for z in range(-8, 9, 4):
				var p := center + Vector2(x, z)
				if _height(p) > _height(summit):
					summit = p
		var upgrade_index := rng.randi_range(0, upgrades.size() - 1)
		relic_sites.append({"point": summit, "upgrade": upgrades.pop_at(upgrade_index)})
		# The high shoulder points back toward the main route and leaves the summit clear.
		var shoulder := summit.move_toward(Vector2.ZERO, 22.0)
		if hardened_spires.size() < 3 and shoulder.distance_to(portal_pos) > 61.0:
			hardened_spires.append({"point": shoulder, "height": rng.randf_range(17.0, 24.0)})
		var rim := summit + summit.normalized() * 16.0
		for offset: float in [-5.0, 5.0]:
			var stone := rim + summit.normalized().orthogonal() * offset
			monoliths.append(Vector4(stone.x, rng.randf_range(8.0, 17.0), stone.y, rng.randf_range(2.6, 4.0)))
	var spawn_score := INF
	for x in range(-144, 145, 6):
		for z in range(-144, 145, 6):
			var p := Vector2(x, z)
			var h := _height(p)
			if p.length() > 157.0 or p.distance_to(portal_pos) < 81.0 or h < 20.0 or h > 35.0:
				continue
			var inward := p.move_toward(Vector2.ZERO, 6.0)
			var score := absf(h - 28.0) + absf(p.length() - 128.0) * 0.09
			score += absf(_height(inward) - h + 1.5)
			for site in relic_sites:
				if p.distance_to(site.point) < 24.0:
					score += 50.0
			for spire in hardened_spires:
				if p.distance_to(spire.point) < 15.0:
					score += 50.0
			if score < spawn_score:
				spawn_score = score
				spawn = p
	spawn_yaw = atan2(spawn.x, spawn.y)
	_place_routes()


func _place_routes() -> void:
	for i in range(4):
		var z := -122.0 + i * 61.0
		var lane := Vector2(_bend(z), z).rotated(_angle)
		var side := 1.0 if i % 2 == 0 else -1.0
		var bearing := _angle + (0.0 if side > 0.0 else PI) - atan(0.456 * cos(z * 0.019 + _phase))
		if biome in [1, 3]:
			bearing = _angle + i * TAU / 4.0 + 0.4
			lane = Vector2.from_angle(bearing) * 60.0
		for turn: float in [0.0, 0.42, -0.42, 0.84, -0.84, PI]:
			var direction := bearing + turn
			if _arc_is_clear(lane, direction):
				hardened_arcs.append({"center": lane, "bearing": direction})
				break
		var a: Vector2 = relic_sites[i].point
		var b: Vector2 = relic_sites[[1, 3, 0, 2][i]].point
		var point := a.lerp(b, 0.27)
		rings.append(Vector3(point.x, maxf(_height(point) + 5.0, _height(a) - 8.0), point.y))
		ring_rotations.append(Vector3(0.0, atan2(b.x - a.x, b.y - a.y), 0.0))
	for radius: float in [43.0, 78.0, 115.0, 145.0]:
		for i in range(24):
			var p := Vector2.from_angle(_angle + i * TAU / 24.0 + radius * 0.035) * radius
			if magnet_spawns.size() == 12:
				return
			if p.distance_to(portal_pos) < 35.0 or p.distance_to(spawn) < 18.0 or _height(p) > 27.0:
				continue
			var spaced := true
			for other in magnet_spawns:
				if p.distance_to(other) < 29.0:
					spaced = false
					break
			if spaced:
				magnet_spawns.append(p)


func _arc_is_clear(center: Vector2, bearing: float) -> bool:
	for i in range(9):
		var angle := bearing + lerpf(-ARC_SPAN * 0.5, ARC_SPAN * 0.5, float(i) / 8.0)
		var p := center + Vector2.from_angle(angle) * ARC_RADIUS
		if p.distance_to(portal_pos) < 36.0 or p.distance_to(spawn) < 19.0:
			return false
		for site in relic_sites:
			if p.distance_to(site.point) < 12.0:
				return false
	return true
