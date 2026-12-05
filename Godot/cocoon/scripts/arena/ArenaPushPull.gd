class_name ArenaPushPull
extends RefCounted

## Speed at which E drags a torn-off wall block back to the player (hazard mode).
const WALL_PULL_SPEED: float = 17.0

var _blast_cd: float = 0.0
var _vm_flash_timer: float = 0.0
var _vm_flash_state: int = 0
var _last_prompt: String = ""
var _audio_source: int = 0
var _ready_notified: bool = false

## Charged cannon state, polled by Player every frame to drive the HUD and the
## shoulder-cannon viewmodel.
var is_charging: bool = false
var charge_ratio: float = 0.0


func cooldown_ratio() -> float:
	return clampf(_blast_cd / maxf(ArenaPhysicsConfig.cannon_cooldown, 0.01), 0.0, 1.0)


func _charge_prompt() -> String:
	var pct := int(round(charge_ratio * 100.0))
	if charge_ratio >= ArenaPhysicsConfig.sand_wave_charge_threshold:
		return "[Q] 沙浪就绪 %d%% · 松手释放" % pct
	return "[Q] 动能蓄力 %d%% · 松手发射" % pct


## Releases the accumulated charge. Quick taps still fire a normal cone pulse,
## a full charge adds the sand wave on top.
func _fire_charged(player: Player, sand: SandTerrain, sound: SoundManager) -> void:
	var released := clampf(charge_ratio, 0.0, 1.0)
	is_charging = false
	charge_ratio = 0.0
	_ready_notified = false
	_blast_cd = ArenaPhysicsConfig.cannon_cooldown
	_vm_flash_timer = 0.22
	_vm_flash_state = 1
	player.trigger_shoulder_recoil(maxf(released, 0.25))
	if sound != null:
		sound.set_cannon_charge_loop(false, 0.0, 0.0)
	fire_blast(player, sand, sound, true, released)


func reset(sand: SandTerrain = null, sound: SoundManager = null) -> void:
	_blast_cd = 0.0
	_vm_flash_timer = 0.0
	_vm_flash_state = 0
	_last_prompt = ""
	is_charging = false
	charge_ratio = 0.0
	_ready_notified = false
	if sand != null:
		sand.update_lift_visual(false, Vector3.ZERO, 0.0)
	if sound != null:
		sound.set_vacuum_loop(false, 0.0, _audio_source)
		sound.set_magnetize_loop(false, 0.0, 0.0, _audio_source)
		sound.set_cannon_charge_loop(false, 0.0, 0.0)


func step(player: Player, sand: SandTerrain, sound: SoundManager, delta: float) -> Dictionary:
	_audio_source = player.get_instance_id()
	if not player._tool_enabled():
		# Window lost focus / mouse released: never let a stale held key keep the
		# capacitors spinning up behind the player's back.
		if is_charging:
			is_charging = false
			charge_ratio = 0.0
			_ready_notified = false
			if sound != null:
				sound.set_cannon_charge_loop(false, 0.0, 0.0)
		_blast_cd = maxf(0.0, _blast_cd - delta)
		_vm_flash_timer = maxf(0.0, _vm_flash_timer - delta)
		return {}
	_blast_cd = maxf(0.0, _blast_cd - delta)
	_vm_flash_timer = maxf(0.0, _vm_flash_timer - delta)
	var vm_state := _vm_flash_state if _vm_flash_timer > 0.0 else 0
	var q_held := player._tool_action_pressed(&"slice_sand")
	var q_pressed := player._tool_action_just_pressed(&"slice_sand")
	var e_pressed := player._tool_action_just_pressed(&"interact")

	# E stays an instant tractor pulse and can be pressed mid-charge without
	# spending the accumulated kinetic charge.
	if e_pressed and _blast_cd <= 0.0:
		fire_blast(player, sand, sound, false, 0.0)
		_blast_cd = ArenaPhysicsConfig.blast_cooldown
		_vm_flash_timer = 0.18
		_vm_flash_state = 4
		return {"consuming_tool": true, "vm_state": 4, "prompt": _last_prompt}

	if is_charging:
		if q_held:
			var effective := maxf(player.get_effective_charge_duration(), 0.05)
			charge_ratio = minf(1.0, charge_ratio + delta / effective)
			if not _ready_notified and charge_ratio >= ArenaPhysicsConfig.sand_wave_charge_threshold:
				_ready_notified = true
				if sound != null:
					sound.play_charge_ready()
			return {"consuming_tool": true, "vm_state": 3, "prompt": _charge_prompt(), "charging": true, "charge": charge_ratio}
		_fire_charged(player, sand, sound)
		return {"consuming_tool": true, "vm_state": 1, "prompt": _last_prompt}

	if q_pressed:
		if _blast_cd <= 0.0:
			is_charging = true
			charge_ratio = 0.0
			_ready_notified = false
			return {"consuming_tool": true, "vm_state": 3, "prompt": _charge_prompt(), "charging": true, "charge": 0.0}
		return {"consuming_tool": true, "vm_state": vm_state, "prompt": "[Q] 动能炮冷却 %.2fs" % _blast_cd}

	var prompt := ""
	var hit := _ray_terrain(player, player.camera.global_position, -player.camera.global_transform.basis.z.normalized(), ArenaPhysicsConfig.blast_range)
	if sand != null and hit.get("collider") == sand:
		var wall_pos := _find_magnetized_wall_pos(sand, hit.position)
		if wall_pos.is_finite():
			if sand.is_unstable_at_world_pos(wall_pos):
				prompt = "[Q] 掰离并发射 · [E] 拉回磁块" if sand.magnet_hazard_mode else "[Q/E] 掰离不稳态磁墙并发射！"
			else:
				prompt = "[Q/E] 震荡磁墙进入不稳态"
	return {"consuming_tool": false, "vm_state": vm_state, "prompt": prompt}


func fire_blast(player: Player, sand: SandTerrain, sound: SoundManager, is_push: bool, charge: float = 0.0) -> Dictionary:
	var origin := player.camera.global_position
	var forward := -player.camera.global_transform.basis.z.normalized()
	var cone_range := ArenaPhysicsConfig.blast_range
	var cos_half := cos(deg_to_rad(ArenaPhysicsConfig.blast_cone_angle_deg))
	var base_impulse := ArenaPhysicsConfig.push_blast_impulse if is_push else ArenaPhysicsConfig.pull_blast_impulse
	if is_push:
		base_impulse *= lerpf(1.0, ArenaPhysicsConfig.cannon_full_charge_impulse_scale, clampf(charge, 0.0, 1.0))
	var pull_focal := origin + forward * 4.5
	var affected_count := 0
	var shattered_count := 0
	for obj: Node3D in _movables(player):
		if not is_instance_valid(obj) or obj.is_queued_for_deletion() or obj.get("_dead") == true or not obj.has_method("apply_magnetic_impulse"):
			continue
		var offset := obj.global_position - origin
		var dist := offset.length()
		if dist <= 0.05 or dist > cone_range:
			continue
		var align := forward.dot(offset / dist)
		if align < cos_half and not (dist <= 2.8 and align >= 0.15):
			continue
		# Q pulverises loose magnet sand into a shotgun spread instead of lobbing
		# the whole block. E still drags chunks around intact.
		if is_push and obj is MagnetSandChunk:
			_shatter_chunk(player, sand, sound, obj as MagnetSandChunk, forward, charge)
			shattered_count += 1
			continue
		var dist_factor := clampf(1.15 - (dist / cone_range) * 0.65, 0.45, 1.15)
		var angle_factor := clampf(lerpf(0.65, 1.0, (align - cos_half) / maxf(1.0 - cos_half, 0.01)), 0.65, 1.0)
		var dir: Vector3
		if is_push:
			dir = (forward * 0.78 + offset / dist * 0.22).normalized()
			if _grounded(obj) and absf(dir.y) < 0.15:
				dir = (dir + Vector3.UP * 0.14).normalized()
		else:
			var to_focal := pull_focal - obj.global_position
			dir = to_focal.normalized() if to_focal.length() > 0.35 else -forward
			if _grounded(obj):
				dir = (dir + Vector3.UP * 0.18).normalized()
		var mag := float(obj.call("get_magnetic_response"))
		var m := maxf(float(obj.call("get_physics_mass")), 1.0)
		var slide_bonus := clampf(player.velocity.dot(dir), 0.0, 14.0) * m * 0.30 if is_push else 0.0
		var raw_imp := base_impulse * mag * dist_factor * angle_factor * _compute_motion_factor(obj, dir) + slide_bonus
		var cap_imp := minf(raw_imp, m * (30.0 if obj is MagnetSandChunk else 22.0))
		if obj is MagnetSandChunk:
			obj.persistent_physics_mode = true
			obj.gravity_scale = 0.65
			obj.linear_damp = 0.06
		obj.call("apply_magnetic_impulse", dir * cap_imp, &"push" if is_push else &"pull")
		affected_count += 1

	var wall_action := "none"
	var launched_chunk: MagnetSandChunk
	_last_prompt = "[Q] 动能霰弹炮" if is_push else "[E] 引力牵引"
	var hit := _ray_terrain(player, origin, forward, cone_range)
	if sand != null and hit.get("collider") == sand:
		var wall_pos := _find_magnetized_wall_pos(sand, hit.position)
		if wall_pos.is_finite():
			if sand.is_unstable_at_world_pos(wall_pos):
				if is_push:
					if _shatter_unstable_wall(player, sand, sound, wall_pos, forward, charge):
						wall_action = "shattered"
						_last_prompt = "[Q] 磁墙轰碎 · 霰弹风暴"
						shattered_count += 1
				elif sand.magnet_hazard_mode:
					var pulled_chunk := _rip_and_pull_unstable_wall(player, sand, wall_pos, forward)
					if pulled_chunk != null:
						launched_chunk = pulled_chunk
						wall_action = "pulled"
						_last_prompt = "[E] 磁块拉回"
				else:
					launched_chunk = _rip_and_launch_unstable_wall(player, sand, wall_pos, forward)
					if launched_chunk != null:
						wall_action = "launched"
						_last_prompt = "[Q/E] 磁块发射！"
			elif sand.mark_magnetized_unstable_at_world_pos(wall_pos, 3.2) > 0:
				wall_action = "unstable"
				_last_prompt = "[Q] 磁墙不稳态！再按 Q 轰碎 · [E] 拉回" if sand.magnet_hazard_mode else "[Q/E] 磁墙进入不稳态！再按直接发射"
				ArenaVFX.spawn_shockwave_ring(player.get_parent(), wall_pos, 2.6, Color(0.50, 0.42, 1.0))
				ArenaVFX.spawn_armor_shatter(player.get_parent(), wall_pos, -forward + Vector3.UP * 0.4)
				if sound != null:
					sound.play_armor_break()
		elif is_push:
			sand.apply_loose_sand_push(hit.position, Vector3(forward.x, 0.0, forward.z), 4.6, 0.28, 2.4)
		else:
			sand.apply_dispersed_sand_pull(hit.position, player.global_position + forward * 4.0, 5.4, 0.28, 1.5)

	# Q's pulse stays cold blue no matter the charge (charge reads through size and
	# the HUD gauge). Keeping it cold is what visually separates the pulse from the
	# warm iron shrapnel fan it produces.
	var color := Color(0.32, 0.92, 1.0) if is_push else Color(0.62, 0.52, 1.0)
	if is_push:
		color = color.lerp(Color(0.86, 0.97, 1.0), clampf(charge, 0.0, 1.0) * 0.55)
	if shattered_count > 0 and is_push:
		# The shrapnel fan is the readable element: keep the muzzle blast tiny
		# and cold so it does not wash the shards out with another orange ring.
		ArenaVFX.spawn_shockwave_ring(player.get_parent(), origin + forward * 1.4, 1.1, Color(0.82, 0.92, 1.0), 0.18, forward)
	else:
		ArenaVFX.spawn_shockwave_ring(player.get_parent(), origin + forward * 3.2, 1.8 + charge * 0.9, color, 0.36, forward)
		ArenaVFX.spawn_shockwave_ring(player.get_parent(), origin + forward * 7.2, 3.2 + charge * 1.6, color, 0.36, forward)
	var wave_ready := is_push and charge >= ArenaPhysicsConfig.sand_wave_charge_threshold
	if sound != null:
		if shattered_count > 0:
			sound.play_shatter_shotgun(maxf(charge, 0.35))
		elif is_push:
			sound.play_throw()
		else:
			sound.play_slice()
		if wave_ready:
			sound.play_sand_wave()
	if wave_ready:
		ArenaSandWave.spawn(player.get_parent(), sand, player, origin, forward, charge)
	player._held_use_recoil = 0.75 + charge * 0.45
	return {
		"fired": true,
		"affected": affected_count,
		"shattered": shattered_count,
		"wall_action": wall_action,
		"launched_chunk": launched_chunk,
		"sand_wave": wave_ready,
	}


func _find_magnetized_wall_pos(sand: SandTerrain, hit_pos: Vector3) -> Vector3:
	var best := Vector3.INF
	var peak := -INF
	for dz: float in [-0.65, 0.0, 0.65]:
		for dx: float in [-0.65, 0.0, 0.65]:
			var pos := hit_pos + Vector3(dx, 0.0, dz)
			if not sand.is_within_bounds(pos) or not sand.is_magnetized_at_world_pos(pos):
				continue
			var h := sand.get_height_at_world_pos(pos)
			if h >= 0.30 and (h > peak or (h == peak and pos.distance_squared_to(hit_pos) < best.distance_squared_to(hit_pos))):
				best = pos
				peak = h
	return best


func _rip_and_launch_unstable_wall(player: Player, sand: SandTerrain, wall_pos: Vector3, forward: Vector3) -> MagnetSandChunk:
	var radius := ArenaPhysicsConfig.chunk_peel_radius
	var preview := sand.preview_sever_bounds(wall_pos, wall_pos.y - 1.15, radius)
	var peak_h := float(preview.get("peak_h", wall_pos.y))
	var cut_y := clampf(wall_pos.y - 1.15, 0.0, maxf(peak_h - 0.50, 0.0))
	var result := sand.sever_magnetized_cluster(wall_pos, cut_y, forward, radius)
	var chunk := result.get("chunk") as MagnetSandChunk
	if chunk == null:
		return null
	chunk.persistent_physics_mode = true
	chunk.gravity_scale = 0.55
	chunk.linear_damp = 0.04
	chunk.continuous_cd = true
	if sand.magnet_hazard_mode:
		# Keep the unstable/red-hot look frozen while it flies.
		chunk.lock_appearance()
	else:
		chunk.set_kinetic_launch_glow(true)
	chunk.global_position += forward * 0.45 + Vector3.UP * 0.25
	var aim_dir := (forward + Vector3.UP * (0.08 if absf(forward.y) < 0.35 else 0.0)).normalized()
	var launch_spd := ArenaPhysicsConfig.wall_launch_speed + clampf(player.velocity.dot(forward), 0.0, 6.0)
	var g_eff := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)) * chunk.gravity_scale
	var assist := BallisticAssist.solve_assist_velocity(chunk.global_position, aim_dir * launch_spd, g_eff, chunk, sand, player.get_tree(), ArenaPhysicsConfig.wall_launch_assist_deg, false)
	chunk.linear_velocity = assist.velocity
	chunk._pre_step_velocity = assist.velocity
	ArenaVFX.spawn_shockwave_ring(player.get_parent(), wall_pos, 2.6, Color(0.58, 0.46, 1.0))
	player.sand_sliced.emit(wall_pos, chunk)
	return chunk


func _rip_and_pull_unstable_wall(player: Player, sand: SandTerrain, wall_pos: Vector3, forward: Vector3) -> MagnetSandChunk:
	var radius := ArenaPhysicsConfig.chunk_peel_radius
	var preview := sand.preview_sever_bounds(wall_pos, wall_pos.y - 1.15, radius)
	var peak_h := float(preview.get("peak_h", wall_pos.y))
	var cut_y := clampf(wall_pos.y - 1.15, 0.0, maxf(peak_h - 0.50, 0.0))
	var to_player := player.global_position - wall_pos
	to_player.y = 0.0
	var pull_dir := to_player.normalized() if to_player.length_squared() > 0.001 else -forward
	var result := sand.sever_magnetized_cluster(wall_pos, cut_y, pull_dir * 0.6, radius)
	var chunk := result.get("chunk") as MagnetSandChunk
	if chunk == null:
		return null
	# E tears the block out and drags it back. It stays a normal physics body (no
	# launch state), so it will not detonate on contact.
	chunk.persistent_physics_mode = false
	chunk.gravity_scale = 0.35
	chunk.linear_damp = 0.05
	chunk.continuous_cd = true
	chunk.lock_appearance()
	chunk.global_position += pull_dir * 0.45 + Vector3.UP * 0.25
	# Aim at the ground a couple of metres ahead instead of into the player's face.
	var ground_target := player.global_position + forward * 2.4
	var target_y := player.global_position.y + 0.4
	if sand.is_within_bounds(ground_target):
		target_y = sand.get_height_at_world_pos(ground_target) + 0.9
	var catch_point := Vector3(ground_target.x, target_y, ground_target.z)
	var to_catch := catch_point - chunk.global_position
	if to_catch.length_squared() > 0.01:
		chunk.linear_velocity = to_catch.normalized() * WALL_PULL_SPEED
		chunk._pre_step_velocity = chunk.linear_velocity
	ArenaVFX.spawn_shockwave_ring(player.get_parent(), wall_pos, 2.4, Color(0.72, 0.46, 1.0))
	player.sand_sliced.emit(wall_pos, chunk)
	return chunk


## Q shreds a loose magnet block into an iron-sand shotgun spread. The block is
## removed outright; the pellets pay the sand back where they land.
func _shatter_chunk(player: Player, sand: SandTerrain, sound: SoundManager, chunk: MagnetSandChunk, forward: Vector3, charge: float) -> void:
	if chunk == null or not is_instance_valid(chunk) or chunk.is_queued_for_deletion():
		return
	var volume := maxf(chunk.sand_volume, 0.1)
	var radius := maxf(chunk.base_radius, 0.2)
	var absorbed := chunk.absorbed_energy
	var powered := chunk.is_powered_chunk
	var origin := chunk.global_position
	chunk.queue_free()
	ArenaShrapnelBurst.burst(
		player.get_parent(), sand, origin, forward, origin + forward * 18.0,
		volume, radius, absorbed, powered, charge, player
	)
	if ArenaPhysicsConfig.shrapnel_detonation_beam:
		ArenaVFX.spawn_detonation_beam(player.get_parent(), player.get_shoulder_muzzle_world_pos(), origin, Color(0.42, 0.94, 1.0), 0.14)
	ArenaVFX.spawn_shockwave_ring(player.get_parent(), origin, 0.9 + radius * 0.3, Color(0.86, 0.94, 1.0), 0.16)
	player.sand_sliced.emit(origin, null)


func _shatter_unstable_wall(player: Player, sand: SandTerrain, sound: SoundManager, wall_pos: Vector3, forward: Vector3, charge: float) -> bool:
	var radius := ArenaPhysicsConfig.chunk_peel_radius
	var preview := sand.preview_sever_bounds(wall_pos, wall_pos.y - 1.15, radius)
	var peak_h := float(preview.get("peak_h", wall_pos.y))
	var cut_y := clampf(wall_pos.y - 1.15, 0.0, maxf(peak_h - 0.50, 0.0))
	var result := sand.sever_magnetized_cluster(wall_pos, cut_y, forward * 0.25, radius)
	var chunk := result.get("chunk") as MagnetSandChunk
	if chunk == null:
		return false
	var volume := maxf(chunk.sand_volume, 0.4)
	var chunk_radius := maxf(chunk.base_radius, 0.4)
	var absorbed := chunk.absorbed_energy
	var powered := chunk.is_powered_chunk
	var origin := chunk.global_position + Vector3.UP * 0.35 + forward * 0.25
	chunk.queue_free()
	ArenaShrapnelBurst.burst(
		player.get_parent(), sand, origin, forward, origin + forward * 16.0,
		volume, chunk_radius, absorbed, powered, charge, player, 3
	)
	if ArenaPhysicsConfig.shrapnel_detonation_beam:
		ArenaVFX.spawn_detonation_beam(player.get_parent(), player.get_shoulder_muzzle_world_pos(), origin, Color(0.42, 0.94, 1.0), 0.15)
	ArenaVFX.spawn_shockwave_ring(player.get_parent(), wall_pos, 1.4, Color(0.86, 0.94, 1.0), 0.18)
	ArenaVFX.spawn_armor_shatter(player.get_parent(), wall_pos, -forward + Vector3.UP * 0.5)
	player.sand_sliced.emit(wall_pos, null)
	return true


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


func _ray_terrain(player: Player, origin: Vector3, forward: Vector3, reach: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * reach, 1, [player.get_rid()])
	return player.get_world_3d().direct_space_state.intersect_ray(query)


func _movables(player: Player) -> Array[Node]:
	return player.get_tree().get_nodes_in_group("magnet_sand_chunks") + player.get_tree().get_nodes_in_group("arena_enemies")
