class_name ArenaFodder
extends CharacterBody3D

signal died(enemy: Node3D, world_pos: Vector3, kill_tag: String, crystal_value: int, sand_vol: float)
signal player_hit(target: Player, damage: float, knockback: Vector3)

enum Archetype { LIGHT = 0, HEAVY = 1, FLYING = 2 }

@export_enum("Light", "Heavy", "Flying") var archetype: int = Archetype.LIGHT
@export var physics_mass: float = 18.0
@export var magnetic_response: float = 1.35
@export var impact_vulnerability: float = 1.20
@export var impact_damage_scale: float = 0.85
@export var impact_speed_threshold: float = 8.0
@export var fall_damage_threshold: float = 10.5
@export var magnet_unstable_speed: float = 10.5
@export var magnet_detonate_speed: float = 16.5
@export var flying_hover_height: float = 3.8

@export var max_hp: float = 24.0
@export var move_speed: float = 5.0
@export var gravity: float = 22.0

var hp: float = 24.0

var _sound: SoundManager
var _configured := false
var _impact_damage_cd: Dictionary = {}
var _hover_phase := 0.0
var _core_color: Color
var _sand: SandTerrain
const BuildEvents = preload("res://scripts/equipment/BuildEventBus.gd")
const BuildContext = preload("res://scripts/equipment/BuildEventContext.gd")
var _last_impact_magnet_state := -1
var _last_impact_magnet_time := -2501
var _player: Player
var _visuals: Dictionary = {}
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


func setup(sand: SandTerrain, player: Player, sound: SoundManager, hp_mult = 1.0, kind = Archetype.LIGHT) -> void:
	_sand = sand
	_player = player
	_sound = sound
	apply_archetype_defaults(kind)
	max_hp *= float(hp_mult)
	if kind == Archetype.LIGHT:
		max_hp = clampf(max_hp, 20.0, 30.0)
	hp = max_hp
	_configured = true


func apply_archetype_defaults(kind: int) -> void:
	archetype = kind
	var stats := _archetype_stats()
	max_hp = stats[0]
	move_speed = stats[1]
	physics_mass = stats[2]
	magnetic_response = stats[3]
	impact_vulnerability = stats[4]
	impact_damage_scale = stats[5]


func _archetype_stats() -> Array[float]:
	match archetype:
		Archetype.HEAVY:
			return [72.0, 3.1, 58.0, 0.85, 0.75, 2.15]
		Archetype.FLYING:
			return [20.0, 6.2, 14.0, 1.45, 1.30, 0.80]
	return [24.0, 5.0, 18.0, 1.35, 1.20, 0.85]


func _ready() -> void:
	if not _configured:
		# Leave Inspector values that differ from the script defaults in place.
		var stats := _archetype_stats()
		if max_hp == 24.0:
			max_hp = stats[0]
		if move_speed == 5.0:
			move_speed = stats[1]
		if physics_mass == 18.0:
			physics_mass = stats[2]
		if magnetic_response == 1.35:
			magnetic_response = stats[3]
		if impact_vulnerability == 1.20:
			impact_vulnerability = stats[4]
		if impact_damage_scale == 0.85:
			impact_damage_scale = stats[5]
		hp = max_hp
	add_to_group("arena_enemies")
	collision_layer = 8
	collision_mask = 15
	floor_max_angle = deg_to_rad(58.0)
	floor_snap_length = 0.35
	floor_stop_on_slope = false

	var col: CollisionShape3D = CollisionShape3D.new()
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 0.62
	match archetype:
		Archetype.HEAVY:
			cap.height = 1.12
			cap.radius = 0.55
		Archetype.FLYING:
			cap.height = 0.68
			cap.radius = 0.34
	col.shape = cap
	col.position = Vector3.UP * cap.height * 0.5
	add_child(col)

	if DisplayServer.get_name() == "headless":
		return
	match archetype:
		Archetype.HEAVY:
			_visuals = ArenaModels.build_heavy_beetle(self)
		Archetype.FLYING:
			_visuals = ArenaModels.build_flying_wasp(self)
		_:
			_visuals = ArenaModels.build_fodder_bot(self)
	_core_mat = _visuals.get("core_mat") as StandardMaterial3D
	_legs = _visuals.get("legs", [])

	_core_color = _core_mat.emission
	refresh_health_display()


func is_physics_impact_active() -> bool:
	return _impact_active_timer > 0.0 or _ramp_launched


func mark_physics_impact_active(duration: float = 2.4) -> void:
	_impact_active_timer = maxf(_impact_active_timer, duration)


func get_impact_vulnerability() -> float:
	return impact_vulnerability


func get_physics_mass() -> float:
	return physics_mass


func get_magnetic_response() -> float:
	return magnetic_response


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
	velocity = (velocity + dv).limit_length(48.0)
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
	velocity = (velocity + dv).limit_length(48.0)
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
		if velocity.y > 0.5:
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
	for key: Variant in _impact_damage_cd.keys():
		_impact_damage_cd[key] -= delta
		if _impact_damage_cd[key] <= 0.0:
			_impact_damage_cd.erase(key)
	if global_position.y < -25.0:
		_die("跌出战场")
		return

	if _hit_player_cooldown > 0.0:
		_hit_player_cooldown = maxf(_hit_player_cooldown - delta, 0.0)
	if _impulse_lock_timer > 0.0:
		_impulse_lock_timer = maxf(_impulse_lock_timer - delta, 0.0)

	_handle_terrain_interaction(delta)
	if _dead:
		return
	_update_ai_and_motion(delta)

	floor_snap_length = 0.0 if (velocity.y > 0.5 or _impulse_lock_timer > 0.0 or archetype == Archetype.FLYING or _ramp_launched) else 0.35
	_pre_step_velocity = velocity
	move_and_slide()

	if is_on_floor() and _ramp_launched and velocity.y <= 0.5:
		_ramp_launched = false

	_resolve_slide_collisions()
	if not _dead:
		_animate_legs(delta)
		_check_player_contact()


func _handle_terrain_interaction(delta: float) -> void:
	if _sand == null or not is_instance_valid(_sand) or not _sand.is_within_bounds(global_position):
		return
	var terrain_y: float = _sand.get_height_at_world_pos(global_position)
	var surf_vel := Vector3.ZERO
	if _sand.has_method("get_surface_velocity_at_world_pos"):
		surf_vel = _sand.call("get_surface_velocity_at_world_pos", global_position)

	if global_position.y < terrain_y - 0.04 and velocity.y > -fall_damage_threshold:
		global_position.y = terrain_y + 0.02
		velocity.y = maxf(velocity.y, 0.0)

	if (surf_vel.x != 0.0 or surf_vel.z != 0.0) and global_position.y <= terrain_y + 0.45:
		velocity.x += surf_vel.x * 4.5 * delta
		velocity.z += surf_vel.z * 4.5 * delta

	if is_on_floor() and _sand.has_method("is_powered_at_world_pos") and bool(_sand.call("is_powered_at_world_pos", global_position)):
		take_damage(18.0 * delta, "高压通电砂地", Vector3.ZERO, true, ArenaVFX.DamageType.ELECTRIC, false)

	# Magnetized ramp launch when moving fast upslope
	var horiz: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var h_spd: float = horiz.length()
	if (is_on_floor() or global_position.y <= terrain_y + 0.65) and not _ramp_launched and h_spd >= 5.5:
		var vel_dir: Vector3 = horiz / h_spd
		var probe: Vector3 = global_position + vel_dir * 0.75
		if _sand.is_within_bounds(probe) and (_sand.is_magnetized_at_world_pos(global_position) or _sand.is_magnetized_at_world_pos(probe)):
			var n: Vector3 = _sand.get_normal_at_world_pos(probe)
			if n.y >= 0.68 and n.y <= 0.94 and n.dot(vel_dir) < -0.14:
				var slope: float = acos(clampf(n.y, 0.68, 0.94))
				var launch_y: float = maxf(h_spd * sin(slope) * 1.18 + 2.6, 5.8)
				if velocity.y < launch_y:
					velocity.y = launch_y
					floor_snap_length = 0.0
					_ramp_launched = true
					mark_physics_impact_active(2.4)
					_impulse_lock_timer = maxf(_impulse_lock_timer, 0.65)


func _update_ai_and_motion(delta: float) -> void:
	var ballistic := _impulse_lock_timer > 0.0 or (is_physics_impact_active() and not is_on_floor())
	if not is_on_floor() and (archetype != Archetype.FLYING or ballistic):
		velocity.y -= gravity * delta

	if ballistic:
		var drag: float = 3.2 if is_on_floor() else 0.35
		velocity.x = move_toward(velocity.x, 0.0, drag * delta)
		velocity.z = move_toward(velocity.z, 0.0, drag * delta)
		if _core_mat != null:
			_core_mat.albedo_color = Color(0.42, 0.94, 1.0)
			_core_mat.emission = Color(0.35, 0.92, 1.0)
		return

	if _core_mat != null:
		_core_mat.albedo_color = _core_color
		_core_mat.emission = _core_color

	var desired_dir: Vector3 = Vector3.ZERO
	if _player != null and is_instance_valid(_player):
		var to_p: Vector3 = Vector3(_player.global_position.x - global_position.x, 0.0, _player.global_position.z - global_position.z)
		if to_p.length_squared() > 0.04:
			desired_dir = to_p.normalized()

	if archetype == Archetype.FLYING and is_instance_valid(_sand):
		_hover_phase += delta * 4.0
		# Look ahead so the hover controller climbs approaching ridges.
		var ahead := global_position + desired_dir * move_speed * 0.35
		var ground := maxf(_sand.get_height_at_world_pos(global_position), _sand.get_height_at_world_pos(ahead))
		var hover_y := ground + flying_hover_height
		if is_instance_valid(_player):
			hover_y = maxf(hover_y, _player.global_position.y + 0.4)
		hover_y += sin(_hover_phase) * 0.24
		velocity.y = move_toward(velocity.y, clampf((hover_y - global_position.y) * 3.0, -move_speed, move_speed), 24.0 * delta)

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
	var incident := _pre_step_velocity
	var active := is_physics_impact_active()
	for i: int in range(get_slide_collision_count()):
		var col := get_slide_collision(i)
		var collider := col.get_collider()
		if not is_instance_valid(collider):
			continue
		var normal := col.get_normal()
		var contact := col.get_position()
		var id := collider.get_instance_id()
		if _impact_damage_cd.has(id):
			continue
		if active and collider.has_method("take_fodder_impact"):
			var speed := maxf(incident.dot(-normal), 0.0)
			if speed >= 12.0 and incident.length() >= 12.0:
				collider.take_fodder_impact(speed, physics_mass, contact)
				velocity = incident.bounce(normal) * 0.35
				_impact_damage_cd[id] = 0.75
				_impact_effect(contact, normal, speed, Color(1.0, 0.72, 0.24), true)
				return
		if collider is ArenaFodder:
			var other := collider as ArenaFodder
			if other._dead:
				continue
			var closing := maxf((incident - other._pre_step_velocity).dot(-normal), 0.0)
			if closing >= impact_speed_threshold and (active or other.is_physics_impact_active()):
				# Use the body driving the contact as the damage source, independent of tick order.
				if other.is_physics_impact_active() and (not active or other._pre_step_velocity.dot(normal) > incident.dot(-normal)):
					other._transfer_impact(self, other._pre_step_velocity, -normal, contact, closing)
				else:
					_transfer_impact(other, incident, normal, contact, closing)
				return
			var separation := Vector3(normal.x, 0.0, normal.z)
			if separation.length_squared() > 0.001:
				velocity += separation.normalized() * 1.6
			continue
		if not (collider is StaticBody3D) or (not active and -incident.y < fall_damage_threshold):
			continue
		if _resolve_surface_impact(collider, contact, normal, incident, active):
			_impact_damage_cd[id] = 0.18
			return


func _transfer_impact(other: ArenaFodder, incident: Vector3, normal: Vector3, contact: Vector3, closing: float) -> void:
	var m1 := maxf(physics_mass, 1.0)
	var m2 := maxf(other.get_physics_mass(), 1.0)
	var delivered := m1 / (m1 + m2)
	var recoil := m2 / (m1 + m2)
	var dv_self := normal * (1.68 * closing * recoil)
	var dv_other := -normal * (1.68 * closing * delivered)
	_impact_damage_cd[other.get_instance_id()] = 0.18
	other._impact_damage_cd[get_instance_id()] = 0.18
	apply_collision_momentum((incident + dv_self).limit_length(48.0), dv_self, true)
	other.apply_collision_momentum((other._pre_step_velocity + dv_other).limit_length(48.0), dv_other, true)
	mark_physics_impact_active(2.2)
	other.mark_physics_impact_active(2.2)
	var energy := closing * impact_damage_scale * ArenaPhysicsConfig.impact_damage_mult
	other.take_damage(energy * delivered * other.get_impact_vulnerability(), "动能撞击")
	take_damage(energy * recoil * impact_vulnerability, "动能反冲")
	_impact_effect(contact, normal, closing, Color(1.0, 0.71, 0.42), true)
	if is_instance_valid(_player):
		_player.notify_hitmarker(clampf(closing / 20.0, 0.4, 1.0), false, other._dead)


func _resolve_surface_impact(collider: Object, contact: Vector3, normal: Vector3, incident: Vector3, active: bool) -> bool:
	var speed := maxf(-incident.dot(normal), 0.0)
	var damage := speed * impact_damage_scale * impact_vulnerability * ArenaPhysicsConfig.impact_damage_mult
	var host := get_parent()
	if is_instance_valid(_sand) and (collider == _sand or collider is SandTerrain.SculptedMagnetBody):
		var state := _sand.get_build_magnet_state(contact, collider)
		if active and speed >= impact_speed_threshold * 0.85 and is_instance_valid(_player) and (collider != _sand or _sand.find_raised_magnet_pos(contact, 1.6).is_finite()):
			var now := Time.get_ticks_msec()
			var ctx := BuildContext.new()
			ctx.player = _player
			ctx.sand = _sand
			ctx.sound = _sound
			ctx.enemy = self
			ctx.pos = contact
			ctx.normal = normal
			ctx.velocity = incident
			ctx.magnet_state = state
			ctx.prev_magnet_state = _last_impact_magnet_state if now - _last_impact_magnet_time <= 2500 else -1
			_last_impact_magnet_state = state
			_last_impact_magnet_time = now
			_player.get_build_event_bus().dispatch(BuildEvents.HOOK_ON_ENEMY_IMPACT, ctx)
		if state == 3 and active and speed >= impact_speed_threshold * 0.75:
			velocity = (incident.bounce(normal) * 1.85 + normal * 12.0 + Vector3.UP * 10.0).limit_length(66.0)
			mark_physics_impact_active(2.2)
			_impulse_lock_timer = maxf(_impulse_lock_timer, 0.60)
			floor_snap_length = 0.0
			_impact_effect(contact, normal, speed, Color(0.95, 0.24, 0.88), true, false)
			ArenaVFX.spawn_repulsor_bounce(host, contact, normal, Color(0.95, 0.24, 0.88), 0.36)
			take_damage(damage * 0.20, "斥力抛射")
			return true
		if state == 1:
			if speed >= impact_speed_threshold * 0.85:
				velocity = incident.slide(normal) * 0.22 + normal * 2.4
				_impulse_lock_timer = maxf(_impulse_lock_timer, 0.55)
				floor_snap_length = 0.0
				_impact_effect(contact, normal, speed, Color(1.0, 0.65, 0.25), true, false)
				if is_instance_valid(_sound):
					_sound.play_harden_ricochet()
				take_damage(damage * 1.55, "钢墙处决")
				return true
		elif speed >= magnet_unstable_speed:
			var wall_pos := _sand.find_raised_magnet_pos(contact, 1.6)
			if wall_pos.is_finite():
				if speed >= magnet_detonate_speed or _sand.is_unstable_at_world_pos(contact, 1.8):
					var shatter := _sand.shatter_magnet_cluster_at_world_pos(wall_pos, 14.0)
					if shatter.get("shattered", false):
						_sand.dispatch_magnet_event(BuildEvents.HOOK_ON_SHATTER, shatter.origin, null, state, state)
						var burst := ArenaShrapnelBurst.burst(host, _sand, shatter.origin, -normal, contact, shatter.volume, shatter.radius, 0.25, false, 0.85, _player, 2)
						if burst != null:
							burst.hit_sound = _sound
						if is_instance_valid(_player):
							_player.sand_sliced.emit(shatter.origin, null)
						if is_instance_valid(_sound):
							_sound.play_shatter_shotgun(0.85)
						ArenaVFX.spawn_armor_shatter(host, contact, normal)
						_impact_effect(contact, normal, speed, Color(0.8, 0.9, 1.0), true, false)
						take_damage(damage, "撞磁引爆")
						return true
				elif _sand.mark_magnetized_cluster_unstable(wall_pos) > 0:
					_impact_effect(contact, normal, speed, Color(0.5, 0.42, 1.0), false, false)
					if is_instance_valid(_sound):
						_sound.play_armor_break()
					take_damage(damage, "撞击磁墙")
					return true
	if normal.y < 0.65 and speed >= impact_speed_threshold:
		_impact_effect(contact, normal, speed, Color(1.0, 0.71, 0.42), true)
		take_damage(damage, "撞墙处决")
		return true
	if normal.y >= 0.65 and -incident.y >= fall_damage_threshold and active:
		_impact_effect(contact, normal, -incident.y, Color(0.74, 0.59, 0.43), false)
		take_damage(-incident.y * impact_damage_scale * impact_vulnerability * ArenaPhysicsConfig.impact_damage_mult, "坠落重击")
		return true
	return false


func _impact_effect(contact: Vector3, normal: Vector3, speed: float, color: Color, sparks: bool, slam: bool = true) -> void:
	var intensity := clampf(speed / 24.0, 0.35, 1.0)
	ArenaVFX.spawn_shockwave_ring(get_parent(), contact, 1.0 + intensity * 1.6, color, 0.24, normal)
	if sparks:
		ArenaVFX.spawn_enemy_hit_sparks(get_parent(), contact, normal, color, 10)
	if slam and is_instance_valid(_sound):
		_sound.play_impact_slam(intensity)


func _animate_legs(delta: float) -> void:
	if archetype == Archetype.FLYING:
		_walk_cycle += delta * 18.0
		for wing: Node3D in _legs:
			wing.rotation.z = sin(_walk_cycle) * 0.27 * signf(wing.position.x)
		return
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
	if _impulse_lock_timer > 0.25 or not is_instance_valid(_player) or _hit_player_cooldown > 0.0:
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


func refresh_health_display() -> void:
	ArenaModels.update_overhead_bars(_visuals, hp / maxf(max_hp, 1.0), false)


func take_damage(amount: float, kill_tag: String = "击杀", knockback: Vector3 = Vector3.ZERO, _ignore_armor: bool = false, dmg_type: int = ArenaVFX.DamageType.PHYSICAL, show_number: bool = true) -> void:
	if _dead:
		return
	if show_number and amount >= 1.0 and not _visuals.is_empty():
		ArenaVFX.spawn_damage_number(get_parent(), global_position + Vector3(0.0, 1.45, 0.0), amount, dmg_type, amount >= 45.0)
	hp = maxf(hp - amount, 0.0)
	if knockback.length_squared() > 0.01:
		velocity += knockback
		_pre_step_velocity = velocity
		_impulse_lock_timer = maxf(_impulse_lock_timer, 0.45)
	refresh_health_display()
	if hp <= 0.0:
		_die(kill_tag)


func _die(kill_tag: String) -> void:
	if _dead:
		return
	_dead = true
	if not _visuals.is_empty():
		ArenaVFX.spawn_shockwave_ring(get_parent(), global_position + Vector3(0.0, 0.3, 0.0), 1.8, Color(1.0, 0.56, 0.22), 0.25)
	died.emit(self, global_position, kill_tag, 8, 0.42)
	queue_free()
