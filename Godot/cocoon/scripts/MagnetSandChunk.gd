class_name MagnetSandChunk
extends RigidBody3D

const IRON_SAND_SHADER: Shader = preload("res://shaders/iron_sand.gdshader")

var sand_volume: float = 0.0
var base_radius: float = 1.5
var local_bottom_offset: float = 0.5
var is_powered_chunk: bool = false
var impact_damage_multiplier: float = 1.0
var absorbed_energy: float = 0.0
var launch_speed: float = 0.0
var kinetic_multiplier: float = 1.0
var is_sonic_launch: bool = false
var is_unstable: bool = false
var appearance_locked: bool = false
var last_impact_info: Dictionary = {}

var _pre_step_velocity: Vector3 = Vector3.ZERO
var persistent_physics_mode: bool = false
var _has_pending_vel_override: bool = false
var _pending_vel_override: Vector3 = Vector3.ZERO

var _sand_terrain: SandTerrain
var _mesh_instance: MeshInstance3D
var _collision_shape: CollisionShape3D
var _hull_points: PackedVector3Array
var _hull_radius: float = 0.0
var _shader_mat: ShaderMaterial
var _is_held: bool = false
var _is_dissolved: bool = false
var _holder: Node3D = null
var _is_launched: bool = false
var _flight_velocity: Vector3
var _trail_particles: CPUParticles3D = null
var _trail_mat: StandardMaterial3D = null


func is_physics_impact_active() -> bool:
	return true


func mark_physics_impact_active(_duration: float = 2.4) -> void:
	pass


func get_physics_mass() -> float:
	return mass


func get_magnetic_response() -> float:
	return ArenaPhysicsConfig.chunk_mag


func get_collision_stiffness() -> float:
	return ArenaPhysicsConfig.chunk_stiffness


func get_pre_collision_velocity() -> Vector3:
	return _pre_step_velocity


func is_armor_intact() -> bool:
	return false


func is_airborne() -> bool:
	return not is_instance_valid(_sand_terrain) or not _sand_terrain.is_within_bounds(global_position) or global_position.y > _sand_terrain.get_height_at_world_pos(global_position) + local_bottom_offset + 0.45


func apply_magnetic_impulse(impulse: Vector3, _source_kind: StringName = &"push") -> void:
	if _is_dissolved:
		return
	sleeping = false
	var dv: Vector3 = impulse / maxf(get_physics_mass(), 1.0)
	linear_velocity += dv
	_pre_step_velocity = linear_velocity
	if _has_pending_vel_override:
		_pending_vel_override += dv
		_pre_step_velocity = _pending_vel_override


func apply_magnetic_force(force: Vector3, delta: float, _source_kind: StringName = &"pull") -> void:
	if _is_dissolved:
		return
	sleeping = false
	var dv: Vector3 = (force / maxf(get_physics_mass(), 1.0)) * delta
	linear_velocity += dv
	_pre_step_velocity = linear_velocity
	if _has_pending_vel_override:
		_pending_vel_override += dv
		_pre_step_velocity = _pending_vel_override


func apply_collision_momentum(new_vel: Vector3, _impulse: Vector3, is_body_collision: bool) -> void:
	if is_body_collision and persistent_physics_mode and not _is_held and not _is_dissolved:
		_pending_vel_override = new_vel
		_has_pending_vel_override = true
		_pre_step_velocity = new_vel


func break_armor_from_impact(_impact_pos: Vector3, _normal: Vector3) -> void:
	pass


func enter_shocked_stun(_dur: float = 2.0) -> void:
	pass


func setup(
	terrain: SandTerrain,
	mesh: ArrayMesh,
	hull_points: PackedVector3Array,
	volume_m3: float,
	radius_m: float,
	bottom_offset: float,
	powered: bool = false,
	absorbed_charge: float = 0.0,
	unstable: bool = false
) -> void:
	_sand_terrain = terrain
	sand_volume = volume_m3
	base_radius = radius_m
	local_bottom_offset = bottom_offset
	is_powered_chunk = powered
	absorbed_energy = clampf(absorbed_charge, 0.0, 1.0)
	is_unstable = unstable
	_hull_points = hull_points
	for point: Vector3 in _hull_points:
		_hull_radius = maxf(_hull_radius, point.length())

	collision_layer = 2
	collision_mask = 15
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4
	mass = clampf(volume_m3 * 18.0, ArenaPhysicsConfig.chunk_min_mass, ArenaPhysicsConfig.chunk_max_mass)
	linear_damp = 0.20
	angular_damp = 0.30

	var phys_mat: PhysicsMaterial = PhysicsMaterial.new()
	phys_mat.friction = 0.65
	phys_mat.bounce = 0.10
	physics_material_override = phys_mat

	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = IRON_SAND_SHADER
	_shader_mat.set_shader_parameter("use_local_grain", true)

	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "ChunkMesh"
	_mesh_instance.mesh = mesh
	_mesh_instance.material_override = _shader_mat
	add_child(_mesh_instance)

	_collision_shape = CollisionShape3D.new()
	_collision_shape.name = "ChunkCollision"
	var convex: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
	convex.points = hull_points
	_collision_shape.shape = convex
	add_child(_collision_shape)

	body_entered.connect(_on_body_entered)
	add_to_group("magnet_sand_chunks")
	_update_charge_visuals()


func _ready() -> void:
	_update_charge_visuals()


func _update_charge_visuals() -> void:
	var sonic_glow: bool = is_sonic_launch and (_is_launched or persistent_physics_mode)
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("chunk_absorbed_charge", absorbed_energy)
		_shader_mat.set_shader_parameter("chunk_sonic_glow", 1.0 if sonic_glow else 0.0)
		_shader_mat.set_shader_parameter("chunk_unstable", 1.0 if is_unstable else 0.0)
	if not is_inside_tree():
		return
	if absorbed_energy >= 0.18 or sonic_glow or is_unstable:
		if _trail_particles == null:
			_trail_mat = StandardMaterial3D.new()
			_trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_trail_mat.emission_enabled = true
			var spark: SphereMesh = SphereMesh.new()
			spark.radius = 0.07
			spark.height = 0.14
			spark.radial_segments = 6
			spark.rings = 3
			spark.material = _trail_mat

			_trail_particles = CPUParticles3D.new()
			_trail_particles.emitting = false
			_trail_particles.one_shot = false
			_trail_particles.amount = 18
			_trail_particles.lifetime = 0.35
			_trail_particles.local_coords = false
			_trail_particles.mesh = spark
			_trail_particles.gravity = Vector3.ZERO
			add_child(_trail_particles)
		var trail_color: Color = Color(0.45, 0.96, 1.0)
		if absorbed_energy >= 0.25:
			trail_color = Color(1.0, 0.45, 0.15)
		elif is_unstable:
			trail_color = Color(0.55, 0.45, 1.0)
		_trail_mat.albedo_color = trail_color
		_trail_mat.emission = trail_color
		_trail_particles.emitting = true
	elif _trail_particles != null:
		_trail_particles.emitting = false


func absorb_energy(amount: float = 0.85) -> void:
	absorbed_energy = clampf(absorbed_energy + amount, 0.0, 1.0)
	_update_charge_visuals()


func mark_launched(dmg_mult: float = 1.0, kinetic_mult: float = 1.0, sonic: bool = false) -> void:
	kinetic_multiplier = maxf(kinetic_mult, 1.0)
	is_sonic_launch = sonic
	impact_damage_multiplier = maxf(dmg_mult, 0.1) * kinetic_multiplier
	launch_speed = linear_velocity.length()
	_flight_velocity = linear_velocity
	_pre_step_velocity = linear_velocity
	_is_launched = true
	if is_sonic_launch or absorbed_energy >= 0.25:
		gravity_scale = 0.45
		linear_damp = 0.0
	_update_charge_visuals()
	# A target already touching the held chunk will not emit body_entered again.
	for body: Node3D in get_colliding_bodies():
		if (body is MagnetJackal or body.has_method("on_chunk_impact")) \
				and _flight_velocity.dot(body.global_position - global_position) > 0.0:
			_on_body_entered(body)
			break


func _on_body_entered(body: Node) -> void:
	if persistent_physics_mode or _is_held or not _is_launched or _is_dissolved:
		return
	# Consume the throw immediately, then handle the impact outside the physics callback.
	_is_launched = false
	_resolve_impact.call_deferred(body, _flight_velocity)


func _resolve_impact(body: Node, impact_velocity: Vector3) -> void:
	if _is_dissolved:
		return
	var impact_pos: Vector3 = global_position
	var tree: SceneTree = get_tree()
	var scene: Node = tree.current_scene if tree != null else null
	var fx_parent: Node = scene if scene != null else get_parent()
	last_impact_info = {
		"body": body,
		"impact_speed": impact_velocity.length(),
		"kinetic_multiplier": kinetic_multiplier,
		"is_sonic": is_sonic_launch,
		"absorbed_energy": absorbed_energy,
		"is_powered": is_powered_chunk,
		"aoe_hits": 0,
	}
	var has_direct_hit: bool = is_instance_valid(body) and body.has_method("on_chunk_impact")
	if is_instance_valid(body):
		if body is MagnetJackal:
			(body as MagnetJackal).stun_from_impact(impact_velocity * 0.65)
		elif has_direct_hit:
			body.call("on_chunk_impact", self, impact_velocity, is_powered_chunk, impact_damage_multiplier)
		elif body is ArenaPylon and (is_powered_chunk or absorbed_energy >= 0.25 or is_sonic_launch):
			body.call("trigger_roller_overload", self)

	if is_sonic_launch and absorbed_energy < 0.25 and fx_parent != null:
		ArenaVFX.spawn_shockwave_ring(fx_parent, impact_pos, 3.2, Color(0.38, 0.96, 1.0), 0.28)
	if absorbed_energy >= 0.25:
		trigger_absorbed_blast(impact_pos, body)
	else:
		dissolve_to_sand()


func trigger_absorbed_blast(impact_pos: Vector3, direct_body: Node = null) -> void:
	if _is_dissolved or absorbed_energy < 0.25:
		return
	var tree: SceneTree = get_tree()
	var scene: Node = tree.current_scene if tree != null else null
	var fx_parent: Node = scene if scene != null else get_parent()
	var has_direct_hit := is_instance_valid(direct_body) and direct_body.has_method("on_chunk_impact")
	last_impact_info["aoe_hits"] = 0
	if fx_parent != null:
		var blast_r: float = lerpf(4.8, 6.8, absorbed_energy) + (1.2 if is_sonic_launch else 0.0)
		var blast_dmg: float = lerpf(78.0, 128.0, absorbed_energy) * impact_damage_multiplier
		ArenaVFX.spawn_shockwave_ring(fx_parent, impact_pos, blast_r, Color(1.0, 0.36, 0.14), 0.42)
		if is_sonic_launch:
			ArenaVFX.spawn_shockwave_ring(fx_parent, impact_pos, blast_r * 1.15, Color(0.35, 0.96, 1.0), 0.34)
		var snd: SoundManager = scene.get_node_or_null("SoundManager") as SoundManager if scene != null else null
		if snd != null:
			snd.play_explosion()
			snd.play_electric_zap()

		if tree != null:
			var splash_dmg: float = blast_dmg * (0.85 if has_direct_hit else 1.0)
			var kill_tag: String = "💥 音爆过载爆破" if is_sonic_launch else "🔥 吸能爆破"
			for e: Node in tree.get_nodes_in_group("arena_enemies"):
				if not is_instance_valid(e) or not (e is Node3D) or e.is_queued_for_deletion():
					continue
				if e == direct_body and has_direct_hit:
					continue
				var e3: Node3D = e as Node3D
				if e3.global_position.distance_to(impact_pos) <= blast_r:
					var away: Vector3 = e3.global_position - impact_pos
					away.y = 0.0
					away = away.normalized() if away.length_squared() > 0.001 else Vector3.FORWARD
					if e3.has_method("apply_blast_launch"):
						e3.call("apply_blast_launch", away * 11.0 + Vector3(0.0, 5.2, 0.0))
					ArenaVFX.spawn_lightning_arc(fx_parent, impact_pos, e3.global_position + Vector3(0.0, 0.9, 0.0), Color(1.0, 0.48, 0.18), 0.28)
					if e3.has_method("take_damage"):
						e3.call("take_damage", splash_dmg, kill_tag, Vector3.ZERO, true, ArenaVFX.DamageType.EXPLOSIVE)
					last_impact_info["aoe_hits"] = int(last_impact_info["aoe_hits"]) + 1
			for p: Node in tree.get_nodes_in_group("arena_pylons"):
				if p != direct_body and is_instance_valid(p) and p is Node3D and not p.is_queued_for_deletion():
					if (p as Node3D).global_position.distance_to(impact_pos) <= blast_r * 0.8 and p.has_method("trigger_roller_overload"):
						p.call("trigger_roller_overload", self)
	dissolve_to_sand()


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if persistent_physics_mode and not _is_held and not _is_dissolved:
		for i: int in range(state.get_contact_count()):
			var collider := state.get_contact_collider_object(i) as Node
			if collider == null or not (collider.is_in_group("arena_enemies") or collider.is_in_group("arena_pylons")):
				continue
			var normal := state.get_contact_local_normal(i)
			if collider is Node3D and normal.dot(global_position - (collider as Node3D).global_position) < 0.0:
				normal = -normal
			var report: Dictionary = ArenaCollisionPhysics.resolve_collision(self, collider, normal, state.get_contact_collider_position(i), _sand_terrain)
			if _is_dissolved:
				break
			# In hazard mode a torn-off block that actually hurts something crumbles
			# into sand. It has to happen here because launcher blocks run with
			# persistent_physics_mode and never reach _on_body_entered.
			if _hazard_mode() and float(report.get("damage_b", 0.0)) > 0.0:
				call_deferred("dissolve_to_sand")
				break
		if _has_pending_vel_override:
			state.linear_velocity = _pending_vel_override
			_has_pending_vel_override = false
	_pre_step_velocity = state.linear_velocity


func _physics_process(delta: float) -> void:
	if _is_dissolved:
		return
	if global_position.y < -12.0:
		queue_free()
		return
	if not _is_held and not _is_launched and not appearance_locked and absorbed_energy > 0.0:
		var previous_charge: float = absorbed_energy
		absorbed_energy = maxf(absorbed_energy - delta / 18.0, 0.0)
		if (previous_charge >= 0.25 and absorbed_energy < 0.25) or (previous_charge >= 0.18 and absorbed_energy < 0.18):
			_update_charge_visuals()
		elif _shader_mat != null:
			_shader_mat.set_shader_parameter("chunk_absorbed_charge", absorbed_energy)
	if _is_launched and not persistent_physics_mode:
		_flight_velocity = linear_velocity
		if absorbed_energy >= 0.25 and get_tree() != null:
			for enemy: Node in get_tree().get_nodes_in_group("arena_enemies"):
				if is_instance_valid(enemy) and enemy is Node3D and not enemy.is_queued_for_deletion():
					if (enemy as Node3D).global_position.distance_squared_to(global_position) <= 1.95 * 1.95:
						_is_launched = false
						_resolve_impact.call_deferred(enemy, _flight_velocity)
						return
		return
	if _is_held or _sand_terrain == null or not is_instance_valid(_sand_terrain) or not _sand_terrain.is_within_bounds(global_position):
		return

	var terrain_y: float = _sand_terrain.get_height_at_world_pos(global_position)
	var surf_vel: Vector3 = _sand_terrain.get_surface_velocity_at_world_pos(global_position)

	if global_position.y < terrain_y + _hull_radius:
		var vertical_axis: Vector3 = Vector3(global_basis.x.y, global_basis.y.y, global_basis.z.y)
		var clearance: float = 0.0
		for point: Vector3 in _hull_points:
			clearance = maxf(clearance, -point.dot(vertical_axis))
		if global_position.y < terrain_y + clearance - 0.04:
			sleeping = false
			global_position.y = terrain_y + clearance + 0.02
			linear_velocity.y = maxf(linear_velocity.y, 0.0)

	var flow_sq: float = surf_vel.x * surf_vel.x + surf_vel.z * surf_vel.z
	if flow_sq > 0.04 and global_position.y <= terrain_y + local_bottom_offset + 0.9:
		sleeping = false
		apply_central_force(Vector3(surf_vel.x, 0.0, surf_vel.z) * mass * 4.2)
		apply_torque(Vector3(-surf_vel.z, 0.0, surf_vel.x) * mass * 0.45 * delta * 60.0)


func set_highlighted(enabled: bool) -> void:
	if _shader_mat == null:
		return
	_shader_mat.set_shader_parameter("em_rim_strength", 2.5 if enabled else 1.15)
	_shader_mat.set_shader_parameter("em_edge_strength", 1.9 if enabled else 0.90)


func set_held(held: bool, holder: Node3D = null) -> void:
	if _is_held == held and _holder == holder:
		return
	if _holder != null and is_instance_valid(_holder):
		remove_collision_exception_with(_holder)
	_is_held = held
	apply_held_visibility(_mesh_instance, held)
	_holder = holder if held else null

	if held:
		_is_launched = false
		sleeping = false
		gravity_scale = 0.0
		linear_damp = 2.0
		angular_damp = 3.5
		if _holder != null and is_instance_valid(_holder):
			add_collision_exception_with(_holder)
		set_highlighted(true)
	else:
		gravity_scale = 1.0
		linear_damp = 0.20
		angular_damp = 0.30
		set_highlighted(false)
	_update_charge_visuals()


static func apply_held_visibility(mesh: MeshInstance3D, held: bool) -> void:
	if not is_instance_valid(mesh):
		return
	mesh.transparency = 0.72 if held else 0.0
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if held else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func dissolve_to_sand() -> bool:
	if _is_dissolved:
		return false
	_is_dissolved = true

	if _holder != null and is_instance_valid(_holder):
		remove_collision_exception_with(_holder)
		_holder = null

	if _sand_terrain != null and is_instance_valid(_sand_terrain):
		var r: float = clampf(base_radius * 1.15, 1.4, 4.5)
		var h: float = clampf(sand_volume / maxf(0.9425 * r * r, 0.5), 0.35, 3.8)
		_sand_terrain.drop_loose_sand(global_position, r, h)

	queue_free()
	return true


func set_kinetic_launch_glow(active: bool) -> void:
	is_sonic_launch = active
	if active and persistent_physics_mode:
		_update_charge_visuals()
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("chunk_sonic_glow", 1.0 if active else 0.0)
	if _trail_particles != null:
		_trail_particles.emitting = active


func _hazard_mode() -> bool:
	return _sand_terrain != null and is_instance_valid(_sand_terrain) and _sand_terrain.magnet_hazard_mode


# Freeze the chunk's severed look (unstable cracks / absorbed heat) so a block torn
# off a wall still reads as that wall while it flies.
func lock_appearance() -> void:
	appearance_locked = true
	_update_charge_visuals()

