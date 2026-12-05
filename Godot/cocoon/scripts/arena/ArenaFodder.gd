class_name ArenaFodder
extends CharacterBody3D

signal died(enemy: Node3D, world_pos: Vector3, kill_tag: String, crystal_value: int, sand_vol: float)
signal player_hit(target: Player, damage: float, knockback: Vector3)

@export var max_hp: float = 24.0
@export var move_speed: float = 2.7
@export var gravity: float = 18.0

var hp: float = 24.0

var _sand: SandTerrain
var _player: Player
var _sound: SoundManager
var _visuals: Dictionary = {}
var _body_pivot: Node3D
var _core_mat: StandardMaterial3D
var _legs: Array[Node3D] = []

var _impact_active_timer: float = 0.0
var _impulse_lock_timer: float = 0.0
var _pre_step_velocity: Vector3 = Vector3.ZERO
var _ramp_launched: bool = false
var _hit_player_cooldown: float = 0.0
var _walk_cycle: float = 0.0
var _dead: bool = false


func set_target(target: Player) -> void:
	_player = target


func setup(sand: SandTerrain, player: Player, sound: SoundManager, hp_mult: float = 1.0) -> void:
	_sand = sand
	_player = player
	_sound = sound
	max_hp = clampf(24.0 * hp_mult, 20.0, 30.0)
	hp = max_hp


func _ready() -> void:
	collision_layer = 8
	collision_mask = 15
	floor_max_angle = deg_to_rad(58.0)
	floor_snap_length = 0.35
	floor_stop_on_slope = false

	var col: CollisionShape3D = CollisionShape3D.new()
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 0.62
	col.shape = cap
	col.position = Vector3(0.0, 0.31, 0.0)
	add_child(col)

	_visuals = ArenaModels.build_fodder_bot(self)
	_body_pivot = _visuals.get("pivot") as Node3D
	_core_mat = _visuals.get("core_mat") as StandardMaterial3D
	_legs = _visuals.get("legs", [])

	add_to_group("arena_enemies")
	ArenaModels.update_overhead_bars(_visuals, hp / maxf(max_hp, 1.0), false)


func is_physics_impact_active() -> bool:
	return _impact_active_timer > 0.0 or _ramp_launched


func mark_physics_impact_active(duration: float = 2.4) -> void:
	_impact_active_timer = maxf(_impact_active_timer, duration)


func get_impact_vulnerability() -> float:
	return ArenaPhysicsConfig.fodder_vulnerability


func get_physics_mass() -> float:
	return ArenaPhysicsConfig.fodder_mass


func get_magnetic_response() -> float:
	return ArenaPhysicsConfig.fodder_mag


func get_collision_stiffness() -> float:
	return ArenaPhysicsConfig.fodder_stiffness


func get_pre_collision_velocity() -> Vector3:
	return _pre_step_velocity


func is_armor_intact() -> bool:
	return false


func is_airborne() -> bool:
	return not is_on_floor()


func apply_magnetic_impulse(impulse: Vector3, _source_kind: StringName = &"push") -> void:
	if _dead:
		return
	mark_physics_impact_active(2.5)
	var m: float = get_physics_mass()
	var dv: Vector3 = impulse / maxf(m, 1.0)
	velocity += dv
	_pre_step_velocity = velocity
	if dv.y > 1.2 or not is_on_floor():
		floor_snap_length = 0.0
	if dv.length() >= 1.5:
		_impulse_lock_timer = maxf(_impulse_lock_timer, clampf(0.28 + dv.length() * 0.05, 0.30, 1.05))


func apply_magnetic_force(force: Vector3, delta: float, _source_kind: StringName = &"pull") -> void:
	if _dead:
		return
	mark_physics_impact_active(1.6)
	var m: float = get_physics_mass()
	var dv: Vector3 = (force / maxf(m, 1.0)) * delta
	velocity += dv
	_pre_step_velocity = velocity
	if velocity.y > 0.8:
		floor_snap_length = 0.0
	if dv.length() >= 0.05:
		_impulse_lock_timer = maxf(_impulse_lock_timer, 0.24)


func apply_collision_momentum(new_vel: Vector3, impulse: Vector3, is_body_collision: bool) -> void:
	if _dead:
		return
	if is_body_collision:
		velocity = new_vel
		if is_on_floor() and impulse.length() > 3.5:
			velocity.y = maxf(velocity.y, clampf(impulse.length() * 0.24, 1.8, 4.5))
			floor_snap_length = 0.0
	else:
		velocity = new_vel * 0.65
	_pre_step_velocity = velocity
	if impulse.length() >= 1.5:
		_impulse_lock_timer = maxf(_impulse_lock_timer, 0.45)


func enter_shocked_stun(dur: float = 2.0) -> void:
	_impulse_lock_timer = maxf(_impulse_lock_timer, dur)


func apply_blast_launch(impulse: Vector3) -> void:
	mark_physics_impact_active(2.5)
	velocity += impulse
	_pre_step_velocity = velocity
	floor_snap_length = 0.0
	_impulse_lock_timer = maxf(_impulse_lock_timer, 0.85)


func _physics_process(delta: float) -> void:
	if _dead:
		return
	_impact_active_timer = maxf(_impact_active_timer - delta, 0.0)
	if global_position.y < -10.0:
		_die("跌出战场")
		return

	if _hit_player_cooldown > 0.0:
		_hit_player_cooldown = maxf(_hit_player_cooldown - delta, 0.0)
	if _impulse_lock_timer > 0.0:
		_impulse_lock_timer = maxf(_impulse_lock_timer - delta, 0.0)

	_handle_terrain_interaction(delta)
	_update_ai_and_motion(delta)

	floor_snap_length = 0.0 if (velocity.y > 0.5 or _impulse_lock_timer > 0.0) else 0.35
	_pre_step_velocity = velocity
	move_and_slide()

	if is_on_floor() and _ramp_launched and velocity.y <= 0.5:
		_ramp_launched = false

	_resolve_slide_collisions()
	_animate_legs(delta)
	_check_player_contact()


func _handle_terrain_interaction(delta: float) -> void:
	if _sand == null or not is_instance_valid(_sand) or not _sand.is_within_bounds(global_position):
		return
	var terrain_y: float = _sand.get_height_at_world_pos(global_position)
	var surf_vel: Vector3 = _sand.get_surface_velocity_at_world_pos(global_position)

	if global_position.y < terrain_y - 0.04:
		global_position.y = terrain_y + 0.02
		velocity.y = maxf(velocity.y, 0.0)

	if (surf_vel.x != 0.0 or surf_vel.z != 0.0) and global_position.y <= terrain_y + 0.45:
		velocity.x += surf_vel.x * 4.5 * delta
		velocity.z += surf_vel.z * 4.5 * delta

	if is_on_floor() and _sand.is_powered_at_world_pos(global_position):
		take_damage(18.0 * delta, "高压通电砂地", Vector3.ZERO, true, ArenaVFX.DamageType.ELECTRIC, false)

	# Magnetized ramp launch when moving fast upslope
	var horiz: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var h_spd: float = horiz.length()
	if not _ramp_launched and h_spd >= 6.2:
		var vel_dir: Vector3 = horiz / h_spd
		var probe: Vector3 = global_position + vel_dir * 0.75
		if _sand.is_within_bounds(probe) and (_sand.is_magnetized_at_world_pos(global_position) or _sand.is_magnetized_at_world_pos(probe)):
			var n: Vector3 = _sand.get_normal_at_world_pos(probe)
			if n.y >= 0.52 and n.y <= 0.94 and n.dot(vel_dir) < -0.14:
				var slope: float = acos(clampf(n.y, 0.52, 0.94))
				var launch_y: float = maxf(h_spd * sin(slope) * 1.18 + 2.6, 5.8)
				if velocity.y < launch_y:
					velocity.y = launch_y
					floor_snap_length = 0.0
					_ramp_launched = true
					_impulse_lock_timer = maxf(_impulse_lock_timer, 0.65)


func _update_ai_and_motion(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta

	if _impulse_lock_timer > 0.0:
		var drag: float = 3.2 if is_on_floor() else 0.35
		velocity.x = move_toward(velocity.x, 0.0, drag * delta)
		velocity.z = move_toward(velocity.z, 0.0, drag * delta)
		if _core_mat != null:
			_core_mat.albedo_color = Color(0.42, 0.94, 1.0)
			_core_mat.emission = Color(0.35, 0.92, 1.0)
		return

	if _core_mat != null:
		_core_mat.albedo_color = Color(1.0, 0.62, 0.22)
		_core_mat.emission = Color(1.0, 0.56, 0.18)

	var desired_dir: Vector3 = Vector3.ZERO
	if _player != null and is_instance_valid(_player):
		var to_p: Vector3 = Vector3(_player.global_position.x - global_position.x, 0.0, _player.global_position.z - global_position.z)
		if to_p.length_squared() > 0.04:
			desired_dir = to_p.normalized()

	# Gentle neighbor separation so packs spread cleanly
	var tree: SceneTree = get_tree()
	if tree != null:
		var sep: Vector3 = Vector3.ZERO
		for e: Node in tree.get_nodes_in_group("arena_enemies"):
			if e == self or not (e is Node3D) or not is_instance_valid(e) or e.get("_dead") == true:
				continue
			var diff: Vector3 = global_position - (e as Node3D).global_position
			diff.y = 0.0
			var d2: float = diff.length_squared()
			if d2 > 0.0001 and d2 < 1.15 * 1.15:
				sep += diff.normalized() * (1.15 - sqrt(d2))
		if sep.length_squared() > 0.001:
			desired_dir = (desired_dir + sep * 1.35).normalized()

	if desired_dir != Vector3.ZERO:
		velocity.x = move_toward(velocity.x, desired_dir.x * move_speed, 9.0 * delta)
		velocity.z = move_toward(velocity.z, desired_dir.z * move_speed, 9.0 * delta)
		var yaw: float = atan2(-desired_dir.x, -desired_dir.z)
		rotation.y = lerp_angle(rotation.y, yaw, 8.0 * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)


func _resolve_slide_collisions() -> void:
	for i: int in range(get_slide_collision_count()):
		var col: KinematicCollision3D = get_slide_collision(i)
		var collider: Object = col.get_collider()
		if collider is Node:
			ArenaCollisionPhysics.resolve_collision(self, collider as Node, col.get_normal(), col.get_position(), _sand)
			if _dead:
				return


func _animate_legs(delta: float) -> void:
	var hspeed: float = Vector2(velocity.x, velocity.z).length()
	if hspeed < 0.35 or not is_on_floor():
		return
	_walk_cycle += delta * hspeed * 2.6
	for i: int in range(_legs.size()):
		var leg: Node3D = _legs[i]
		if leg != null:
			var phase: float = _walk_cycle + (PI if i % 2 == 1 else 0.0)
			leg.rotation.x = sin(phase) * 0.24
			leg.rotation.z = signf(leg.position.x) * cos(phase) * 0.12


func _check_player_contact() -> void:
	if _impulse_lock_timer > 0.25 or _player == null or _hit_player_cooldown > 0.0:
		return
	var dx: float = _player.global_position.x - global_position.x
	var dz: float = _player.global_position.z - global_position.z
	var dy: float = absf(_player.global_position.y - global_position.y)
	if dx * dx + dz * dz <= 0.85 * 0.85 and dy <= 1.0:
		_hit_player_cooldown = 2.2
		var away: Vector3 = Vector3(dx, 0.0, dz).normalized()
		if away.length_squared() < 0.01:
			away = Vector3.FORWARD
		player_hit.emit(_player, 2.0, away * 1.8 + Vector3(0.0, 0.6, 0.0))


func on_chunk_impact(_chunk: Node3D, impact_vel: Vector3, is_powered: bool, dmg_mult: float = 1.0) -> void:
	if _dead:
		return
	var dmg: float = (30.0 + impact_vel.length() * 1.5 + (25.0 if is_powered else 0.0)) * dmg_mult
	take_damage(dmg, "磁体砸杀", impact_vel * 0.35, true, ArenaVFX.DamageType.PHYSICAL)


func on_roller_impact(roller_vel: Vector3) -> void:
	if _dead:
		return
	take_damage(45.0, "重球撞杀", roller_vel * 0.8 + Vector3(0.0, 3.5, 0.0), true, ArenaVFX.DamageType.PHYSICAL)


func on_jackal_impact(impact_vel: Vector3) -> void:
	if _dead:
		return
	take_damage(35.0, "磁豺冲撞", impact_vel * 0.6 + Vector3(0.0, 3.0, 0.0), true, ArenaVFX.DamageType.PHYSICAL)


func take_damage(amount: float, kill_tag: String = "击杀", knockback: Vector3 = Vector3.ZERO, _ignore_armor: bool = false, dmg_type: int = ArenaVFX.DamageType.PHYSICAL, show_number: bool = true) -> void:
	if _dead:
		return
	if show_number and amount >= 1.0:
		ArenaVFX.spawn_damage_number(get_parent(), global_position + Vector3(0.0, 1.45, 0.0), amount, dmg_type, amount >= 45.0)
	hp = maxf(hp - amount, 0.0)
	if knockback.length_squared() > 0.01:
		velocity += knockback
		_pre_step_velocity = velocity
		_impulse_lock_timer = maxf(_impulse_lock_timer, 0.45)
	ArenaModels.update_overhead_bars(_visuals, hp / maxf(max_hp, 1.0), false)
	if hp <= 0.0:
		_die(kill_tag)


func _die(kill_tag: String) -> void:
	if _dead:
		return
	_dead = true
	ArenaVFX.spawn_shockwave_ring(get_parent(), global_position + Vector3(0.0, 0.3, 0.0), 1.8, Color(1.0, 0.56, 0.22), 0.25)
	died.emit(self, global_position, kill_tag, 8, 0.42)
	queue_free()
