class_name ArenaShrapnelBurst
extends Node3D

## Iron-sand shotgun burst. A destroyed magnet block (or unstable wall) is turned
## into a fan of fast shards simulated with short raycasts, not rigid bodies.
##
const GRAVITY: float = 5.5
const MAX_MISS_DISTANCE: float = 70.0
const SHARD_ROLL_SPEED: float = 26.0

signal manual_hit(collider: Object, point: Vector3, distance: float)

const MANUAL_PELLETS := 12
const MANUAL_SPREAD_DEG := 5.0
const MANUAL_MAX_RANGE := 30.0
const MANUAL_LIFETIME := 0.56

var hit_sound: SoundManager
var _manual := false
var _manual_visuals := true
var _player: Player
var _terrain: SandTerrain
var _ricochet_fx_cd := 0.0
var _pellets: Array[Dictionary] = []
var _shard_mesh: SphereMesh
var _shard_material: StandardMaterial3D
static var _radial_tex: GradientTexture2D
var _core_im := ImmediateMesh.new()
var _smoke_im := ImmediateMesh.new()
var _core_mesh: MeshInstance3D
var _smoke_mesh: MeshInstance3D
var _fading_trails: Array[Dictionary] = []
var _enemy_hit_accum: Dictionary = {}
var _total_enemy_hits := 0
var _flash_light: OmniLight3D
var _light_life: float = 0.18
var _absorbed: float = 0.0
var _powered: bool = false
var _damage_scale: float = 1.0


static func burst(
	parent: Node,
	terrain: SandTerrain,
	origin: Vector3,
	forward: Vector3,
	aim_point: Vector3,
	volume: float,
	radius: float,
	absorbed: float,
	powered: bool,
	charge: float,
	player: Player,
	bonus_pellets: int = 0
) -> ArenaShrapnelBurst:
	if parent == null or not is_instance_valid(parent):
		return null
	var shot: ArenaShrapnelBurst = ArenaShrapnelBurst.new()
	shot.name = "ShrapnelBurst"
	shot._player = player
	shot._terrain = terrain
	parent.add_child(shot)
	if is_instance_valid(terrain) and terrain.is_within_bounds(origin):
		origin.y = maxf(origin.y, terrain.get_height_at_world_pos(origin) + ArenaPhysicsConfig.shrapnel_origin_min_clearance)
	shot.global_position = origin
	shot._setup(forward, aim_point, volume, radius, absorbed, powered, charge, bonus_pellets)
	return shot


static func aimed_burst(parent: Node, terrain: SandTerrain, origin: Vector3, forward: Vector3,
		charge: float, player: Player) -> ArenaShrapnelBurst:
	var shot := ArenaShrapnelBurst.new()
	shot.name = "AimedShrapnel"
	shot._manual = true
	shot._manual_visuals = DisplayServer.get_name() != "headless"
	shot._player = player
	shot._terrain = terrain
	parent.add_child(shot)
	shot.global_position = origin
	shot._setup(forward, origin, 0.0, 0.0, 0.0, false, charge, 0)
	return shot


func manual_step(delta: float) -> void:
	_physics_process(delta)


func _setup(forward: Vector3, _aim_point: Vector3, volume: float, _radius: float, absorbed: float, powered: bool, charge: float, bonus_pellets: int) -> void:
	_absorbed = clampf(absorbed, 0.0, 1.0)
	_powered = powered
	_damage_scale = 1.0 + clampf(charge, 0.0, 1.0) * 0.35
	if is_instance_valid(_player):
		_damage_scale *= _player.equipment_loadout.get_stat_mult("cannon_damage_mult")

	var volume_norm: float = clampf(volume / 3.2, 0.0, 1.0)
	var count: int = int(round(lerpf(
		float(ArenaPhysicsConfig.shrapnel_min_pellets),
		float(ArenaPhysicsConfig.shrapnel_max_pellets),
		volume_norm
	)))
	count += int(round(clampf(charge, 0.0, 1.0) * 2.0))
	count += bonus_pellets
	count = MANUAL_PELLETS if _manual else clampi(count, 5, 18)
	if _manual_visuals:
		_build_shard_visuals()
	_seed_pellets(forward, count, charge)
	if not _manual_visuals:
		return
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(0.80, 0.92, 1.0).lerp(_pellet_color(), 0.45)
	_flash_light.light_energy = 4.2
	_flash_light.omni_range = 4.5
	add_child(_flash_light)
	_flash_light.global_position = global_position + forward * 0.4


func _build_shard_visuals() -> void:
	# Warhead: a faceted lump of iron sand. It reads as a torn-off piece of the
	# magnet wall it came from instead of a generic glowing cube.
	_shard_mesh = SphereMesh.new()
	_shard_mesh.radial_segments = 6
	_shard_mesh.rings = 3
	_shard_mesh.radius = 0.115
	_shard_mesh.height = 0.23

	_shard_material = StandardMaterial3D.new()
	_shard_material.albedo_color = Color(0.20, 0.16, 0.13)
	_shard_material.metallic = 0.45
	_shard_material.roughness = 0.55
	_shard_material.emission_enabled = true
	_shard_material.emission = _pellet_color()
	_shard_material.emission_energy_multiplier = 5.2

	_core_mesh = _make_trail_mesh(_core_im, false)
	_smoke_mesh = _make_trail_mesh(_smoke_im, true)


func _seed_pellets(forward: Vector3, count: int, charge: float) -> void:
	var origin := global_position
	var targets: Array[Node3D] = []
	if not _manual:
		targets = _find_lock_targets(origin)
	var target_count := mini(targets.size(), 6)
	var radial_phase := randf() * TAU
	var speed: float = ArenaPhysicsConfig.shrapnel_speed * (1.0 + ArenaPhysicsConfig.shrapnel_charge_speed_bonus * clampf(charge, 0.0, 1.0))
	if _manual:
		speed = lerpf(58.0, 72.0, clampf(charge, 0.0, 1.0))
	var spread: float = deg_to_rad(ArenaPhysicsConfig.shrapnel_spread_deg)
	for i: int in range(count):
		var target: Node3D = null
		var angle := radial_phase + TAU * float(i) / float(count)
		var dir := Vector3(cos(angle), 0.22, sin(angle)).normalized()
		if _manual:
			dir = _manual_direction(forward, i)
		elif target_count > 0:
			target = targets[i % target_count]
			var to_target := target.global_position + _enemy_aim_offset(target) - origin
			if not to_target.is_zero_approx():
				dir = _spread_direction(to_target.normalized(), spread * 0.5)
		var shard: MeshInstance3D
		if _manual_visuals:
			shard = MeshInstance3D.new()
			shard.mesh = _shard_mesh
			shard.material_override = _shard_material
			shard.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(shard)
			shard.global_position = global_position
		var points: Array[Vector3] = [global_position]
		var pellet := {
			"pos": global_position,
			"vel": dir * speed * (1.0 if _manual else randf_range(0.86, 1.14)),
			"node": shard,
			"traveled": 0.0,
			"bounces": 0,
			"init_dir": dir,
			"target": target,
			"points": points,
			"roll": randf() * TAU,
			"life": MANUAL_LIFETIME if _manual else ArenaPhysicsConfig.shrapnel_pellet_lifetime * randf_range(0.85, 1.15),
		}
		_pellets.append(pellet)
		_place_tracer(pellet)


static func _manual_direction(forward: Vector3, index: int) -> Vector3:
	# A centered pellet plus an evenly spaced disk makes the pattern repeatable.
	var right := forward.cross(Vector3.UP)
	if right.length_squared() < 0.001:
		right = forward.cross(Vector3.RIGHT)
	right = right.normalized()
	var up := right.cross(forward).normalized()
	var angle := float(index) * (PI * (3.0 - sqrt(5.0)))
	var radius := sqrt(float(index) / float(MANUAL_PELLETS - 1)) * tan(deg_to_rad(MANUAL_SPREAD_DEG))
	return (forward + (right * cos(angle) + up * sin(angle)) * radius).normalized()


func _pellet_color() -> Color:
	if _is_hot():
		return Color(1.0, 0.44, 0.12)
	if _powered:
		return Color(0.42, 0.95, 1.0)
	return Color(1.0, 0.95, 0.84)


func _is_hot() -> bool:
	return _absorbed >= 0.25


func _spread_direction(forward: Vector3, spread_rad: float) -> Vector3:
	var right: Vector3 = forward.cross(Vector3.UP)
	if right.length_squared() < 0.001:
		right = forward.cross(Vector3.RIGHT)
	right = right.normalized()
	var up: Vector3 = right.cross(forward).normalized()
	var angle: float = randf() * TAU
	var radius: float = sqrt(randf()) * spread_rad
	return (forward + right * sin(angle) * radius + up * cos(angle) * radius).normalized()


func _has_mirror_perpetual() -> bool:
	return is_instance_valid(_player) and _player.get_equipment_loadout().has_modifier(&"mod_mirror_perpetual")


func _find_lock_targets(origin: Vector3) -> Array[Node3D]:
	var targets: Array[Node3D] = []
	var range_squared := (ArenaPhysicsConfig.shrapnel_lock_range * (1.4 if _has_mirror_perpetual() else 1.0)) ** 2
	for candidate in get_tree().get_nodes_in_group("arena_enemies"):
		var enemy := candidate as Node3D
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or enemy.get("_dead") == true:
			continue
		if origin.distance_squared_to(enemy.global_position) <= range_squared:
			targets.append(enemy)
	targets.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return origin.distance_squared_to(a.global_position) < origin.distance_squared_to(b.global_position)
	)
	return targets


func _enemy_aim_offset(enemy: Node3D) -> Vector3:
	return Vector3.UP * (0.38 if enemy is ArenaFodder else 0.5)


func _find_homing_target(pos: Vector3, vel_dir: Vector3, init_dir: Vector3) -> Node3D:
	var cone := cos(deg_to_rad(ArenaPhysicsConfig.shrapnel_homing_cone_deg))
	var limit := cos(deg_to_rad(ArenaPhysicsConfig.shrapnel_homing_max_angle_deg))
	var best: Node3D
	var best_score := -INF
	for candidate in get_tree().get_nodes_in_group("arena_enemies"):
		var enemy := candidate as Node3D
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or enemy.get("_dead") == true:
			continue
		var offset := enemy.global_position + _enemy_aim_offset(enemy) - pos
		var dist := offset.length()
		if dist < 0.4 or dist > ArenaPhysicsConfig.shrapnel_homing_range:
			continue
		var to_enemy := offset / dist
		var alignment := vel_dir.dot(to_enemy)
		if alignment < cone or init_dir.dot(to_enemy) < limit:
			continue
		var score := alignment * 1.8 - dist * 0.025
		if score > best_score:
			best_score = score
			best = enemy
	return best


func _turn_toward(dir: Vector3, target_dir: Vector3, limit: float) -> Vector3:
	var angle := dir.angle_to(target_dir)
	if angle <= limit:
		return target_dir
	return dir.slerp(target_dir, limit / angle).normalized()


func _place_tracer(pellet: Dictionary) -> void:
	var root := pellet["node"] as Node3D
	if root == null or not is_instance_valid(root):
		return
	var vel: Vector3 = pellet["vel"]
	var speed: float = vel.length()
	if speed < 0.01:
		root.global_position = pellet["pos"]
		return
	var dir: Vector3 = vel / speed
	root.global_position = pellet["pos"]
	var up := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.999 else Vector3.UP
	root.look_at(root.global_position + dir, up)
	root.rotate_object_local(Vector3.BACK, float(pellet["roll"]))
	root.scale = Vector3(1.0, 1.0, 1.85)


func _make_trail_mesh(im: ImmediateMesh, smoke: bool) -> MeshInstance3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if smoke:
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	else:
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.emission_enabled = true
		mat.emission = _pellet_color()
		mat.emission_energy_multiplier = 4.2
		mat.render_priority = 1
	var mi := MeshInstance3D.new()
	mi.mesh = im
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _trim_polyline(pts: Array[Vector3], max_len: float) -> Array[Vector3]:
	var result: Array[Vector3] = []
	if pts.is_empty():
		return result
	result.append(pts.back())
	for i in range(pts.size() - 2, -1, -1):
		var head: Vector3 = result.back()
		var length := head.distance_to(pts[i])
		if length <= 0.001:
			continue
		if length >= max_len:
			if max_len > 0.001:
				result.append(head.lerp(pts[i], max_len / length))
			break
		result.append(pts[i])
		max_len -= length
	result.reverse()
	return result


func _trail_points(pellet: Dictionary, head: Vector3) -> Array[Vector3]:
	var pts: Array[Vector3] = pellet.points.duplicate()
	pts.append(head)
	var vel: Vector3 = pellet.vel
	var length := maxf(ArenaPhysicsConfig.shrapnel_trail_max_length, 0.5) if ArenaPhysicsConfig.shrapnel_persistent_trails else clampf(vel.length() * 0.075, 1.15, 2.6)
	return _trim_polyline(pts, length)


func _arc_length(pts: Array[Vector3]) -> float:
	var length := 0.0
	for i in range(1, pts.size()):
		length += pts[i].distance_to(pts[i - 1])
	return length


func _rebuild_trails() -> void:
	_core_im.clear_surfaces()
	_smoke_im.clear_surfaces()
	var cam := get_viewport().get_camera_3d()
	var started := false
	for pellet: Dictionary in _pellets:
		started = _draw_chain(_trail_points(pellet, pellet.pos), 1.0, 1.0, cam, started)
	for trail: Dictionary in _fading_trails:
		var t := clampf(trail.age / trail.duration, 0.0, 1.0)
		var pts := _trim_polyline(trail.points, trail.length * (1.0 - t * 0.45))
		started = _draw_chain(pts, pow(1.0 - t, 1.4), lerpf(1.0, 0.25, t), cam, started)
	if started:
		_core_im.surface_end()
		if ArenaPhysicsConfig.shrapnel_dark_smoke_layer:
			_smoke_im.surface_end()


func _draw_chain(pts: Array[Vector3], alpha: float, width: float, cam: Camera3D, started: bool) -> bool:
	var length := _arc_length(pts)
	if length <= 0.001:
		return started
	var smoke := ArenaPhysicsConfig.shrapnel_dark_smoke_layer
	if not started:
		_core_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		if smoke:
			_smoke_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var along := 0.0
	var prev_t := 0.0
	var prev_core := Vector3.ZERO
	var prev_smoke := Vector3.ZERO
	for i in pts.size():
		var pos := pts[i]
		if i > 0:
			along += pos.distance_to(pts[i - 1])
		var t := clampf(along / length, 0.0, 1.0)
		var tangent := pts[maxi(0, i - 1)].direction_to(pts[mini(i + 1, pts.size() - 1)])
		var view := cam.global_position.direction_to(pos) if cam != null else Vector3.UP
		var side := tangent.cross(view)
		if side.length_squared() < 0.0001:
			side = tangent.cross(Vector3.RIGHT if absf(tangent.y) > 0.9 else Vector3.UP)
		side = side.normalized() * width
		var dist := cam.global_position.distance_to(pos) if cam != null else 10.0
		var core_side := side * lerpf(0.005, maxf(0.026, dist * 0.0024), t)
		var smoke_side := side * lerpf(0.022, maxf(0.082, dist * 0.0062), t)
		if i > 0:
			_add_ribbon(_core_im, pos, pts[i - 1], core_side, prev_core, Color(_pellet_color(), 0.95 * alpha), prev_t, t)
			if smoke:
				_add_ribbon(_smoke_im, pos, pts[i - 1], smoke_side, prev_smoke, Color(0.07, 0.06, 0.06, 0.65 * alpha), prev_t, t)
		prev_t = t
		prev_core = core_side
		prev_smoke = smoke_side
	return true


func _add_ribbon(im: ImmediateMesh, head: Vector3, tail: Vector3, head_side: Vector3, tail_side: Vector3, color: Color, tail_t: float, head_t: float) -> void:
	var tl := to_local(tail - tail_side)
	var tr := to_local(tail + tail_side)
	var hl := to_local(head - head_side)
	var hr := to_local(head + head_side)
	for i: int in range(6):
		var is_tail := i == 0 or i == 1 or i == 3
		im.surface_set_color(Color(color, color.a * (tail_t if is_tail else head_t)))
		match i:
			0, 3: im.surface_add_vertex(tl)
			1: im.surface_add_vertex(tr)
			2, 4: im.surface_add_vertex(hr)
			5: im.surface_add_vertex(hl)


func _physics_process(delta: float) -> void:
	_ricochet_fx_cd = maxf(_ricochet_fx_cd - delta, 0.0)
	if _flash_light != null:
		_light_life -= delta
		_flash_light.light_energy = maxf(0.0, 4.2 * (_light_life / 0.18))
		if _light_life <= 0.0:
			_flash_light.queue_free()
			_flash_light = null

	for i: int in range(_fading_trails.size() - 1, -1, -1):
		var trail := _fading_trails[i]
		trail.age += delta
		if trail.age >= trail.duration or not ArenaPhysicsConfig.shrapnel_persistent_trails:
			_fading_trails.remove_at(i)

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var alive: Array[Dictionary] = []
	for pellet: Dictionary in _pellets:
		var pos: Vector3 = pellet["pos"]
		var vel: Vector3 = pellet["vel"]
		vel.y -= GRAVITY * delta
		var mask := 1 | 2 | 8
		if _manual:
			mask |= 4
		elif pellet.bounces == 0 and float(pellet.traveled) < ArenaPhysicsConfig.shrapnel_muzzle_ignore_dist:
			mask &= ~1
		if not _manual and ArenaPhysicsConfig.shrapnel_homing_enabled:
			var init_dir: Vector3 = pellet.init_dir
			var target: Node3D = pellet.target if is_instance_valid(pellet.target) else null
			var locked: bool = is_instance_valid(target) and not target.is_queued_for_deletion() and target.get("_dead") != true
			if not locked:
				target = _find_homing_target(pos, vel.normalized(), init_dir)
			if is_instance_valid(target):
				var desired := pos.direction_to(target.global_position + _enemy_aim_offset(target))
				if not desired.is_zero_approx():
					var turn_rate := deg_to_rad(ArenaPhysicsConfig.shrapnel_homing_turn_deg_per_sec)
					var steered := _turn_toward(vel.normalized(), desired, turn_rate * delta)
					if not locked:
						steered = _turn_toward(init_dir, steered, deg_to_rad(ArenaPhysicsConfig.shrapnel_homing_max_angle_deg))
					vel = steered * vel.length()
		var travel: Vector3 = vel * delta
		if _manual:
			travel = travel.limit_length(maxf(0.0, MANUAL_MAX_RANGE - float(pellet.traveled)))
		var to: Vector3 = pos + travel
		pellet["vel"] = vel

		var exclude: Array[RID] = []
		if _player != null and is_instance_valid(_player):
			exclude.append(_player.get_rid())
		var query := PhysicsRayQueryParameters3D.create(pos, to, mask, exclude)
		query.collide_with_areas = false
		var hit: Dictionary = space.intersect_ray(query)
		var end_pos: Vector3 = hit.get("position", pos) if not hit.is_empty() else to
		pellet.traveled += pos.distance_to(end_pos)
		var pts: Array[Vector3] = pellet.points
		if end_pos.distance_to(pts.back()) >= 0.75:
			pts.append(end_pos)
		if not hit.is_empty():
			if _try_ricochet(pellet, hit, vel):
				alive.append(pellet)
				continue
			if _manual:
				manual_hit.emit(hit.get("collider"), end_pos, pellet.traveled)
				if _manual_visuals:
					_spawn_impact_flash(end_pos, vel.normalized(), (int(hit.collider.collision_layer) & 12) != 0)
			else:
				_impact(hit, vel.normalized(), int(pellet.bounces))
			_free_pellet(pellet, end_pos)
			continue

		pellet["pos"] = to
		pellet["roll"] = float(pellet["roll"]) + SHARD_ROLL_SPEED * delta
		_place_tracer(pellet)
		if float(pellet.traveled) >= (MANUAL_MAX_RANGE if _manual else MAX_MISS_DISTANCE):
			pellet["life"] = 0.0
		pellet["life"] = float(pellet["life"]) - delta
		if float(pellet["life"]) <= 0.0:
			_free_pellet(pellet, end_pos)
			continue
		alive.append(pellet)
	_pellets = alive
	for id: int in _enemy_hit_accum.keys():
		var entry: Dictionary = _enemy_hit_accum[id]
		entry.timer -= delta
		if entry.timer <= 0.0 or _pellets.is_empty():
			_flush_damage(id)
	if _manual_visuals:
		_rebuild_trails()
	if _pellets.is_empty() and _fading_trails.is_empty() and _enemy_hit_accum.is_empty() and _flash_light == null:
		queue_free()


func _try_ricochet(pellet: Dictionary, hit: Dictionary, vel: Vector3) -> bool:
	var collider: Object = hit.get("collider")
	if not is_instance_valid(_terrain) or (collider != _terrain and not collider is SandTerrain.SculptedMagnetBody):
		return false
	var contact: Vector3 = hit.position
	var state := _terrain.get_build_magnet_state(contact, collider)
	var mirror := _has_mirror_perpetual()
	var bounce_limit := (1 if _manual else ArenaPhysicsConfig.shrapnel_max_bounces) + (2 if mirror else 0)
	if int(pellet.bounces) >= bounce_limit or state != 1:
		return false
	var normal: Vector3 = hit.normal
	var origin := contact + normal * 0.28
	var targets: Array[Node3D] = []
	if not _manual:
		targets = _find_lock_targets(origin)
	var target: Node3D = targets.front() if not targets.is_empty() else null
	for candidate: Node3D in targets:
		if (candidate.global_position - origin).dot(normal) > -0.15:
			target = candidate
			break
	var reflected := vel.bounce(normal)
	var aim_at := target.global_position + _enemy_aim_offset(target) if is_instance_valid(target) else Vector3.INF
	if not _manual:
		var boss := get_tree().get_first_node_in_group("arena_boss")
		if is_instance_valid(boss) and not boss.is_queued_for_deletion():
			var core: Vector3 = boss.get_ricochet_target()
			var offset := core - origin
			if offset.dot(normal) > 0.15 and offset.length() <= ArenaPhysicsConfig.shrapnel_lock_range and offset.length_squared() < origin.distance_squared_to(aim_at):
				aim_at = core
	if aim_at.is_finite():
		var aim := origin.direction_to(aim_at)
		if not aim.is_zero_approx():
			reflected = _spread_direction(aim, deg_to_rad(ArenaPhysicsConfig.shrapnel_spread_deg) * 0.5) * vel.length() * 1.05
	pellet.bounces += 1
	if _manual:
		reflected *= 0.72
	else:
		pellet.traveled = 0.0
		pellet.life = ArenaPhysicsConfig.shrapnel_pellet_lifetime * 0.9
	if mirror:
		pellet.life = MANUAL_LIFETIME if _manual else ArenaPhysicsConfig.shrapnel_pellet_lifetime
	pellet.init_dir = reflected.normalized()
	pellet.target = target
	pellet.pos = origin
	pellet.vel = reflected
	var points: Array[Vector3] = pellet.points
	if not points.back().is_equal_approx(contact):
		points.append(contact)
	_place_tracer(pellet)
	if _manual_visuals and _ricochet_fx_cd <= 0.0:
		_ricochet_fx_cd = 0.065
		var gold := Color(1.0, 0.66, 0.23)
		ArenaVFX.spawn_shockwave_ring(_effect_host(), contact, 1.1, gold, 0.22, normal)
		ArenaVFX.spawn_enemy_hit_sparks(_effect_host(), contact, normal, gold, 7)
		if is_instance_valid(hit_sound):
			hit_sound.play_harden_ricochet()
	return true


func _free_pellet(pellet: Dictionary, end_pos: Vector3) -> void:
	if _manual_visuals and ArenaPhysicsConfig.shrapnel_persistent_trails:
		var pts := _trail_points(pellet, end_pos)
		_fading_trails.append({"points": pts, "length": _arc_length(pts), "age": 0.0,
			"duration": maxf(ArenaPhysicsConfig.shrapnel_trail_fade_time, 0.05)})
	var node := pellet["node"] as Node3D
	if node != null and is_instance_valid(node):
		node.queue_free()


func _impact(hit: Dictionary, dir: Vector3, bounce_count: int) -> void:
	var boss: Object = hit.get("collider")
	if is_instance_valid(boss) and boss.has_method("take_shrapnel_hit"):
		boss.take_shrapnel_hit(hit.position, ArenaPhysicsConfig.shrapnel_pellet_damage * _damage_scale, bounce_count)
		_total_enemy_hits += 1
		if _total_enemy_hits == 1 or boss.is_queued_for_deletion():
			_confirm_hit(false, boss.is_queued_for_deletion())
		return
	var collider: Object = hit.get("collider")
	var point: Vector3 = hit.get("position", global_position)
	var hit_enemy := false
	if collider is Node3D:
		var node := collider as Node3D
		if node.is_in_group("arena_enemies") and node.has_method("take_damage") and node.get("_dead") != true:
			var response: float = 1.0
			if node.has_method("get_magnetic_response"):
				response = float(node.call("get_magnetic_response"))
			var vuln := float(node.call("get_impact_vulnerability")) if node.has_method("get_impact_vulnerability") else 1.0
			var dmg: float = ArenaPhysicsConfig.shrapnel_pellet_damage * _damage_scale * vuln
			var dmg_type: int = ArenaVFX.DamageType.EXPLOSIVE if _is_hot() else ArenaVFX.DamageType.PHYSICAL
			if _powered:
				dmg_type = ArenaVFX.DamageType.ELECTRIC
			hit_enemy = true
			var armored := node.has_method("is_armor_intact") and bool(node.call("is_armor_intact"))
			node.call("take_damage", dmg, "铁砂霰弹", dir * 2.2, false, dmg_type, false)
			var killed: bool = node.get("_dead") == true
			var id := node.get_instance_id()
			var entry: Dictionary = _enemy_hit_accum.get(id, {"total_dmg": 0.0, "hits": 0, "killed": false})
			entry.total_dmg = float(entry.total_dmg) + dmg
			entry.hits = int(entry.hits) + 1
			entry.pos = node.global_position if is_instance_valid(node) else point
			entry.dmg_type = dmg_type
			entry.killed = bool(entry.killed) or killed
			entry.timer = 0.055
			_enemy_hit_accum[id] = entry
			_total_enemy_hits += 1
			var cyan := Color(0.55, 0.92, 1.0)
			ArenaVFX.flash_hit_node(node, cyan if armored else Color(1.0, 0.96, 0.88), 0.08)
			ArenaVFX.spawn_enemy_hit_sparks(_effect_host(), point, -dir + Vector3.UP * 0.25, cyan if armored else _pellet_color(), 7)
			_confirm_hit(armored, killed)
			if killed:
				_flush_damage(id)
			if node.has_method("apply_magnetic_impulse"):
				node.call("apply_magnetic_impulse", dir * ArenaPhysicsConfig.shrapnel_pellet_impulse * response, &"push")
			if node.has_method("mark_physics_impact_active"):
				node.call("mark_physics_impact_active", 2.4)

	_spawn_impact_flash(point, dir, hit_enemy)


func _flush_damage(id: int) -> void:
	var entry: Dictionary = _enemy_hit_accum[id]
	ArenaVFX.spawn_damage_number(_effect_host(), Vector3(entry.pos) + Vector3.UP * 1.45, float(entry.total_dmg), int(entry.dmg_type), float(entry.total_dmg) >= 40.0 or bool(entry.killed))
	_enemy_hit_accum.erase(id)


func _effect_host() -> Node:
	return get_parent() if is_instance_valid(get_parent()) else self


func _confirm_hit(armored: bool, killed: bool) -> void:
	if not is_instance_valid(_player):
		return
	var strength := clampf(0.85 + float(_total_enemy_hits) * 0.14, 0.9, 1.8)
	if _player.has_method("notify_hitmarker"):
		_player.call("notify_hitmarker", strength, armored, killed)
	else:
		var layer := _player.get_node_or_null("ArenaHitmarkerLayer") as CanvasLayer
		if layer == null:
			layer = CanvasLayer.new()
			layer.name = "ArenaHitmarkerLayer"
			_player.add_child(layer)
			var marker := ArenaHitmarker.new()
			layer.add_child(marker)
		var marker := layer.get_child(0) as ArenaHitmarker
		marker.trigger(strength, armored, killed)

	var sound: SoundManager = hit_sound
	if not is_instance_valid(sound):
		sound = _player.call("get_sound_manager") if _player.has_method("get_sound_manager") else _player.get("_sound_manager")
	if is_instance_valid(sound):
		if sound.has_method("play_hit_confirm"):
			sound.call("play_hit_confirm", _total_enemy_hits, armored, killed)
		else:
			sound.play_collect()


func _spawn_impact_flash(point: Vector3, dir: Vector3, hit_enemy: bool) -> void:
	var host := _effect_host()
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2.ONE * (0.68 if hit_enemy else 0.24)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_texture = _get_radial_tex()
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(0.95, 0.98, 1.0, 0.95 if hit_enemy else 0.42)
	mat.emission_enabled = true
	mat.emission = _pellet_color()
	mat.emission_energy_multiplier = 7.5 if hit_enemy else 2.0
	var flash: MeshInstance3D = MeshInstance3D.new()
	flash.mesh = quad
	flash.material_override = mat
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(flash)
	flash.global_position = point + dir * 0.06
	flash.scale = Vector3.ONE * (0.65 if hit_enemy else 0.45)
	var duration := 0.15 if hit_enemy else 0.10
	var tw: Tween = flash.create_tween()
	tw.set_parallel(true)
	tw.tween_property(flash, "scale", Vector3.ONE * (2.35 if hit_enemy else 1.1), duration)
	tw.tween_property(mat, "albedo_color:a", 0.0, duration)
	tw.chain().tween_callback(flash.queue_free)
	if ArenaPhysicsConfig.shrapnel_dark_smoke_layer:
		var dust_mat := StandardMaterial3D.new()
		dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dust_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		dust_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		dust_mat.albedo_texture = _get_radial_tex()
		dust_mat.albedo_color = Color(0.08, 0.07, 0.06, 0.38 if hit_enemy else 0.28)
		var dust := MeshInstance3D.new()
		var dust_quad := QuadMesh.new()
		dust_quad.size = Vector2.ONE * (0.48 if hit_enemy else 0.26)
		dust.mesh = dust_quad
		dust.material_override = dust_mat
		dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		host.add_child(dust)
		dust.global_position = point
		dust.scale = Vector3.ONE * 0.45
		var fade := dust.create_tween().set_parallel(true)
		fade.tween_property(dust, "scale", Vector3.ONE * (1.8 if hit_enemy else 1.25), 0.16)
		fade.tween_property(dust_mat, "albedo_color:a", 0.0, 0.16)
		fade.chain().tween_callback(dust.queue_free)


static func _get_radial_tex() -> GradientTexture2D:
	if _radial_tex == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
		gradient.colors = PackedColorArray([Color.WHITE, Color(1, 0.92, 0.8, 0.45), Color(1, 0.75, 0.5, 0)])
		_radial_tex = GradientTexture2D.new()
		_radial_tex.width = 64
		_radial_tex.height = 64
		_radial_tex.fill = GradientTexture2D.FILL_RADIAL
		_radial_tex.fill_from = Vector2(0.5, 0.5)
		_radial_tex.fill_to = Vector2(0.5, 0.0)
		_radial_tex.gradient = gradient
	return _radial_tex
