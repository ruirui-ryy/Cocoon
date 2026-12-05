class_name ArenaDrone
extends CharacterBody3D

signal died(enemy: Node3D, world_pos: Vector3, kill_tag: String, crystal_value: int, sand_vol: float)
signal player_hit(target: Player, damage: float, knockback: Vector3)

enum State { ORBIT, LOCK_ON, FIRE }

@export var arena_half_extent: float = 21.5
@export var max_hp: float = 85.0
@export var orbit_speed: float = 6.2
@export var hover_height: float = 4.6

var hp: float = 85.0
var current_state: State = State.ORBIT

var _pre_step_velocity: Vector3 = Vector3.ZERO
var _impact_active_timer: float = 0.0
var _impulse_lock_timer: float = 0.0

var _sand: SandTerrain
var _player: Player
var _sound: SoundManager
var _visuals: Dictionary = {}
var _halo_ring: Node3D
var _iris_ring: Node3D
var _muzzle_node: Node3D
var _accent_mat: StandardMaterial3D

var _state_timer: float = 1.6
var _orbit_sign: float = 1.0
var _preferred_dist: float = 13.5
var _lock_target_pos: Vector3 = Vector3.ZERO
var _shots_left: int = 0
var _shot_cooldown: float = 0.0
var _laser_mesh: ImmediateMesh = ImmediateMesh.new()
var _laser_mat: StandardMaterial3D = StandardMaterial3D.new()
var _laser_instance: MeshInstance3D
var _darts: Array[Dictionary] = []
var _dart_mesh_res: BoxMesh
var _dead: bool = false


func is_physics_impact_active() -> bool:
	return _impact_active_timer > 0.0


func mark_physics_impact_active(duration: float = 2.4) -> void:
	_impact_active_timer = maxf(_impact_active_timer, duration)


func get_impact_vulnerability() -> float:
	return ArenaPhysicsConfig.drone_vulnerability


func get_physics_mass() -> float:
	return ArenaPhysicsConfig.drone_mass


func get_magnetic_response() -> float:
	return ArenaPhysicsConfig.drone_mag


func get_collision_stiffness() -> float:
	return ArenaPhysicsConfig.drone_stiffness


func get_pre_collision_velocity() -> Vector3:
	return _pre_step_velocity


func is_armor_intact() -> bool:
	return false


func is_airborne() -> bool:
	return true


func apply_magnetic_impulse(impulse: Vector3, _source_kind: StringName = &"push") -> void:
	if _dead:
		return
	mark_physics_impact_active(2.5)
	var dv: Vector3 = impulse / maxf(get_physics_mass(), 1.0)
	velocity += dv
	_pre_step_velocity = velocity
	if dv.length() >= 1.5:
		_impulse_lock_timer = maxf(_impulse_lock_timer, clampf(0.26 + dv.length() * 0.045, 0.28, 0.95))


func apply_magnetic_force(force: Vector3, delta: float, _source_kind: StringName = &"pull") -> void:
	if _dead:
		return
	mark_physics_impact_active(1.6)
	var dv: Vector3 = (force / maxf(get_physics_mass(), 1.0)) * delta
	velocity += dv
	_pre_step_velocity = velocity
	if dv.length() >= 0.05:
		_impulse_lock_timer = maxf(_impulse_lock_timer, 0.22)


func apply_collision_momentum(new_vel: Vector3, impulse: Vector3, is_body_collision: bool) -> void:
	if is_body_collision:
		velocity = new_vel
	else:
		velocity = new_vel * 0.65
	_pre_step_velocity = velocity
	if impulse.length() >= 1.5:
		_impulse_lock_timer = maxf(_impulse_lock_timer, 0.45)


func break_armor_from_impact(_impact_pos: Vector3, _normal: Vector3) -> void:
	pass


func enter_shocked_stun(dur: float = 2.0) -> void:
	_impulse_lock_timer = maxf(_impulse_lock_timer, dur)


func set_target(target: Player) -> void:
	_player = target


func setup(sand: SandTerrain, player: Player, sound: SoundManager, hp_mult: float = 1.0) -> void:
	_sand = sand
	_player = player
	_sound = sound
	max_hp = 85.0 * hp_mult
	hp = max_hp
	hover_height = randf_range(4.0, 5.4)
	_preferred_dist = minf(randf_range(11.5, 16.0), maxf(arena_half_extent * 0.72, 8.0))
	_orbit_sign = 1.0 if randf() > 0.5 else -1.0


func _ready() -> void:
	collision_layer = 8
	collision_mask = 15

	var col: CollisionShape3D = CollisionShape3D.new()
	var sp: SphereShape3D = SphereShape3D.new()
	sp.radius = 0.95
	col.shape = sp
	add_child(col)

	_visuals = ArenaModels.build_arrow_drone(self)
	_halo_ring = _visuals.get("halo_ring") as Node3D
	_iris_ring = _visuals.get("iris_ring") as Node3D
	_muzzle_node = _visuals.get("muzzle_node") as Node3D
	_accent_mat = _visuals.get("accent_mat") as StandardMaterial3D

	_setup_laser_and_darts()
	add_to_group("arena_enemies")


func _setup_laser_and_darts() -> void:
	_laser_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_laser_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_laser_mat.albedo_color = Color(1.0, 0.20, 0.16, 0.72)

	_laser_instance = MeshInstance3D.new()
	_laser_instance.mesh = _laser_mesh
	_laser_instance.material_override = _laser_mat
	_laser_instance.top_level = true
	_laser_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_laser_instance.visible = false
	add_child(_laser_instance)

	_dart_mesh_res = BoxMesh.new()
	_dart_mesh_res.size = Vector3(0.09, 0.09, 0.82)
	var d_mat: StandardMaterial3D = StandardMaterial3D.new()
	d_mat.albedo_color = Color(1.0, 0.38, 0.20)
	d_mat.emission_enabled = true
	d_mat.emission = Color(1.0, 0.26, 0.14)
	d_mat.emission_energy_multiplier = 3.2
	_dart_mesh_res.material = d_mat


func _exit_tree() -> void:
	for d: Dictionary in _darts:
		var n: MeshInstance3D = d.get("node") as MeshInstance3D
		if n != null and is_instance_valid(n):
			n.queue_free()
	_darts.clear()


func _physics_process(delta: float) -> void:
	if _dead:
		return
	_impact_active_timer = maxf(_impact_active_timer - delta, 0.0)

	if _halo_ring != null:
		_halo_ring.rotate_y(2.4 * delta)
	if _iris_ring != null:
		_iris_ring.rotate_z(-3.0 * delta)

	_update_flight(delta)
	if _dead:
		return
	_update_attack_state(delta)
	_step_darts(delta)


func _update_flight(delta: float) -> void:
	_impulse_lock_timer = maxf(_impulse_lock_timer - delta, 0.0)
	if _impulse_lock_timer > 0.0:
		velocity.y -= 14.0 * delta
		velocity = velocity.move_toward(Vector3.ZERO, 0.4 * delta)
	else:
		_update_hover(delta)
	_pre_step_velocity = velocity
	move_and_slide()
	global_position.x = clampf(global_position.x, -arena_half_extent, arena_half_extent)
	global_position.z = clampf(global_position.z, -arena_half_extent, arena_half_extent)
	for i: int in range(get_slide_collision_count()):
		var col := get_slide_collision(i)
		ArenaCollisionPhysics.resolve_collision(self, col.get_collider() as Node, col.get_normal(), col.get_position(), _sand)
		if _dead:
			return


func _update_hover(delta: float) -> void:
	var floor_y: float = 0.0
	if _sand != null and is_instance_valid(_sand) and _sand.is_within_bounds(global_position):
		floor_y = _sand.get_height_at_world_pos(global_position)
	var target_y: float = clampf(floor_y + hover_height, 3.6, 8.2)
	target_y += sin(Time.get_ticks_msec() * 0.003 + float(get_instance_id() % 100)) * 0.18

	var desired_vel: Vector3 = Vector3.ZERO
	desired_vel.y = clampf((target_y - global_position.y) * 4.5, -5.0, 5.0)

	if _player != null and is_instance_valid(_player):
		var to_p: Vector3 = _player.global_position - global_position
		var flat: Vector3 = Vector3(to_p.x, 0.0, to_p.z)
		var dist: float = flat.length()
		if dist > 0.05:
			var rad_dir: Vector3 = flat / dist
			var tan_dir: Vector3 = Vector3(-rad_dir.z, 0.0, rad_dir.x) * _orbit_sign
			var max_orbit: float = maxf(arena_half_extent * 0.72, 8.0)
			var pref: float = minf(_preferred_dist, max_orbit)
			var radial_push: float = clampf((dist - pref) * 0.65, -4.5, 4.5)
			var strafe_mult: float = 0.25 if current_state != State.ORBIT else 1.0
			desired_vel += (rad_dir * radial_push + tan_dir * orbit_speed * strafe_mult)

			var look_yaw: float = atan2(-rad_dir.x, -rad_dir.z)
			rotation.y = lerp_angle(rotation.y, look_yaw, 8.0 * delta)

	for axis in [Vector3.AXIS_X, Vector3.AXIS_Z]:
		var proximity := smoothstep(arena_half_extent - 2.0, arena_half_extent, absf(global_position[axis]))
		desired_vel[axis] = lerpf(desired_vel[axis], -signf(global_position[axis]) * orbit_speed, proximity)
	velocity = velocity.lerp(desired_vel, clampf(5.0 * delta, 0.0, 1.0))


func _update_attack_state(delta: float) -> void:
	match current_state:
		State.ORBIT:
			_laser_instance.visible = false
			_state_timer -= delta
			if _state_timer <= 0.0 and _player != null and is_instance_valid(_player):
				current_state = State.LOCK_ON
				_state_timer = 1.05
				_lock_target_pos = _player.global_position + Vector3(0.0, 1.1, 0.0)

		State.LOCK_ON:
			_state_timer -= delta
			if _player != null and is_instance_valid(_player) and _state_timer > 0.28:
				var aim_now: Vector3 = _player.global_position + Vector3(0.0, 1.1, 0.0)
				_lock_target_pos = _lock_target_pos.lerp(aim_now, clampf(7.5 * delta, 0.0, 1.0))
			_draw_laser(_lock_target_pos)
			if _state_timer <= 0.0:
				_laser_instance.visible = false
				current_state = State.FIRE
				_shots_left = 2
				_shot_cooldown = 0.0

		State.FIRE:
			_shot_cooldown -= delta
			if _shot_cooldown <= 0.0 and _shots_left > 0:
				_fire_dart()
				_shots_left -= 1
				_shot_cooldown = 0.22
			if _shots_left <= 0:
				current_state = State.ORBIT
				_state_timer = randf_range(1.85, 2.55)


func _draw_laser(end_pos: Vector3) -> void:
	if _muzzle_node == null:
		return
	var start_pos: Vector3 = _muzzle_node.global_position
	_laser_instance.visible = true
	var flash: bool = _state_timer < 0.30 and (int(_state_timer * 24.0) % 2 == 0)
	_laser_mat.albedo_color = Color(1.0, 0.85, 0.35, 0.92) if flash else Color(1.0, 0.20, 0.16, 0.65)
	_laser_mesh.clear_surfaces()
	_laser_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	_laser_mesh.surface_add_vertex(start_pos)
	_laser_mesh.surface_add_vertex(end_pos)
	_laser_mesh.surface_end()


func fire_volleyball_dart_at(target_world: Vector3) -> void:
	_lock_target_pos = target_world
	_fire_dart()


func _fire_dart() -> void:
	var start_pos: Vector3 = _muzzle_node.global_position if _muzzle_node != null else global_position
	var dir_v: Vector3 = (_lock_target_pos - start_pos).normalized()
	if dir_v.length_squared() < 0.001:
		dir_v = -global_transform.basis.z

	var dart: MeshInstance3D = MeshInstance3D.new()
	dart.mesh = _dart_mesh_res
	dart.top_level = true
	add_child(dart)
	dart.global_position = start_pos
	dart.global_basis = Basis.looking_at(dir_v, Vector3.UP)

	_darts.append({
		"node": dart,
		"pos": start_pos,
		"dir": dir_v,
		"dist": 0.0,
	})


func _step_darts(delta: float) -> void:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var i: int = _darts.size() - 1
	while i >= 0:
		var d: Dictionary = _darts[i]
		var n: MeshInstance3D = d["node"] as MeshInstance3D
		var prev_pos: Vector3 = d["pos"]
		var dir_v: Vector3 = d["dir"]
		var step_dist: float = 29.0 * delta
		var next_pos: Vector3 = prev_pos + dir_v * step_dist
		d["dist"] = float(d["dist"]) + step_dist

		var hit_detected: bool = false
		var hit_pos: Vector3 = next_pos
		var hit_collider: Object = null

		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(prev_pos, next_pos)
		query.collision_mask = 7
		query.exclude = [get_rid()]
		var ray_hit: Dictionary = space.intersect_ray(query)
		if not ray_hit.is_empty():
			hit_collider = ray_hit.get("collider")
			hit_pos = ray_hit.get("position", next_pos)
			if hit_collider is Player:
				if n != null and is_instance_valid(n):
					n.queue_free()
				_darts.remove_at(i)
				player_hit.emit(hit_collider as Player, 12.0, Vector3(dir_v.x, 0.0, dir_v.z).normalized() * 5.0 + Vector3(0.0, 1.5, 0.0))
				i -= 1
				continue
			hit_detected = true

		if hit_collider is MagnetSandChunk:
			(hit_collider as MagnetSandChunk).absorb_energy(0.85)
			ArenaVFX.spawn_shockwave_ring(get_parent(), hit_pos, 1.8, Color(1.0, 0.38, 0.14), 0.24)
			if _sound != null:
				_sound.play_electric_zap()
			if n != null and is_instance_valid(n):
				n.queue_free()
			_darts.remove_at(i)
			i -= 1
			continue

		# Instant 0-frame sand check for fresh magnetized cover walls
		if not hit_detected and _sand != null and is_instance_valid(_sand):
			var mid_pos: Vector3 = (prev_pos + next_pos) * 0.5
			if _sand.is_within_bounds(mid_pos) and _sand.get_height_at_world_pos(mid_pos) >= mid_pos.y - 0.12:
				hit_detected = true
				hit_pos = mid_pos
			elif _sand.is_within_bounds(next_pos) and _sand.get_height_at_world_pos(next_pos) >= next_pos.y - 0.12:
				hit_detected = true
				hit_pos = next_pos

		if hit_detected:
			if _sand != null and is_instance_valid(_sand) and (hit_collider == null or hit_collider == _sand):
				var charged_cells: int = _sand.absorb_energy_at_world_pos(hit_pos, 2.2, 0.78)
				if charged_cells > 0:
					_sand.mark_magnetized_unstable_at_world_pos(hit_pos, 2.8)
					ArenaVFX.spawn_shockwave_ring(get_parent(), hit_pos, 2.1, Color(1.0, 0.36, 0.14), 0.28)
					if _sound != null:
						_sound.play_electric_zap()
			ArenaVFX.spawn_armor_shatter(get_parent(), hit_pos, -dir_v + Vector3.UP * 0.4)
			if _sound != null:
				_sound.play_land(5.0)
			if n != null and is_instance_valid(n):
				n.queue_free()
			_darts.remove_at(i)
		elif float(d["dist"]) >= 36.0:
			if n != null and is_instance_valid(n):
				n.queue_free()
			_darts.remove_at(i)
		else:
			d["pos"] = next_pos
			if n != null and is_instance_valid(n):
				n.global_position = next_pos

		i -= 1


func on_chunk_impact(_chunk: Node3D, impact_vel: Vector3, is_powered: bool, dmg_mult: float = 1.0) -> void:
	if _dead:
		return
	var chunk_ref: MagnetSandChunk = _chunk as MagnetSandChunk
	var sonic: bool = chunk_ref != null and chunk_ref.is_sonic_launch
	var absorbed: float = chunk_ref.absorbed_energy if chunk_ref != null else 0.0
	var dmg: float = ((95.0 if not is_powered else 135.0) + (lerpf(35.0, 65.0, absorbed) if absorbed >= 0.25 else 0.0)) * dmg_mult
	var tag: String = "⚡ 带电磁体击落" if is_powered else "磁体击落"
	if absorbed >= 0.25 and sonic:
		tag = "💥 音爆过载防空"
	elif absorbed >= 0.25:
		tag = "🔥 吸能反击击落"
	elif sonic:
		tag = "⚡ 音爆穿甲击落"
	if _sound != null:
		if is_powered or absorbed >= 0.25 or sonic:
			_sound.play_electric_zap()
		else:
			_sound.play_armor_break()
	var dmg_type: int = ArenaVFX.DamageType.EXPLOSIVE if absorbed >= 0.25 else (ArenaVFX.DamageType.ELECTRIC if is_powered else ArenaVFX.DamageType.PHYSICAL)
	take_damage(dmg, tag, impact_vel * 0.4, true, dmg_type)


func on_roller_impact(roller_vel: Vector3) -> void:
	if _dead:
		return
	take_damage(150.0, "重球防空撞杀", roller_vel * 0.5, true, ArenaVFX.DamageType.PHYSICAL)


func on_jackal_impact(jackal_vel: Vector3) -> void:
	if _dead:
		return
	if _sound != null:
		_sound.play_armor_break()
	take_damage(150.0, "豺狼防空撞杀", jackal_vel * 0.55, true, ArenaVFX.DamageType.PHYSICAL)


func apply_blast_launch(impulse: Vector3) -> void:
	mark_physics_impact_active(2.5)
	apply_magnetic_impulse(impulse * get_physics_mass() * 0.75)


func take_damage(amount: float, kill_tag: String = "击杀", knockback: Vector3 = Vector3.ZERO, _ignore_armor: bool = false, dmg_type: int = ArenaVFX.DamageType.PHYSICAL, show_number: bool = true) -> void:
	if _dead:
		return
	if show_number and amount >= 1.0:
		ArenaVFX.spawn_damage_number(get_parent(), global_position + Vector3(0.0, 1.35, 0.0), amount, dmg_type, amount >= 95.0)
	hp = maxf(hp - amount, 0.0)
	if knockback.length_squared() > 0.01:
		apply_magnetic_impulse(knockback * get_physics_mass())
	ArenaModels.update_overhead_bars(_visuals, hp / maxf(max_hp, 1.0), false)
	if hp <= 0.0:
		_die(kill_tag)


func _die(kill_tag: String) -> void:
	if _dead:
		return
	_dead = true
	if _laser_instance != null:
		_laser_instance.visible = false
	for d: Dictionary in _darts:
		var n: MeshInstance3D = d.get("node") as MeshInstance3D
		if n != null and is_instance_valid(n):
			n.queue_free()
	_darts.clear()
	ArenaVFX.spawn_shockwave_ring(get_parent(), global_position, 2.6, Color(1.0, 0.34, 0.22), 0.35)
	if _sound != null:
		_sound.play_explosion()
	died.emit(self, global_position, kill_tag, 26, 1.85)
	queue_free()
