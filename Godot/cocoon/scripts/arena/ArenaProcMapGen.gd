extends RefCounted

const NAMES := ["赤沙裂谷", "星环群岛", "双脊裂壑", "阶梯遗迹"]
# Obsidian Dusk, Starlight Indigo, Crimson Eclipse, Violet Storm.
const FOG := [Color("161425"), Color("141c38"), Color("321827"), Color("241b34")]
const SUN := [Color("c2dbff"), Color("aabfff"), Color("ffc1bd"), Color("d4bbff")]
const Mega = preload("res://scripts/arena/ArenaMegaSetpieces.gd")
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
var setpiece_sites: Array[Dictionary] = []
var relic_count := 0
var magnet_spawns: Array[Vector2] = []
var _grading_sites: Array[Vector4] = []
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
	height += 23.0 * _smooth_band(151.0, 207.0, r)
	# Grade the approaches and cut away sand that would fill the dish or tunnel.
	var world := Vector2(x, z)
	for site in _grading_sites:
		var distance_sq := world.distance_squared_to(Vector2(site.x, site.y))
		if distance_sq < site.w * site.w:
			var distance := sqrt(distance_sq)
			var floor_height := site.z
			if site.w == 43.0:
				floor_height -= 8.5 * (1.0 - smoothstep(15.0, 33.0, distance))
			height = lerpf(floor_height, height, _smooth_band(site.w - 21.0, site.w, distance))
	return height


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
	_place_setpieces(rng)
	_place_magnet_spawns()


func _place_setpieces(rng: RandomNumberGenerator) -> void:
	const KINDS := [Mega.Kind.REACTOR_RUIN, Mega.Kind.DISH_BOWL, Mega.Kind.HULL_WRECK,
		Mega.Kind.ENERGY_ARCH, Mega.Kind.VIADUCT]
	const CLEARANCE := [48.0, 51.0, 62.0, 59.0, 80.0]
	const RADIUS := 112.0
	var best_score := -INF
	var phase := 0.0
	# The fixed angular spacing keeps the silhouettes distinct. Rotate the layout
	# against each biome's basin, giving the bridge the largest clearance.
	for i in range(72):
		var candidate := _angle + i * TAU / 72.0
		var score := INF
		for j in range(KINDS.size()):
			var point := Vector2.from_angle(candidate + j * TAU / KINDS.size()) * RADIUS
			score = minf(score, point.distance_to(portal_pos) - CLEARANCE[j])
		if score > best_score:
			best_score = score
			phase = candidate

	var upgrades := UPGRADES.duplicate()
	for i in range(KINDS.size()):
		var bearing := phase + i * TAU / KINDS.size()
		var point := Vector2.from_angle(bearing) * RADIUS
		var kind: int = KINDS[i]
		var yaw := -bearing
		# Long structures run around the basin. Either end can face the spawn
		# without swinging the structure's footprint into the portal.
		if kind in [Mega.Kind.VIADUCT, Mega.Kind.HULL_WRECK, Mega.Kind.DISH_BOWL] and rng.randf() > 0.5:
			yaw += PI
		var height := _height(point)
		var grade_radius := 38.0
		var grade_height := height
		match kind:
			Mega.Kind.VIADUCT:
				grade_radius = 71.0
			Mega.Kind.HULL_WRECK:
				grade_radius = 57.0
				grade_height -= 2.3
			Mega.Kind.DISH_BOWL:
				grade_radius = 43.0
			Mega.Kind.ENERGY_ARCH:
				grade_radius = 0.0
		var site := {"kind": kind, "point": point, "yaw": yaw, "height": height}
		if kind != Mega.Kind.ENERGY_ARCH:
			site["upgrade"] = upgrades.pop_at(rng.randi_range(0, upgrades.size() - 1))
			relic_count += 1
		setpiece_sites.append(site)
		if grade_radius > 0.0:
			_grading_sites.append(Vector4(point.x, point.y, grade_height, grade_radius))

	var best_spawn_score := -INF
	var focus := Vector2.ZERO
	for i in range(KINDS.size()):
		var bearing := phase + (i + 0.5) * TAU / KINDS.size()
		var point := Vector2.from_angle(bearing) * 155.0
		var a: Vector2 = setpiece_sites[i].point
		var b: Vector2 = setpiece_sites[(i + 1) % KINDS.size()].point
		var target := (a + b) * 0.5
		var score := point.distance_to(portal_pos) * 0.25 + _height(point) - _height(target)
		if i in [2, 3]:
			score += 12.0
		if score > best_spawn_score:
			best_spawn_score = score
			spawn = point
			focus = target
	var look := spawn - focus
	spawn_yaw = atan2(look.x, look.y)


func _place_magnet_spawns() -> void:
	for radius: float in [43.0, 78.0, 115.0, 145.0]:
		for i in range(24):
			var p := Vector2.from_angle(_angle + i * TAU / 24.0 + radius * 0.035) * radius
			if magnet_spawns.size() == 12:
				return
			if p.distance_to(portal_pos) < 35.0 or p.distance_to(spawn) < 18.0 or _height(p) > 27.0:
				continue
			var spaced := true
			for site in setpiece_sites:
				if p.distance_to(site.point) < 42.0:
					spaced = false
					break
			for other in magnet_spawns:
				if p.distance_to(other) < 29.0:
					spaced = false
					break
			if spaced:
				magnet_spawns.append(p)
