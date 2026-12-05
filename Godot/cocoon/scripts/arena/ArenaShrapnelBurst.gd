class_name ArenaShrapnelBurst
extends Node3D

## Iron-sand shotgun burst. A destroyed magnet block (or unstable wall) is turned
## into a fan of fast shards simulated with short raycasts, not rigid bodies.
##
## Readability notes: the shards are dark, faceted metal (so they silhouette
## against the bright sand and the smoke plume) and each one trails a thin hot
## streak so it still reads against the dark sky. The muzzle FX is deliberately
## cold and small, otherwise it visually merges with the Q pulse ring.

const GRAVITY: float = 5.5
const MAX_MISS_DISTANCE: float = 34.0
const SHARD_ROLL_SPEED: float = 26.0

var sand: SandTerrain
var _player: Player
var _pellets: Array[Dictionary] = []
var _shard_mesh: SphereMesh
var _shard_material: StandardMaterial3D
static var _radial_tex: GradientTexture2D
var _core_im := ImmediateMesh.new()
var _smoke_im := ImmediateMesh.new()
var _core_mesh: MeshInstance3D
var _smoke_mesh: MeshInstance3D
var _fading_trails: Array[Dictionary] = []
var _flash_light: OmniLight3D
var _light_life: float = 0.18
var _volume_per_pellet: float = 0.05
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
	shot.sand = terrain
	shot._player = player
	parent.add_child(shot)
	shot.global_position = origin
	shot._setup(forward, aim_point, volume, radius, absorbed, powered, charge, bonus_pellets)
	return shot


func _setup(forward: Vector3, aim_point: Vector3, volume: float, radius: float, absorbed: float, powered: bool, charge: float, bonus_pellets: int) -> void:
	_absorbed = clampf(absorbed, 0.0, 1.0)
	_powered = powered
	_damage_scale = 1.0 + clampf(charge, 0.0, 1.0) * 0.35

	var volume_norm: float = clampf(volume / 3.2, 0.0, 1.0)
	var count: int = int(round(lerpf(
		float(ArenaPhysicsConfig.shrapnel_min_pellets),
		float(ArenaPhysicsConfig.shrapnel_max_pellets),
		volume_norm
	)))
	count += int(round(clampf(charge, 0.0, 1.0) * 2.0))
	count += bonus_pellets
	count = clampi(count, 5, 18)
	_volume_per_pellet = volume / float(count)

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

	var assist_target: Node3D = _find_assist_target(forward, aim_point)
	var speed: float = ArenaPhysicsConfig.shrapnel_speed * (1.0 + ArenaPhysicsConfig.shrapnel_charge_speed_bonus * clampf(charge, 0.0, 1.0))
	var spread: float = deg_to_rad(ArenaPhysicsConfig.shrapnel_spread_deg)
	for i: int in range(count):
		var dir: Vector3 = _spread_direction(forward, spread)
		if assist_target != null and randf() < ArenaPhysicsConfig.shrapnel_assist_ratio:
			var to_target: Vector3 = assist_target.global_position + Vector3.UP * 0.25 - global_position
			if to_target.length_squared() > 0.5:
				dir = forward.lerp(to_target.normalized(), 0.82).normalized()
				dir = _spread_direction(dir, spread * 0.35)
		var shard: MeshInstance3D = MeshInstance3D.new()
		shard.mesh = _shard_mesh
		shard.material_override = _shard_material
		shard.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(shard)
		shard.global_position = global_position
		var pellet := {
			"pos": global_position,
			"vel": dir * speed * randf_range(0.86, 1.14),
			"node": shard,
			"origin": global_position,
			"tail_end": global_position,
			"roll": randf() * TAU,
			"life": ArenaPhysicsConfig.shrapnel_pellet_lifetime * randf_range(0.85, 1.15),
			"number": i % 3 == 0,
		}
		_pellets.append(pellet)
		_place_tracer(pellet)

	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(0.80, 0.92, 1.0).lerp(_pellet_color(), 0.45)
	_flash_light.light_energy = 4.2
	_flash_light.omni_range = 4.5
	add_child(_flash_light)
	_flash_light.global_position = global_position + forward * 0.4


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


func _find_assist_target(forward: Vector3, _aim_point: Vector3) -> Node3D:
	if _player == null or not is_instance_valid(_player):
		return null
	var cos_cone: float = cos(deg_to_rad(ArenaPhysicsConfig.shrapnel_assist_cone_deg))
	var best: Node3D = null
	var best_score: float = -INF
	for node: Node in _player.get_tree().get_nodes_in_group("arena_enemies"):
		var enemy := node as Node3D
		if enemy == null or not is_instance_valid(enemy) or enemy.get("_dead") == true:
			continue
		var offset: Vector3 = enemy.global_position + Vector3.UP * 0.4 - global_position
		var dist: float = offset.length()
		if dist < 0.6 or dist > 26.0:
			continue
		var align: float = forward.dot(offset / dist)
		if align < cos_cone:
			continue
		var score: float = align * 1.5 - dist * 0.012
		if score > best_score:
			best_score = score
			best = enemy
	return best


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


func _trail_tail(origin: Vector3, pos: Vector3, vel: Vector3) -> Vector3:
	var seg := pos - origin
	if ArenaPhysicsConfig.shrapnel_persistent_trails:
		return pos - seg.limit_length(maxf(ArenaPhysicsConfig.shrapnel_trail_max_length, 0.5))
	var length := minf(seg.length(), clampf(vel.length() * 0.075, 1.15, 2.6))
	var dir := vel.normalized() if vel.length_squared() > 0.0001 else Vector3.FORWARD
	return pos - dir * length


func _rebuild_trails() -> void:
	_core_im.clear_surfaces()
	_smoke_im.clear_surfaces()
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	var started := false
	for pellet: Dictionary in _pellets:
		started = _draw_segment(pellet.pos, pellet.tail_end, 1.0, 1.0, cam, started)
	for trail: Dictionary in _fading_trails:
		var t := clampf(trail.age / trail.duration, 0.0, 1.0)
		var tail: Vector3 = trail.tail.lerp(trail.head, t * 0.45)
		started = _draw_segment(trail.head, tail, pow(1.0 - t, 1.4), lerpf(1.0, 0.25, t), cam, started)
	if started:
		_core_im.surface_end()
		if ArenaPhysicsConfig.shrapnel_dark_smoke_layer:
			_smoke_im.surface_end()


func _draw_segment(head: Vector3, tail: Vector3, alpha: float, width: float, cam: Camera3D, started: bool) -> bool:
	if head.distance_squared_to(tail) <= 0.0001:
		return started
	var smoke := ArenaPhysicsConfig.shrapnel_dark_smoke_layer
	if not started:
		_core_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		if smoke:
			_smoke_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var tang := tail.direction_to(head)
	var view_dir := cam.global_position.direction_to(head.lerp(tail, 0.5)) if cam != null else Vector3.UP
	var side := tang.cross(view_dir)
	if side.length_squared() < 0.001:
		side = tang.cross(Vector3.UP)
	if side.length_squared() < 0.001:
		side = tang.cross(Vector3.RIGHT)
	side = side.normalized() * width
	var dist := cam.global_position.distance_to(head) if cam != null else 10.0
	_add_ribbon(_core_im, head, tail, side * maxf(0.026, dist * 0.0024), side * 0.005, Color(_pellet_color(), 0.95 * alpha))
	if smoke:
		_add_ribbon(_smoke_im, head, tail, side * maxf(0.082, dist * 0.0062), side * 0.022, Color(0.07, 0.06, 0.06, 0.65 * alpha))
	return true


func _add_ribbon(im: ImmediateMesh, head: Vector3, tail: Vector3, head_side: Vector3, tail_side: Vector3, color: Color) -> void:
	var tl := to_local(tail - tail_side)
	var tr := to_local(tail + tail_side)
	var hl := to_local(head - head_side)
	var hr := to_local(head + head_side)
	for i: int in range(6):
		var is_tail := i == 0 or i == 1 or i == 3
		im.surface_set_color(Color(color, 0.0) if is_tail else color)
		match i:
			0, 3: im.surface_add_vertex(tl)
			1: im.surface_add_vertex(tr)
			2, 4: im.surface_add_vertex(hr)
			5: im.surface_add_vertex(hl)


func _physics_process(delta: float) -> void:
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
	var mask: int = 0xFFFFFFFF ^ 4  # everything except the player body
	var alive: Array[Dictionary] = []
	for pellet: Dictionary in _pellets:
		var pos: Vector3 = pellet["pos"]
		var vel: Vector3 = pellet["vel"]
		vel.y -= GRAVITY * delta
		var travel: Vector3 = vel * delta
		var to: Vector3 = pos + travel
		pellet["vel"] = vel

		var exclude: Array[RID] = []
		if _player != null and is_instance_valid(_player):
			exclude.append(_player.get_rid())
		var query := PhysicsRayQueryParameters3D.create(pos, to, mask, exclude)
		query.collide_with_areas = false
		var hit: Dictionary = space.intersect_ray(query)
		var end_pos: Vector3 = hit.get("position", pos) if not hit.is_empty() else to
		pellet["tail_end"] = _trail_tail(pellet.origin, end_pos, vel)
		if not hit.is_empty():
			_impact(hit, vel.normalized(), pellet)
			_free_pellet(pellet, end_pos)
			continue

		pellet["pos"] = to
		pellet["roll"] = float(pellet["roll"]) + SHARD_ROLL_SPEED * delta
		_place_tracer(pellet)
		if to.distance_to(global_position) > MAX_MISS_DISTANCE:
			pellet["life"] = 0.0
		pellet["life"] = float(pellet["life"]) - delta
		if float(pellet["life"]) <= 0.0:
			_expire(pellet)
			_free_pellet(pellet, end_pos)
			continue
		alive.append(pellet)
	_pellets = alive
	_rebuild_trails()
	if _pellets.is_empty() and _fading_trails.is_empty() and _flash_light == null:
		queue_free()


func _free_pellet(pellet: Dictionary, end_pos: Vector3) -> void:
	if ArenaPhysicsConfig.shrapnel_persistent_trails:
		_fading_trails.append({"head": end_pos, "tail": pellet.tail_end, "age": 0.0,
			"duration": maxf(ArenaPhysicsConfig.shrapnel_trail_fade_time, 0.05)})
	var node := pellet["node"] as Node3D
	if node != null and is_instance_valid(node):
		node.queue_free()


func _impact(hit: Dictionary, dir: Vector3, pellet: Dictionary) -> void:
	var collider: Object = hit.get("collider")
	var point: Vector3 = hit.get("position", global_position)
	if collider is Node:
		var node := collider as Node
		if node.has_method("take_damage") and node.get("_dead") != true:
			var response: float = 1.0
			if node.has_method("get_magnetic_response"):
				response = float(node.call("get_magnetic_response"))
			var dmg: float = ArenaPhysicsConfig.shrapnel_pellet_damage * _damage_scale
			var dmg_type: int = ArenaVFX.DamageType.EXPLOSIVE if _is_hot() else ArenaVFX.DamageType.PHYSICAL
			if _powered:
				dmg_type = ArenaVFX.DamageType.ELECTRIC
			node.call("take_damage", dmg, "铁砂霰弹", dir * 2.2, false, dmg_type, bool(pellet.get("number", false)))
			if node.has_method("apply_magnetic_impulse"):
				node.call("apply_magnetic_impulse", dir * ArenaPhysicsConfig.shrapnel_pellet_impulse * response, &"push")
			if node.has_method("mark_physics_impact_active"):
				node.call("mark_physics_impact_active", 2.4)

	_deposit_sand(point)
	_spawn_impact_flash(point, dir)


func _expire(pellet: Dictionary) -> void:
	_deposit_sand(pellet["pos"])


func _deposit_sand(at: Vector3) -> void:
	if sand == null or not is_instance_valid(sand):
		return
	if not sand.is_within_bounds(at):
		return
	var radius: float = 0.42
	var peak: float = _volume_per_pellet / (0.9425 * radius * radius)
	sand.drop_loose_sand(at, radius, clampf(peak, 0.02, 0.55))


## Cold white spark at the impact point: distinct from the orange Q pulse and it
## immediately answers "where did that shot land".
func _spawn_impact_flash(point: Vector3, dir: Vector3) -> void:
	var host: Node = get_parent()
	if host == null or not is_instance_valid(host):
		host = self
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.55, 0.55)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_texture = _get_radial_tex()
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(0.95, 0.98, 1.0, 0.95)
	mat.emission_enabled = true
	mat.emission = _pellet_color()
	mat.emission_energy_multiplier = 6.0
	var flash: MeshInstance3D = MeshInstance3D.new()
	flash.mesh = quad
	flash.material_override = mat
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(flash)
	flash.global_position = point + dir * 0.06
	flash.scale = Vector3(0.6, 0.6, 1.0)
	var tw: Tween = flash.create_tween()
	tw.set_parallel(true)
	tw.tween_property(flash, "scale", Vector3(2.2, 2.2, 1.0), 0.14)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.14)
	tw.chain().tween_callback(flash.queue_free)
	if ArenaPhysicsConfig.shrapnel_dark_smoke_layer:
		var dust_mat := StandardMaterial3D.new()
		dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dust_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		dust_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		dust_mat.albedo_texture = _get_radial_tex()
		dust_mat.albedo_color = Color(0.08, 0.07, 0.06, 0.58)
		var dust := MeshInstance3D.new()
		dust.mesh = quad
		dust.material_override = dust_mat
		dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		host.add_child(dust)
		dust.global_position = point
		dust.scale = Vector3(0.6, 0.6, 1.0)
		var fade := dust.create_tween().set_parallel(true)
		fade.tween_property(dust, "scale", Vector3(2.4, 2.4, 1.0), 0.24)
		fade.tween_property(dust_mat, "albedo_color:a", 0.0, 0.24)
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
