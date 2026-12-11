class_name ArenaPushPull
extends RefCounted

const BuildEventBus = preload("res://scripts/equipment/BuildEventBus.gd")
const BuildEventContext = preload("res://scripts/equipment/BuildEventContext.gd")

const FALLBACK_SHATTER_RADIUS := 3.5
const RELIC_TARGET_LAYER := 1 << 18

var is_charging := false
var charge_ratio := 0.0
var kinetic := 0.0

var _blast_cd := 0.0
var _vm_flash_timer := 0.0
var _ready_notified := false
var _marked_terrain: SandTerrain
var _unstable_centers: Array[Vector3] = []
var _recoil_tween: Tween
var _recoil_offset := 0.0


func cooldown_ratio() -> float:
	return clampf(_blast_cd / maxf(ArenaPhysicsConfig.cannon_cooldown, 0.01), 0.0, 1.0)


func cancel_charge(sound: SoundManager) -> void:
	is_charging = false
	charge_ratio = 0.0
	_ready_notified = false
	_set_charge_audio(sound, false)


func reset(_sand: SandTerrain = null, sound: SoundManager = null) -> void:
	is_charging = false
	charge_ratio = 0.0
	kinetic = 0.0
	_blast_cd = 0.0
	_vm_flash_timer = 0.0
	_ready_notified = false
	_marked_terrain = null
	_unstable_centers.clear()
	_set_charge_audio(sound, false)


func advance_cooldown(delta: float) -> void:
	_blast_cd = maxf(0.0, _blast_cd - delta)
	_vm_flash_timer = maxf(0.0, _vm_flash_timer - delta)


func step(player: Player, sand: SandTerrain, sound: SoundManager, delta: float, trigger_held: bool, trigger_just_pressed: bool) -> Dictionary:
	advance_cooldown(delta)
	var charge_time := player.get_effective_charge_duration()
	kinetic = player.get_kinetic_meter()
	var prompt := ""
	var consuming_tool := trigger_held or trigger_just_pressed or is_charging
	if trigger_just_pressed and _blast_cd <= 0.0 and not is_charging:
		is_charging = true
		charge_ratio = 0.0
		_ready_notified = false

	if is_charging and trigger_held:
		charge_ratio = minf(1.0, charge_ratio + delta / maxf(charge_time, 0.01))
		_set_charge_audio(sound, true)
		var percent := int(round(charge_ratio * 100.0))
		if charge_ratio >= ArenaPhysicsConfig.shatter_charge_threshold:
			if not _ready_notified:
				_ready_notified = true
				if is_instance_valid(sound) and sound.has_method("play_charge_ready"):
					sound.call("play_charge_ready")
			prompt = "破磁就绪 %d%% · 松手直碎" % percent
		else:
			prompt = "蓄力 %d%% · %.2fs" % [percent, charge_time * (1.0 - charge_ratio)]
	elif is_charging:
		var released := charge_ratio
		is_charging = false
		charge_ratio = 0.0
		_set_charge_audio(sound, false)
		var shot := fire_blast(player, sand, sound, released)
		prompt = shot.prompt
	elif consuming_tool and _blast_cd > 0.0:
		prompt = "冷却 %.2fs" % _blast_cd

	return {
		"consuming_tool": consuming_tool,
		"vm_state": 3 if is_charging else (1 if _vm_flash_timer > 0.0 else 0),
		"prompt": prompt,
		"charging": is_charging,
		"charge": charge_ratio,
		"wave_ready": is_charging and charge_ratio >= ArenaPhysicsConfig.shatter_charge_threshold,
		"kinetic": kinetic,
		"cooldown": cooldown_ratio(),
		"charge_time": charge_time,
	}


func fire_blast(player: Player, sand: SandTerrain, sound: SoundManager, charge: float,
		reversal_wall: VerticalMagneticWall = null, reversal_velocity: Vector3 = Vector3.ZERO) -> Dictionary:
	charge = clampf(charge, 0.0, 1.0)
	_blast_cd = ArenaPhysicsConfig.cannon_cooldown
	_vm_flash_timer = 0.22
	var host: Node = player.cannon_effects_root if is_instance_valid(player.cannon_effects_root) else player.get_parent()
	var origin := player.camera.global_position
	var forward := -player.camera.global_transform.basis.z.normalized()
	var hit: Dictionary
	var wall_pos := Vector3.INF
	if reversal_wall != null:
		var contact := reversal_wall.closest_point(player.global_position + Vector3.UP * 0.8)
		forward = (contact - origin).normalized()
		if forward.is_zero_approx():
			forward = reversal_velocity.normalized()
		hit = {"position": contact, "normal": reversal_wall.normal_toward(origin)}
		wall_pos = contact
	else:
		hit = _ray_terrain(player, origin, forward, ArenaPhysicsConfig.blast_range)
		if sand != null and (hit.get("collider") == sand or hit.get("collider") is SandTerrain.SculptedMagnetBody):
			wall_pos = _find_raised_magnet_pos(sand, hit.position)
	var action := BuildEventContext.new()
	if charge >= ArenaPhysicsConfig.shatter_charge_threshold:
		action.player = player
		action.sand = sand
		action.sound = sound
		action.pos = hit.get("position", origin)
		action.normal = forward
		action.charge = charge
		player.get_build_event_bus().dispatch_core_action(&"cannon_fire", action)
	var affected := _push_enemies(player, origin, forward, charge)
	affected += int(_hit_cannon_target(hit, charge, false, player))
	var wall_action := "none"
	var prompt := "动能霰弹炮"
	var boost_res: Dictionary = {}
	if wall_pos.is_finite() and (not action.result.get("prevent_shatter", false) or _is_unstable(sand, wall_pos)):
		var high_charge := charge >= ArenaPhysicsConfig.shatter_charge_threshold
		if reversal_wall != null or high_charge or _is_unstable(sand, wall_pos):
			var magnet := sand.get_magnet_body_at(wall_pos) if reversal_wall == null else null
			var magnet_state := magnet.get_magnet_state() if magnet != null else 0
			var shatter := sand.shatter_vertical_magnetic_wall(reversal_wall, player.global_position) if reversal_wall != null \
				else _shatter_magnet_cluster(sand, wall_pos, player.global_position)
			if bool(shatter.get("blocked_by_hardened", false)):
				wall_action = "hardened_blocked"
			elif bool(shatter.get("shattered", false)):
				if reversal_wall != null:
					boost_res = player.apply_wall_reversal(reversal_velocity)
					sand.dispatch_magnet_event(BuildEventBus.HOOK_ON_SHATTER, shatter.origin, null)
				elif shatter.has("surface_normal"):
					var ctx := BuildEventContext.new()
					ctx.player = player
					ctx.sand = sand
					ctx.sound = sound
					ctx.pos = shatter["origin"]
					ctx.normal = shatter["surface_normal"]
					ctx.closest_surface_dist = shatter.get("closest_surface_dist", INF)
					ctx.closest_surface_pos = shatter.get("closest_surface_pos", Vector3.INF)
					ctx.velocity = player.velocity
					ctx.charge = charge
					ctx.magnet_body = magnet
					ctx.magnet_state = magnet_state
					player.get_build_event_bus().dispatch(BuildEventBus.HOOK_ON_SHATTER, ctx)
					boost_res = ctx.result.get("boost", {})
				var shatter_origin := Vector3(shatter["origin"])
				if magnet_state == 3:
					var rep_normal: Vector3 = Vector3(shatter.get("surface_normal", hit.get("normal", Vector3.UP))).normalized()
					ArenaVFX.spawn_repulsor_bounce(host, shatter_origin, rep_normal, Color(0.96, 0.24, 0.90), 0.42)
					for enemy in player.get_tree().get_nodes_in_group("arena_enemies"):
						if enemy is Node3D and enemy.global_position.distance_to(shatter_origin) <= 11.5:
							var launch_vec := rep_normal * 22.0 + Vector3.UP * 14.0
							if enemy.has_method("apply_magnetic_impulse"):
								enemy.apply_magnetic_impulse(launch_vec, &"repulsor_blast")
							if enemy.has_method("mark_physics_impact_active"):
								enemy.mark_physics_impact_active(2.2)
				else:
					var burst := ArenaShrapnelBurst.burst(host, sand, shatter_origin, forward, hit.position, float(shatter.get("volume", 2.0)), float(shatter.get("radius", 3.5)), 0.0, false, charge, player, 2)
					if burst != null:
						burst.hit_sound = sound
				if ArenaPhysicsConfig.shrapnel_detonation_beam:
					var muzzle: Vector3 = player.call("get_shoulder_muzzle_world_pos") if player.has_method("get_shoulder_muzzle_world_pos") else origin + forward * 0.65
					ArenaVFX.spawn_detonation_beam(host, muzzle, shatter_origin)
				ArenaVFX.spawn_shockwave_ring(host, wall_pos, 1.4, Color(0.86, 0.94, 1.0), 0.18)
				ArenaVFX.spawn_armor_shatter(host, wall_pos, -forward + Vector3.UP * 0.5)
				_play_shot_sound(sound, &"play_shatter_shotgun", &"play_pulverize", [maxf(charge, 0.35)])
				if player.has_signal("sand_sliced"):
					player.emit_signal("sand_sliced", shatter_origin, null)
				else:
					player.sand_demagnetized.emit(shatter_origin)
				wall_action = "shattered"
				prompt = "反向爆跳" if reversal_wall != null else "磁墙轰碎 · 霰弹风暴"
		elif sand.is_hardened_magnet_cluster(wall_pos):
			wall_action = "hardened_blocked"
		elif _mark_unstable(sand, wall_pos) > 0:
			ArenaVFX.spawn_shockwave_ring(host, wall_pos, 2.6, Color(0.50, 0.42, 1.0))
			ArenaVFX.spawn_armor_shatter(host, wall_pos, -forward + Vector3.UP * 0.4)
			_play_shot_sound(sound, &"play_armor_break", &"play_demagnetize")
			wall_action = "unstable"
			prompt = "磁墙不稳态 · 再次发射可击碎"

	if wall_action == "hardened_blocked":
		prompt = "钢化磁体 · 动能反射"
		var reflected_dir := forward.bounce(hit.normal)
		var reflected_charge := maxf(charge, 0.35) * 0.9
		affected += _push_enemies(player, hit.position, reflected_dir, reflected_charge)
		var reflected_hit := _ray_terrain(player, hit.position + hit.normal * 0.28, reflected_dir, ArenaPhysicsConfig.blast_range)
		affected += int(_hit_cannon_target(reflected_hit, reflected_charge, true, player))
		for distance: float in [0.8, 2.4]:
			ArenaVFX.spawn_shockwave_ring(host, hit.position + reflected_dir * distance, 1.0 + distance * 0.5, Color(1.0, 0.65, 0.25), 0.28, reflected_dir)
		ArenaVFX.spawn_enemy_hit_sparks(host, hit.position, hit.normal, Color(1.0, 0.77, 0.45), 13)
		_play_shot_sound(sound, &"play_harden_ricochet", &"play_armor_break")

	var shattered := wall_action == "shattered"
	if shattered:
		ArenaVFX.spawn_shockwave_ring(host, origin + forward * 1.4, 1.1, Color(0.82, 0.92, 1.0), 0.18, forward)
	else:
		var color := Color(0.32, 0.92, 1.0).lerp(Color(0.86, 0.97, 1.0), charge * 0.55)
		ArenaVFX.spawn_shockwave_ring(host, origin + forward * 3.2, 1.8 + charge * 0.9, color, 0.36, forward)
		ArenaVFX.spawn_shockwave_ring(host, origin + forward * 7.2, 3.2 + charge * 1.6, color, 0.36, forward)
		_play_shot_sound(sound, &"play_throw", &"play_launch")
	var boost_applied := bool(boost_res.get("applied", false))
	_trigger_recoil(player, maxf(charge, 0.25), not boost_applied)
	return {
		"fired": true, "affected": affected, "shattered": int(shattered), "wall_action": wall_action,
		"prompt": prompt, "boost_applied": boost_applied, "boost_result": boost_res,
	}


static func has_wave_target(player: Player, origin: Vector3, forward: Vector3, sand: SandTerrain = null) -> bool:
	forward = forward.normalized()
	var reach := ArenaPhysicsConfig.blast_range
	var cos_half := cos(deg_to_rad(ArenaPhysicsConfig.blast_cone_angle_deg))
	for candidate in player.get_tree().get_nodes_in_group("arena_enemies"):
		if not _is_wave_enemy(candidate):
			continue
		var offset: Vector3 = candidate.global_position + Vector3.UP * 0.45 - origin
		if _wave_alignment(offset, offset.length(), forward, reach) >= cos_half:
			return true
	var hit := _ray_terrain(player, origin, forward, reach)
	var collider := hit.get("collider") as CollisionObject3D
	if not is_instance_valid(collider) or collider.is_queued_for_deletion():
		return false
	if collider.is_in_group("arena_boss") or (collider.collision_layer & RELIC_TARGET_LAYER) != 0:
		return true
	# Sculpted magnet shapes are owned by the terrain body.
	if sand == null:
		sand = collider as SandTerrain
	return sand != null and collider == sand \
		and _find_raised_magnet_pos(sand, hit.position).is_finite()


static func _is_wave_enemy(candidate: Node) -> bool:
	return candidate is Node3D and not candidate.is_queued_for_deletion() \
		and candidate.get("_dead") != true and candidate.has_method("apply_magnetic_impulse")


static func _wave_alignment(offset: Vector3, distance: float, forward: Vector3, reach: float) -> float:
	return forward.dot(offset / distance) if distance > 0.001 and distance <= reach else -INF


func _push_enemies(player: Player, origin: Vector3, forward: Vector3, charge: float) -> int:
	forward = forward.normalized()
	var reach := ArenaPhysicsConfig.blast_range
	var cos_half := cos(deg_to_rad(ArenaPhysicsConfig.blast_cone_angle_deg))
	var base_impulse := ArenaPhysicsConfig.push_blast_impulse * lerpf(1.0, ArenaPhysicsConfig.cannon_full_charge_impulse_scale, charge)
	var damage_mult := player.get_equipment_loadout().get_stat_mult("cannon_damage_mult")
	var affected := 0
	var hit_enemy := false
	var killed := false
	for candidate in player.get_tree().get_nodes_in_group("arena_enemies"):
		var enemy := candidate as Node3D
		if not _is_wave_enemy(enemy):
			continue
		var offset := enemy.global_position + Vector3.UP * 0.45 - origin
		var distance := offset.length()
		var align := _wave_alignment(offset, distance, forward, reach)
		if align < cos_half:
			continue
		var dir := (forward * 0.78 + offset / distance * 0.22).normalized()
		if _grounded(enemy) and absf(dir.y) < 0.15:
			dir = (dir + Vector3.UP * 0.14).normalized()
		var distance_factor := 1.15 - distance / reach * 0.65
		var angle_factor := lerpf(0.65, 1.0, (align - cos_half) / maxf(1.0 - cos_half, 0.01))
		var response := float(enemy.call("get_magnetic_response")) if enemy.has_method("get_magnetic_response") else 1.0
		var mass := maxf(float(enemy.call("get_physics_mass")), 1.0) if enemy.has_method("get_physics_mass") else ArenaPhysicsConfig.fodder_mass
		var slide_bonus := clampf(player.velocity.dot(dir), 0.0, 14.0) * mass * 0.30
		var impulse := base_impulse * lerpf(1.0, 1.25, charge) * maxf(response, 0.0) * distance_factor * angle_factor * _compute_motion_factor(enemy, dir)
		# Compress the strongest impulses smoothly so low mass stays useful without runaway speeds.
		var raw_speed := (impulse + slide_bonus * clampf(response, 0.0, 1.0)) / mass
		var speed_limit := lerpf(16.0, 38.0, charge)
		var launch_speed := speed_limit * tanh(raw_speed / speed_limit) * lerpf(0.5, 0.75, charge)
		enemy.call("apply_magnetic_impulse", dir * launch_speed * mass, &"push")
		if enemy.has_method("take_damage"):
			var wave_damage := lerpf(16.0, 34.0, charge) * distance_factor * angle_factor * damage_mult
			enemy.call("take_damage", wave_damage, "动能冲击波", dir * 6.0, true, ArenaVFX.DamageType.PHYSICAL, false)
			hit_enemy = true
			killed = killed or enemy.get("_dead") == true
		affected += 1
	if hit_enemy:
		player.notify_hitmarker(clampf(0.45 + charge * 0.45, 0.45, 1.0), false, killed)
	return affected


static func _find_raised_magnet_pos(sand: SandTerrain, hit_pos: Vector3) -> Vector3:
	if sand.has_method("find_raised_magnet_pos"):
		return sand.call("find_raised_magnet_pos", hit_pos)
	var best := Vector3.INF
	var peak := -INF
	for dz: float in [-0.65, 0.0, 0.65]:
		for dx: float in [-0.65, 0.0, 0.65]:
			var pos := hit_pos + Vector3(dx, 0.0, dz)
			if not sand.is_within_bounds(pos) or not sand.is_magnetized_at_world_pos(pos):
				continue
			var height := sand.get_height_at_world_pos(pos)
			if height >= 0.30 and (height > peak or (height == peak and pos.distance_squared_to(hit_pos) < best.distance_squared_to(hit_pos))):
				peak = height
				best = pos
				best.y = height
	return best


func _is_unstable(sand: SandTerrain, wall_pos: Vector3) -> bool:
	if sand.has_method("is_unstable_at_world_pos"):
		return bool(sand.call("is_unstable_at_world_pos", wall_pos))
	if _marked_terrain != sand:
		return false
	var local_pos := sand.to_local(wall_pos)
	for center in _unstable_centers:
		if Vector2(center.x - local_pos.x, center.z - local_pos.z).length() <= FALLBACK_SHATTER_RADIUS:
			return true
	return false


func _mark_unstable(sand: SandTerrain, wall_pos: Vector3) -> int:
	if sand.has_method("mark_magnetized_cluster_unstable"):
		return int(sand.call("mark_magnetized_cluster_unstable", wall_pos))
	if _marked_terrain != sand:
		_marked_terrain = sand
		_unstable_centers.clear()
	_unstable_centers.append(sand.to_local(wall_pos))
	return 1


func _shatter_magnet_cluster(sand: SandTerrain, wall_pos: Vector3, ref_world_pos: Vector3 = Vector3.INF) -> Dictionary:
	if sand.has_method("shatter_magnet_cluster_at_world_pos"):
		return sand.shatter_magnet_cluster_at_world_pos(wall_pos, 14.0, ref_world_pos)
	var local_pos := sand.to_local(wall_pos)
	var removed := sand.apply_vacuum_suction(wall_pos, FALLBACK_SHATTER_RADIUS, 1.0, maxf(local_pos.y, 0.3) * 2.0)
	if not bool(removed.modified):
		return {"shattered": false}
	if _marked_terrain == sand:
		for i in range(_unstable_centers.size() - 1, -1, -1):
			var offset := _unstable_centers[i] - local_pos
			if Vector2(offset.x, offset.z).length() <= FALLBACK_SHATTER_RADIUS:
				_unstable_centers.remove_at(i)
	return {"shattered": true, "origin": wall_pos, "volume": removed.volume_removed, "radius": FALLBACK_SHATTER_RADIUS}


func _set_charge_audio(sound: SoundManager, active: bool) -> void:
	if is_instance_valid(sound) and sound.has_method("set_cannon_charge_loop"):
		sound.call("set_cannon_charge_loop", active, charge_ratio, kinetic)


func _play_shot_sound(sound: SoundManager, preferred: StringName, fallback: StringName, args: Array = []) -> void:
	if is_instance_valid(sound):
		if sound.has_method(preferred):
			sound.callv(preferred, args)
		else:
			sound.call(fallback)


func _trigger_recoil(player: Player, strength: float, camera_kick: bool) -> void:
	if player.has_method("trigger_shoulder_recoil"):
		player.trigger_shoulder_recoil(strength, camera_kick)
		return
	if not camera_kick:
		return
	if is_instance_valid(_recoil_tween):
		_recoil_tween.kill()
	var camera := player.camera
	var rest := camera.v_offset - _recoil_offset
	_recoil_offset = 0.12 * strength
	camera.v_offset = rest + _recoil_offset
	_recoil_tween = camera.create_tween()
	_recoil_tween.tween_method(func(offset: float) -> void:
		_recoil_offset = offset
		camera.v_offset = rest + offset
	, _recoil_offset, 0.0, 0.18).set_ease(Tween.EASE_OUT)


func _compute_motion_factor(target: Node, dir: Vector3) -> float:
	var factor := 1.0
	if target.has_method("is_airborne") and bool(target.call("is_airborne")):
		factor *= 1.18
	var v: Vector3 = target.call("get_pre_collision_velocity") if target.has_method("get_pre_collision_velocity") else Vector3.ZERO
	if v.length() > 4.5:
		var align := dir.dot(v.normalized())
		if absf(align) < 0.55:
			factor *= 1.22
		elif align < -0.55:
			factor *= 0.85
	return factor


func _grounded(obj: Node) -> bool:
	return obj.has_method("is_airborne") and not bool(obj.call("is_airborne"))


func _hit_cannon_target(hit: Dictionary, charge: float, reflected: bool, player: Player) -> bool:
	var collider: Object = hit.get("collider")
	if not is_instance_valid(collider) or not collider.has_method("take_cannon_hit"):
		return false
	var damage := lerpf(45.0, 165.0, charge) * player.equipment_loadout.get_stat_mult("cannon_damage_mult")
	collider.take_cannon_hit(hit.position, damage, charge, reflected)
	return true


static func _ray_terrain(player: Player, origin: Vector3, forward: Vector3, reach: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * reach, 1 | 2 | 16 | RELIC_TARGET_LAYER, [player.get_rid()])
	return player.get_world_3d().direct_space_state.intersect_ray(query)
