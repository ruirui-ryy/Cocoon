class_name ArenaShrapnelBurst
extends Node3D

## Iron-sand shotgun burst. A destroyed magnet block (or unstable wall) is turned
## into a fan of fast tracer pellets that are simulated with short raycasts, not
## rigid bodies. Every pellet pays its share of the source volume back as loose
## sand wherever it lands, so the terrain mass stays conserved.

const GRAVITY: float = 5.5
const MAX_MISS_DISTANCE: float = 34.0

var sand: SandTerrain
var _player: Player
var _pellets: Array[Dictionary] = []
var _shared_mesh: BoxMesh
var _shared_material: StandardMaterial3D
var _trail_light: OmniLight3D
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
	player: Player
) -> ArenaShrapnelBurst:
	if parent == null or not is_instance_valid(parent):
		return null
	var shot: ArenaShrapnelBurst = ArenaShrapnelBurst.new()
	shot.name = "ShrapnelBurst"
	shot.sand = terrain
	shot._player = player
	parent.add_child(shot)
	shot.global_position = origin
	shot._setup(forward, aim_point, volume, radius, absorbed, powered, charge)
	return shot


func _setup(forward: Vector3, aim_point: Vector3, volume: float, radius: float, absorbed: float, powered: bool, charge: float) -> void:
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
	count = clampi(count, 5, 18)
	_volume_per_pellet = volume / float(count)

	_shared_mesh = BoxMesh.new()
	_shared_mesh.size = Vector3(0.055, 0.055, 1.0)

	_shared_material = StandardMaterial3D.new()
	_shared_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shared_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shared_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_shared_material.albedo_color = _pellet_color()
	_shared_material.emission_enabled = true
	_shared_material.emission = _pellet_color()
	_shared_material.emission_energy_multiplier = 6.5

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
		var node: MeshInstance3D = MeshInstance3D.new()
		node.mesh = _shared_mesh
		node.material_override = _shared_material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		node.global_position = global_position
		var pellet := {
			"pos": global_position,
			"vel": dir * speed * randf_range(0.86, 1.14),
			"node": node,
			"life": ArenaPhysicsConfig.shrapnel_pellet_lifetime * randf_range(0.85, 1.15),
			"number": i % 3 == 0,
		}
		_pellets.append(pellet)
		_place_tracer(pellet)

	_trail_light = OmniLight3D.new()
	_trail_light.light_color = _pellet_color()
	_trail_light.light_energy = 7.0
	_trail_light.omni_range = 6.5
	add_child(_trail_light)
	_trail_light.global_position = global_position + forward * 0.4

	var puff: CPUParticles3D = CPUParticles3D.new()
	puff.amount = 26
	puff.lifetime = 0.55
	puff.one_shot = true
	puff.explosiveness = 0.94
	puff.direction = forward
	puff.spread = 26.0
	puff.initial_velocity_min = 5.0
	puff.initial_velocity_max = 13.0
	puff.gravity = Vector3(0.0, -3.0, 0.0)
	puff.scale_amount_min = 0.05
	puff.scale_amount_max = 0.12
	puff.color = _pellet_color()
	add_child(puff)
	puff.global_position = global_position + forward * 0.3
	puff.emitting = true


func _pellet_color() -> Color:
	if _is_hot():
		return Color(1.0, 0.42, 0.12)
	if _powered:
		return Color(0.35, 0.95, 1.0)
	return Color(1.0, 0.86, 0.55)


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


func _find_assist_target(forward: Vector3, aim_point: Vector3) -> Node3D:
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
		var aim_align: float = forward.dot((aim_point - global_position).normalized())
		var score: float = align * 1.4 + aim_align * 0.4 - dist * 0.012
		if score > best_score:
			best_score = score
			best = enemy
	return best


func _place_tracer(pellet: Dictionary) -> void:
	var node: MeshInstance3D = pellet["node"] as MeshInstance3D
	if node == null or not is_instance_valid(node):
		return
	var vel: Vector3 = pellet["vel"]
	var speed: float = vel.length()
	if speed > 0.01:
		var dir: Vector3 = vel / speed
		# Stretch the tracer with its speed so a fast pellet reads as a streak
		# instead of a dot, and keep the bright head at the pellet position.
		var length: float = clampf(speed * 0.030, 0.55, 1.45)
		node.scale = Vector3(1.0, 1.0, length)
		node.global_position = pellet["pos"] - dir * length * 0.5
		node.look_at(node.global_position + dir, Vector3.UP)
	else:
		node.global_position = pellet["pos"]


func _physics_process(delta: float) -> void:
	if _trail_light != null:
		_light_life -= delta
		_trail_light.light_energy = maxf(0.0, 7.0 * (_light_life / 0.18))
		if _light_life <= 0.0:
			_trail_light.queue_free()
			_trail_light = null

	if _pellets.is_empty():
		return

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
		if not hit.is_empty():
			_impact(hit, vel.normalized(), pellet)
			var node := pellet["node"] as MeshInstance3D
			if node != null and is_instance_valid(node):
				node.queue_free()
			continue

		pellet["pos"] = to
		_place_tracer(pellet)
		if to.distance_to(global_position) > MAX_MISS_DISTANCE:
			pellet["life"] = 0.0
		pellet["life"] = float(pellet["life"]) - delta
		if float(pellet["life"]) <= 0.0:
			_expire(pellet)
			var node := pellet["node"] as MeshInstance3D
			if node != null and is_instance_valid(node):
				node.queue_free()
			continue
		alive.append(pellet)
	_pellets = alive
	if _pellets.is_empty():
		queue_free()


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


func _spawn_impact_flash(point: Vector3, dir: Vector3) -> void:
	var host: Node = get_parent()
	if host == null or not is_instance_valid(host):
		host = self
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.5, 0.5)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = _pellet_color()
	mat.emission_enabled = true
	mat.emission = _pellet_color()
	mat.emission_energy_multiplier = 7.0
	var flash: MeshInstance3D = MeshInstance3D.new()
	flash.mesh = quad
	flash.material_override = mat
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(flash)
	flash.global_position = point + dir * 0.06
	flash.scale = Vector3(0.55, 0.55, 1.0)
	var tw: Tween = flash.create_tween()
	tw.set_parallel(true)
	tw.tween_property(flash, "scale", Vector3(2.4, 2.4, 1.0), 0.16)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.16)
	tw.chain().tween_callback(flash.queue_free)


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
