class_name ArenaRoller
extends RigidBody3D

signal died(enemy: Node3D, world_pos: Vector3, kill_tag: String, crystal_value: int, sand_vol: float)
signal player_hit(target: Player, damage: float, knockback: Vector3)

enum State {
	ROLLING,
	TRAPPED,
	RICOCHET_AIRBORNE,
}

@export var arena_half_extent: float = 22.0
@export var max_hp: float = 200.0
@export var sphere_radius: float = 1.12

var hp: float = 200.0
var current_state: State = State.ROLLING
var last_launch_info: Dictionary = {}

var _pre_step_velocity: Vector3 = Vector3.ZERO
var _impact_active_timer: float = 0.0
var _impulse_lock_timer: float = 0.0
var _has_pending_vel_override: bool = false
var _pending_vel_override: Vector3 = Vector3.ZERO
var _shock_timer: float = 0.0

var _sand: SandTerrain
var _player: Player
var _sound: SoundManager
var _visuals: Dictionary = {}
var _spin_root: Node3D
var _core_mat: StandardMaterial3D

var _ricochet_timer: float = 0.0
var _ramp_flight_active: bool = false
var _ramp_flight_grace: float = 0.0
var _trap_escape_timer: float = 0.0
var _trap_label_timer: float = 0.0
var _hit_player_cooldown: float = 0.0
var _elec_cooldown: float = 0.0
var _peak_recent_y: float = 0.0
var _peak_decay_timer: float = 0.0
var _dead: bool = false


func is_physics_impact_active() -> bool:
	return _impact_active_timer > 0.0 or current_state == State.RICOCHET_AIRBORNE


func mark_physics_impact_active(duration: float = 2.4) -> void:
	_impact_active_timer = maxf(_impact_active_timer, duration)


func get_impact_vulnerability() -> float:
	return ArenaPhysicsConfig.roller_vulnerability


func get_physics_mass() -> float:
	return ArenaPhysicsConfig.roller_mass


func get_magnetic_response() -> float:
	return ArenaPhysicsConfig.roller_mag


func get_collision_stiffness() -> float:
	return ArenaPhysicsConfig.roller_stiffness


func get_pre_collision_velocity() -> Vector3:
	return _pre_step_velocity


func is_armor_intact() -> bool:
	return false


func is_airborne() -> bool:
	return not is_instance_valid(_sand) or not _sand.is_within_bounds(global_position) or global_position.y > _sand.get_height_at_world_pos(global_position) + sphere_radius + 0.45


func apply_magnetic_impulse(impulse: Vector3, _source_kind: StringName = &"push") -> void:
	if _dead:
		return
	mark_physics_impact_active(2.5)
	sleeping = false
	var dv: Vector3 = impulse / maxf(get_physics_mass(), 1.0)
	linear_velocity += dv
	_pre_step_velocity = linear_velocity
	if _has_pending_vel_override:
		_pending_vel_override += dv
		_pre_step_velocity = _pending_vel_override
	if dv.length() >= 1.2:
		_impulse_lock_timer = maxf(_impulse_lock_timer, clampf(0.30 + dv.length() * 0.05, 0.30, 1.0))


func apply_magnetic_force(force: Vector3, delta: float, _source_kind: StringName = &"pull") -> void:
	if _dead:
		return
	mark_physics_impact_active(1.6)
	sleeping = false
	var dv: Vector3 = (force / maxf(get_physics_mass(), 1.0)) * delta
	linear_velocity += dv
	_pre_step_velocity = linear_velocity
	if _has_pending_vel_override:
		_pending_vel_override += dv
		_pre_step_velocity = _pending_vel_override
	_impulse_lock_timer = maxf(_impulse_lock_timer, 0.20)


func apply_collision_momentum(new_vel: Vector3, _impulse: Vector3, is_body_collision: bool) -> void:
	if is_body_collision:
		_pending_vel_override = new_vel
		_has_pending_vel_override = true
	_pre_step_velocity = new_vel


func break_armor_from_impact(_impact_pos: Vector3, _normal: Vector3) -> void:
	pass


func enter_shocked_stun(dur: float = 2.0) -> void:
	_shock_timer = maxf(_shock_timer, dur)


func set_target(target: Player) -> void:
	_player = target


func setup(sand: SandTerrain, player: Player, sound: SoundManager, hp_mult: float = 1.0) -> void:
	_sand = sand
	_player = player
	_sound = sound
	max_hp = 200.0 * hp_mult
	hp = max_hp


func _ready() -> void:
	collision_layer = 8
	collision_mask = 15
	mass = ArenaPhysicsConfig.roller_mass
	can_sleep = false
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 6
	linear_damp = 0.14
	angular_damp = 0.25

	var phys: PhysicsMaterial = PhysicsMaterial.new()
	phys.friction = 0.72
	phys.bounce = 0.32
	physics_material_override = phys

	var col: CollisionShape3D = CollisionShape3D.new()
	var sp: SphereShape3D = SphereShape3D.new()
	sp.radius = sphere_radius
	col.shape = sp
	add_child(col)

	_visuals = ArenaModels.build_heavy_roller(self, sphere_radius)
	_spin_root = _visuals.get("spin_root") as Node3D
	_core_mat = _visuals.get("core_mat") as StandardMaterial3D

	# Keep overhead HP bar upright by detaching its rotation from RigidBody tumbling via script
	var bar_rig: Node3D = _visuals.get("bar_rig") as Node3D
	if bar_rig != null:
		bar_rig.top_level = true

	add_to_group("arena_enemies")
	_peak_recent_y = global_position.y


func _physics_process(delta: float) -> void:
	if _dead:
		return
	_impact_active_timer = maxf(_impact_active_timer - delta, 0.0)
	if global_position.y < -10.0:
		_die("跌出战场")
		return

	var bar_rig: Node3D = _visuals.get("bar_rig") as Node3D
	if bar_rig != null and is_instance_valid(bar_rig):
		bar_rig.global_position = global_position + Vector3(0.0, sphere_radius + 0.95, 0.0)

	if _hit_player_cooldown > 0.0:
		_hit_player_cooldown = maxf(_hit_player_cooldown - delta, 0.0)
	if _elec_cooldown > 0.0:
		_elec_cooldown = maxf(_elec_cooldown - delta, 0.0)
	if _ramp_flight_grace > 0.0:
		_ramp_flight_grace = maxf(_ramp_flight_grace - delta, 0.0)

	_impulse_lock_timer = maxf(_impulse_lock_timer - delta, 0.0)
	_shock_timer = maxf(_shock_timer - delta, 0.0)
	_handle_sand_physics_and_traps(delta)
	_update_state_machine(delta)
	_check_player_contact()


func _handle_sand_physics_and_traps(delta: float) -> void:
	if _sand == null or not is_instance_valid(_sand) or not _sand.is_within_bounds(global_position):
		return

	var terrain_y: float = _sand.get_height_at_world_pos(global_position)
	if global_position.y < terrain_y + sphere_radius - 0.02 and (not _ramp_flight_active or linear_velocity.y <= 0.0):
		sleeping = false
		global_position.y = terrain_y + sphere_radius + 0.01
		linear_velocity.y = maxf(linear_velocity.y, 0.0)
		_end_ramp_flight()

	if terrain_y >= _peak_recent_y:
		_peak_recent_y = terrain_y
		_peak_decay_timer = 0.55
	else:
		_peak_decay_timer -= delta
		if _peak_decay_timer <= 0.0:
			_peak_recent_y = terrain_y

	var grounded: bool = global_position.y <= terrain_y + sphere_radius + 0.42

	# Crushes ordinary low loose sand effortlessly
	if grounded and current_state == State.ROLLING:
		_sand.crush_loose_sand(global_position, 1.9, 1.5, 6.8, delta)

	# Electrified sand conduction damage
	if grounded and _elec_cooldown <= 0.0 and _sand.is_powered_at_world_pos(global_position):
		_elec_cooldown = 0.85
		if get_tree() != null:
			var best_p: Node = null
			var best_d2: float = 1e9
			for p: Node in get_tree().get_nodes_in_group("arena_pylons"):
				if p is Node3D and is_instance_valid(p) and not p.is_queued_for_deletion():
					var d2: float = (p as Node3D).global_position.distance_squared_to(global_position)
					if d2 < best_d2:
						best_d2 = d2
						best_p = p
			if best_p != null and best_p.has_method("consume_use"):
				best_p.call("consume_use", 1)
		ArenaVFX.spawn_lightning_arc(get_parent(), global_position - Vector3(0.0, sphere_radius, 0.0), global_position + Vector3(0.0, 0.6, 0.0))
		take_damage(42.0, "高压通电砂地", Vector3.ZERO, true, ArenaVFX.DamageType.ELECTRIC)

	# Pit depth ring check for Counterplay A: Demagnetize / Bomb collapse pit trap
	var pit_rim_delta: float = _compute_pit_rim_delta(terrain_y)
	var active_collapse_drop: float = (_peak_recent_y - terrain_y) if (not _sand.is_magnetized_at_world_pos(global_position) and _sand.has_active_sand and _sand.active_collapse_intensity > 0.12) else 0.0

	if current_state == State.ROLLING and grounded:
		if pit_rim_delta >= 1.10 or active_collapse_drop >= 0.55:
			_enter_trapped()
			return

	# Counterplay B: Steep magnetized ramp ricochet launch
	if current_state == State.ROLLING and grounded:
		var horiz_v: Vector3 = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
		var horiz_spd: float = horiz_v.length()
		if horiz_spd >= 4.2:
			var dir: Vector3 = horiz_v / horiz_spd
			var probe: Vector3 = global_position + dir * 1.45
			if _sand.is_within_bounds(probe) and _sand.is_magnetized_at_world_pos(probe):
				var n: Vector3 = _sand.get_normal_at_world_pos(probe)
				var ahead_h: float = _sand.get_height_at_world_pos(probe)
				if (1.0 - n.y) >= 0.16 and (ahead_h - terrain_y) >= 0.42:
					_launch_ramp_ricochet(dir, n, horiz_spd)


func _compute_pit_rim_delta(center_h: float) -> float:
	if _sand == null:
		return 0.0
	var rim_sum: float = 0.0
	var count: int = 0
	for k: int in range(8):
		var ang: float = float(k) * TAU / 8.0
		var p: Vector3 = global_position + Vector3(cos(ang) * 2.6, 0.0, sin(ang) * 2.6)
		if _sand.is_within_bounds(p):
			rim_sum += _sand.get_height_at_world_pos(p)
			count += 1
	if count == 0:
		return 0.0
	return (rim_sum / float(count)) - center_h


func _launch_ramp_ricochet(approach_dir: Vector3, ramp_normal: Vector3, approach_speed: float) -> void:
	mark_physics_impact_active(3.0)
	var slope_out: Vector3 = Vector3(ramp_normal.x, 0.0, ramp_normal.z)
	var base_dir: Vector3 = (approach_dir * 0.75 + slope_out * 0.55).normalized()
	if base_dir.length_squared() < 0.01:
		base_dir = approach_dir

	var launch_spd: float = clampf(approach_speed * 1.42, 13.0, 21.0)
	var launch_vy: float = clampf(7.8 + approach_speed * 0.40, 7.8, 12.8)
	var raw_vel: Vector3 = Vector3(base_dir.x * launch_spd, launch_vy, base_dir.z * launch_spd)
	var g_val: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	var assist: Dictionary = BallisticAssist.solve_assist_velocity(global_position, raw_vel, g_val, self, _sand, get_tree(), 19.0)
	last_launch_info = assist.duplicate()
	last_launch_info["raw_vel"] = raw_vel
	linear_velocity = assist["velocity"]
	# Override body and default world damping for the ballistic portion of the ricochet.
	_ramp_flight_active = true
	_ramp_flight_grace = 0.16
	linear_damp_mode = DAMP_MODE_REPLACE
	linear_damp = 0.0

	current_state = State.RICOCHET_AIRBORNE
	_ricochet_timer = 2.6
	_update_core_visual()
	ArenaVFX.spawn_shockwave_ring(get_parent(), global_position, 3.2, Color(1.0, 0.72, 0.22), 0.35)
	if _sound != null:
		_sound.play_throw()


func _end_ramp_flight() -> void:
	if _ramp_flight_active:
		_ramp_flight_active = false
		linear_damp_mode = DAMP_MODE_COMBINE
		linear_damp = 0.14


func _enter_trapped() -> void:
	current_state = State.TRAPPED
	_trap_escape_timer = 0.0
	_trap_label_timer = 0.2
	_update_core_visual()
	if _sound != null:
		_sound.play_jackal_stun()


func _update_state_machine(delta: float) -> void:
	match current_state:
		State.TRAPPED:
			if _impulse_lock_timer <= 0.0:
				linear_velocity.x *= maxf(1.0 - 7.0 * delta, 0.0)
				linear_velocity.z *= maxf(1.0 - 7.0 * delta, 0.0)
				angular_velocity *= maxf(1.0 - 6.0 * delta, 0.0)

			_trap_label_timer -= delta
			var dps: float = 8.0
			take_damage(dps * delta, "流沙陷坑困杀", Vector3.ZERO, true, ArenaVFX.DamageType.EXPLOSIVE, false)
			if _trap_label_timer <= 0.0 and not _dead:
				_trap_label_timer = 0.9
				ArenaVFX.spawn_damage_number(get_parent(), global_position + Vector3(0.0, 2.1, 0.0), 24.0, ArenaVFX.DamageType.EXPLOSIVE, false)

			if _sand != null and is_instance_valid(_sand):
				var rim: float = _compute_pit_rim_delta(_sand.get_height_at_world_pos(global_position))
				if rim < 0.42:
					_trap_escape_timer += delta
					if _trap_escape_timer >= 1.2:
						current_state = State.ROLLING
						_update_core_visual()
				else:
					_trap_escape_timer = 0.0

		State.RICOCHET_AIRBORNE:
			_ricochet_timer -= delta
			if _ricochet_timer <= 0.0:
				_end_ramp_flight()
				current_state = State.ROLLING
				_update_core_visual()

		State.ROLLING:
			if _shock_timer > 0.0 or _impulse_lock_timer > 0.0:
				return
			var avoidance := Vector3.ZERO
			for axis in [Vector3.AXIS_X, Vector3.AXIS_Z]:
				var outward: float = signf(global_position[axis])
				var speed: float = linear_velocity[axis] * outward
				if speed > 0.0:
					var proximity := smoothstep(arena_half_extent - 2.8, arena_half_extent, absf(global_position[axis]))
					avoidance[axis] -= outward * proximity * (16.0 + speed * 2.0)
			for other in get_tree().get_nodes_in_group("arena_enemies"):
				if other is ArenaRoller and other != self:
					var away: Vector3 = global_position - other.global_position
					away.y = 0.0
					var distance := away.length()
					if distance < 3.6:
						avoidance += away.normalized() * (3.6 - distance) * 4.0
			apply_central_force(avoidance * mass)
			if _player != null and is_instance_valid(_player):
				var to_p: Vector3 = Vector3(_player.global_position.x - global_position.x, 0.0, _player.global_position.z - global_position.z)
				if to_p.length_squared() > 0.1:
					var dir: Vector3 = to_p.normalized()
					var cur_horiz: Vector3 = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
					if cur_horiz.dot(dir) < 9.5:
						apply_central_force(dir * mass * 15.5)
					apply_torque(Vector3(dir.z, 0.0, -dir.x) * mass * 4.5 * delta * 60.0)


func sync_physics_config() -> void:
	mass = ArenaPhysicsConfig.roller_mass


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if mass != ArenaPhysicsConfig.roller_mass:
		sync_physics_config()
	for i: int in range(state.get_contact_count()):
		if _dead:
			break
		var collider: Object = state.get_contact_collider_object(i)
		var normal := state.get_contact_local_normal(i)
		var contact_pos := state.get_contact_collider_position(i)
		if collider is Node3D and not (collider is StaticBody3D):
			if normal.dot(global_position - (collider as Node3D).global_position) < 0.0:
				normal = -normal
		if _ramp_flight_grace <= 0.0:
			_end_ramp_flight()
		if collider is MagnetConstruct:
			_check_construct_ramp(collider)
		if collider is Node:
			ArenaCollisionPhysics.resolve_collision(self, collider as Node, normal, contact_pos, _sand)
	if _has_pending_vel_override:
		state.linear_velocity = _pending_vel_override
		_has_pending_vel_override = false
	_pre_step_velocity = state.linear_velocity


func _check_construct_ramp(mc: MagnetConstruct) -> void:
	if mc.get_construct_kind() == MagnetConstruct.Kind.RAMP and current_state == State.ROLLING:
		var horiz_v: Vector3 = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
		var horiz_spd: float = horiz_v.length()
		if horiz_spd >= 3.5:
			var r_info: Dictionary = mc.get_ramp_launch_info()
			var ramp_dir: Vector3 = r_info.get("dir", horiz_v / horiz_spd)
			var ramp_n: Vector3 = r_info.get("normal", Vector3.UP)
			if ramp_dir.dot(horiz_v / horiz_spd) > 0.15:
				_launch_ramp_ricochet(ramp_dir, ramp_n, maxf(horiz_spd, 6.0))


func _check_player_contact() -> void:
	if current_state == State.TRAPPED or _player == null or _hit_player_cooldown > 0.0:
		return
	if linear_velocity.length() < 3.0 and current_state != State.RICOCHET_AIRBORNE:
		return
	var dist: float = global_position.distance_to(_player.global_position + Vector3(0.0, 0.85, 0.0))
	if dist <= sphere_radius + 0.72:
		_hit_player_cooldown = 1.15
		var away: Vector3 = Vector3(_player.global_position.x - global_position.x, 0.0, _player.global_position.z - global_position.z).normalized()
		player_hit.emit(_player, 22.0, away * 10.5 + Vector3(0.0, 3.2, 0.0))


func on_chunk_impact(_chunk: Node3D, impact_vel: Vector3, is_powered: bool, dmg_mult: float = 1.0) -> void:
	if _dead:
		return
	var chunk_ref: MagnetSandChunk = _chunk as MagnetSandChunk
	var sonic: bool = chunk_ref != null and chunk_ref.is_sonic_launch
	var absorbed: float = chunk_ref.absorbed_energy if chunk_ref != null else 0.0
	var base: float = (52.0 if not is_powered else 88.0) + (lerpf(40.0, 75.0, absorbed) if absorbed >= 0.25 else 0.0)
	if current_state == State.TRAPPED:
		base *= 1.5
	var dmg: float = base * dmg_mult
	var kill_tag: String = "带电磁体击杀" if is_powered else "磁体砸杀"
	if absorbed >= 0.25 and sonic:
		kill_tag = "💥 音爆过载击杀"
	elif absorbed >= 0.25:
		kill_tag = "🔥 吸能反击"
	elif sonic:
		kill_tag = "⚡ 音爆穿甲击杀"
	if sonic or absorbed >= 0.25:
		var push_xz: Vector3 = Vector3(impact_vel.x, 0.0, impact_vel.z)
		var push_dir: Vector3 = push_xz.normalized() if push_xz.length_squared() > 0.01 else Vector3.FORWARD
		apply_blast_launch(push_dir * 9.5 + Vector3(0.0, 6.5, 0.0))
	if _sound != null:
		if is_powered or sonic or absorbed >= 0.25:
			_sound.play_electric_zap()
		else:
			_sound.play_armor_break()
	var dmg_type: int = ArenaVFX.DamageType.EXPLOSIVE if absorbed >= 0.25 else (ArenaVFX.DamageType.ELECTRIC if is_powered else ArenaVFX.DamageType.PHYSICAL)
	take_damage(dmg, kill_tag, impact_vel * 0.25, true, dmg_type)


func on_jackal_impact(jackal_vel: Vector3) -> void:
	if _dead:
		return
	take_damage(95.0, "豺狼飞撞连锁", Vector3(jackal_vel.x * 0.4, 4.0, jackal_vel.z * 0.4), true, ArenaVFX.DamageType.PHYSICAL)


func apply_blast_launch(impulse: Vector3) -> void:
	mark_physics_impact_active(2.5)
	linear_velocity += Vector3(impulse.x * 1.1, maxf(impulse.y * 1.25, 7.5), impulse.z * 1.1)
	current_state = State.RICOCHET_AIRBORNE
	_ricochet_timer = 2.4
	_update_core_visual()


func take_damage(amount: float, kill_tag: String = "击杀", knockback: Vector3 = Vector3.ZERO, _ignore_armor: bool = false, dmg_type: int = ArenaVFX.DamageType.PHYSICAL, show_number: bool = true) -> void:
	if _dead:
		return
	var mult: float = 1.5 if current_state == State.TRAPPED and kill_tag != "流沙陷坑困杀" else 1.0
	var actual: float = amount * mult
	if show_number and actual >= 1.0:
		ArenaVFX.spawn_damage_number(get_parent(), global_position + Vector3(0.0, 2.25, 0.0), actual, dmg_type, actual >= 95.0)
	hp = maxf(hp - actual, 0.0)
	if knockback.length_squared() > 0.01:
		linear_velocity += knockback * 0.35
	ArenaModels.update_overhead_bars(_visuals, hp / maxf(max_hp, 1.0), false)
	if hp <= 0.0:
		_die(kill_tag)


func _update_core_visual() -> void:
	if _core_mat == null:
		return
	match current_state:
		State.ROLLING:
			_core_mat.albedo_color = Color(1.0, 0.54, 0.14)
			_core_mat.emission = Color(1.0, 0.50, 0.12)
			_core_mat.emission_energy_multiplier = 2.5
		State.TRAPPED:
			_core_mat.albedo_color = Color(1.0, 0.22, 0.12)
			_core_mat.emission = Color(1.0, 0.18, 0.10)
			_core_mat.emission_energy_multiplier = 4.6
		State.RICOCHET_AIRBORNE:
			_core_mat.albedo_color = Color(0.32, 0.92, 1.0)
			_core_mat.emission = Color(0.28, 0.90, 1.0)
			_core_mat.emission_energy_multiplier = 4.0


func _die(kill_tag: String) -> void:
	if _dead:
		return
	_dead = true
	ArenaVFX.spawn_shockwave_ring(get_parent(), global_position, 4.2, Color(1.0, 0.52, 0.18), 0.40)
	if _sound != null:
		_sound.play_explosion()
	died.emit(self, global_position, kill_tag, 38, 2.4)
	queue_free()
