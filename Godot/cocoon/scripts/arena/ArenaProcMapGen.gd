extends RefCounted

const NAMES := ["赤沙裂谷", "星环群岛", "双脊裂壑", "阶梯遗迹"]
# Obsidian Dusk, Starlight Indigo, Crimson Eclipse, Violet Storm.
const FOG := [Color("161425"), Color("141c38"), Color("321827"), Color("241b34")]
const SUN := [Color("c2dbff"), Color("aabfff"), Color("ffc1bd"), Color("d4bbff")]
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
var core_sites: Array[Dictionary] = []
var extraction_candidates: Array[Vector2] = []
var canyon_pillars: Array[Dictionary] = []
var relic_count := 0
var magnet_spawns: Array[Vector2] = []

var _angle: float
var _mesa: Vector2
var _mesa_radius: float
var _mesa_top: float
var _mesa_cliff: float
var _ledge_top: float
var _ledge_radius: float
var _ledge: Vector2
var _canyon_axis := Vector2.from_angle(TAU / 3.0)
var _canyon_side := _canyon_axis.orthogonal()
var _island: Vector2
var _island_top: float
var _canyon_floor: float
var _near_lip: float
var _far_lip: float
var _runway_top: float
var _pillar_offsets: Array[Vector2] = []
var _sink_axis := Vector2.from_angle(2.0 * TAU / 3.0)
var _sinkhole: Vector2
var _sink_radius: float
var _sink_rim: float
var _sink_floor: float
var _spawn_local: Vector2
var _gorge_axis := Vector2.from_angle(-TAU / 6.0)


func _init(map_seed: int) -> void:
	seed_value = map_seed
	biome = posmod(map_seed, NAMES.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed
	_angle = rng.randf_range(-PI, PI)
	_mesa = Vector2(rng.randf_range(142.0, 152.0), 0.0)
	_mesa_radius = rng.randf_range(28.0, 32.0)
	_mesa_top = rng.randf_range(38.0, 44.0)
	_mesa_cliff = rng.randf_range(11.0, 14.0)
	_ledge_top = rng.randf_range(19.0, 22.0)
	_ledge_radius = rng.randf_range(16.0, 18.0)
	_ledge = _mesa - Vector2(41.0, 0.0)
	_island = _canyon_axis * rng.randf_range(155.0, 165.0)
	_island_top = rng.randf_range(14.0, 18.0)
	_canyon_floor = rng.randf_range(-21.0, -18.0)
	_far_lip = _island.length() - 31.0
	_near_lip = _far_lip - rng.randf_range(52.0, 62.0)
	_runway_top = rng.randf_range(12.0, 15.0)
	_sinkhole = _sink_axis * rng.randf_range(140.0, 150.0)
	_sink_radius = rng.randf_range(60.0, 66.0)
	_sink_rim = rng.randf_range(6.5, 8.0)
	_sink_floor = rng.randf_range(-12.5, -11.0)

	_spawn_local = Vector2.from_angle(-TAU / 6.0) * 46.0
	spawn = _spawn_local.rotated(_angle)
	spawn_yaw = atan2(spawn.x, spawn.y)
	_add_core(&"mesa", "阶梯台地", _mesa, Color("ffc65a"), rng)
	_add_core(&"canyon", "孤立高台", _island, Color("39eaff"), rng)
	_add_core(&"sinkhole", "深陷陨坑", _sinkhole, Color("de76ff"), rng)
	relic_count = core_sites.size()
	for i in range(12):
		extraction_candidates.append(Vector2.from_angle(_angle + i * TAU / 12.0) * 225.0)
	portal_pos = extraction_candidates[0]

	var gap_center := (_near_lip + _far_lip) * 0.5
	for side: float in [-1.0, 1.0]:
		var offset := Vector2(gap_center + side * 9.0, side * 10.0)
		_pillar_offsets.append(offset)
		var point := _canyon_axis * offset.x + _canyon_side * offset.y
		canyon_pillars.append({"pos": point.rotated(_angle), "radius": 3.8, "top_y": rng.randf_range(-2.0, 4.0)})

	var pads: Array[Vector2] = [
		Vector2(56, 0), _ledge - Vector2(22, 0), _mesa + Vector2(0, 17),
		_canyon_axis * 44.0, _canyon_axis * (_near_lip - 5.0), _island + _canyon_side * 15.0,
		_sink_axis * 60.0, _sinkhole - _sink_axis * 56.0, _sinkhole + Vector2(11, 0),
		_gorge_axis * 196.0, -_sink_axis * 196.0, -Vector2.RIGHT * 196.0,
	]
	for point in pads:
		magnet_spawns.append(point.rotated(_angle))


func _add_core(kind: StringName, site_name: String, center: Vector2, color: Color, rng: RandomNumberGenerator) -> void:
	var sentinels: Array[Vector2] = []
	var bearing := rng.randf_range(0.0, TAU)
	for i in range(2):
		sentinels.append((center + Vector2.from_angle(bearing + i * PI) * 16.0).rotated(_angle))
	core_sites.append({
		"kind": kind, "name": site_name, "pos": center.rotated(_angle), "color": color,
		"upgrade": UPGRADES[rng.randi_range(0, UPGRADES.size() - 1)], "sentinel_positions": sentinels,
	})


func _ring_radius(gorge_side: float, gorge_along: float) -> float:
	# Bend the ring route between the mesa and sinkhole.
	return 195.0 + sin(gorge_side * 0.045) * 9.0 * smoothstep(95.0, 170.0, gorge_along)


func height_at(x: float, z: float) -> float:
	var p := Vector2(x, z).rotated(-_angle)
	var r := p.length()
	var gorge_along := p.dot(_gorge_axis)
	var ring_distance := absf(r - _ring_radius(p.dot(_gorge_axis.orthogonal()), gorge_along))
	var height := 4.0 + 0.65 * sin(p.x * 0.041) * cos(p.y * 0.038) * smoothstep(40.0, 65.0, r)
	height += 4.0 * (1.0 - smoothstep(4.0, 20.0, ring_distance))
	var gorge := smoothstep(110.0, 174.0, gorge_along)
	height += gorge * 7.0 * smoothstep(6.0, 16.0, ring_distance) * (1.0 - smoothstep(16.0, 31.0, ring_distance))
	height += 28.0 * smoothstep(205.0, 238.0, r)
	height += 10.0 * (1.0 - smoothstep(0.0, 22.0, p.distance_to(_spawn_local)))

	var ledge := 1.0 - smoothstep(_ledge_radius - 4.0, _ledge_radius + 7.0, p.distance_to(_ledge))
	var ledge_height := lerpf(height, maxf(height, _ledge_top), ledge)
	var mesa := 1.0 - smoothstep(_mesa_radius, _mesa_radius + _mesa_cliff, p.distance_to(_mesa))
	height = maxf(ledge_height, lerpf(height, _mesa_top, mesa))

	var along := p.dot(_canyon_axis)
	if along > 0.0:
		var side := p.dot(_canyon_side)
		var across := absf(side)
		var runway := (1.0 - smoothstep(13.0, 23.0, across)) * (1.0 - smoothstep(_near_lip + 1.0, _near_lip + 12.0, along))
		height += (_runway_top - 4.0) * smoothstep(27.0, _near_lip, along) * runway
		var island := 1.0 - smoothstep(26.0, 36.0, p.distance_to(_island))
		height = lerpf(height, _island_top, island)
		var chasm := smoothstep(_near_lip, _near_lip + 10.0, along) * (1.0 - smoothstep(_far_lip - 10.0, _far_lip, along))
		var cut := chasm * (1.0 - smoothstep(32.0, 66.0, across))
		height = lerpf(height, _canyon_floor, cut)
		if cut > 0.0:
			for offset in _pillar_offsets:
				var distance := offset.distance_to(Vector2(along, side))
				height += 11.0 * (1.0 - smoothstep(3.0, 12.0, distance)) * cut

	var sink_distance := p.distance_to(_sinkhole)
	if sink_distance < _sink_radius + 15.0:
		var u := clampf((sink_distance - 16.0) / (_sink_radius - 18.0), 0.0, 1.0)
		# Continuous skate-bowl half-pipe: smooth ~18-20m relief with a 55-60 deg non-walkable coping lip
		# so a single 28 m/s sculpted launch ramp cleanly clears the top.
		var wall := 0.22 * u + 0.78 * pow(u, 4.8)
		var crater := lerpf(_sink_floor, _sink_rim, wall)
		height = lerpf(crater, height, smoothstep(_sink_radius, _sink_radius + 15.0, sink_distance))
	return height


func is_magnetized(x: float, z: float) -> bool:
	var p := Vector2(x, z).rotated(-_angle)
	var sink_distance := p.distance_to(_sinkhole)
	if sink_distance < _sink_radius:
		return sink_distance >= 24.0 and sink_distance <= 50.0
	if p.distance_squared_to(_mesa) < 18.0 * 18.0:
		return true
	var r := p.length()
	if absf(r - _ring_radius(p.dot(_gorge_axis.orthogonal()), p.dot(_gorge_axis))) < 11.0:
		return true
	var along := p.dot(_canyon_axis)
	if along > 0.0 and absf(p.dot(_canyon_side)) < 10.0:
		return along <= _near_lip or along >= _far_lip
	return (p.x >= 0.0 and absf(p.y) < 12.0 and p.x < _mesa.x - 31.0
		or p.dot(_sink_axis) > 0.0 and absf(p.cross(_sink_axis)) < 12.0)
