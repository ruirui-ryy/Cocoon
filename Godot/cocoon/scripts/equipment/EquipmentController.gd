extends RefCounted

const Config = preload("res://scripts/arena/ArenaPhysicsConfig.gd")
const Effects = preload("res://scripts/arena/ArenaVFX.gd")
const GOLD := Color(1.0, 0.56, 0.14)
const CYAN := Color(0.24, 0.88, 1.0)

var tethering := false
var anchor_pos := Vector3.ZERO
var tension := 0.0
var field_active := false
var field_center := Vector3.ZERO
var field_enemy: Node3D
var _field_tracks_enemy := false
var _field_pulse_cd := 0.0
var _hardening_cooldown := 0.0


func get_range(weapon_id: StringName, loadout) -> float:
	if weapon_id == &"hardening_gun":
		return Config.hardening_range
	return Config.mag_gun_range * loadout.get_stat_mult("mag_range_mult")


func aim(player, sand: SandTerrain, weapon_id: StringName) -> Dictionary:
	var origin: Vector3 = player.camera.global_position
	var forward: Vector3 = -player.camera.global_basis.z
	var reach := get_range(weapon_id, player.get_equipment_loadout())
	var mask: int = player.collision_mask
	if weapon_id == &"magnetic_gun":
		mask |= 8
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * reach, mask, [player.get_rid()])
	var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(query)
	var collider: Object = hit.get("collider")
	if is_instance_valid(sand) and collider == sand:
		var raised := sand.find_raised_magnet_pos(hit.position)
		if raised.is_finite():
			return {"kind": &"magnet", "position": hit.position, "normal": hit.normal, "raised": raised}
	elif weapon_id == &"magnetic_gun" and _is_magnetic_enemy(collider):
		return {"kind": &"enemy", "position": hit.position, "normal": hit.normal, "enemy": collider}
	return {}


func _is_magnetic_enemy(candidate: Object) -> bool:
	return (is_instance_valid(candidate) and candidate is Node3D
		and not candidate.is_queued_for_deletion() and candidate.is_in_group("arena_enemies")
		and candidate.get("_dead") != true and candidate.has_method("get_magnetic_response")
		and float(candidate.call("get_magnetic_response")) > 0.05)


func step(player, sand: SandTerrain, sound: SoundManager, weapon_id: StringName, held: bool, pressed: bool, hit: Dictionary) -> Dictionary:
	var prompt := ""
	match weapon_id:
		&"hardening_gun":
			if pressed and _hardening_cooldown <= 0.0:
				_hardening_cooldown = Config.hardening_cooldown
				player.trigger_shoulder_recoil(0.7, false)
				prompt = _forge(player, sand, sound, hit)
		&"magnetic_gun":
			if pressed and held and not hit.is_empty() and not Input.is_action_just_pressed("jump"):
				field_active = true
				field_center = hit.position
				_field_pulse_cd = 0.0
				_field_tracks_enemy = hit.kind == &"enemy"
				field_enemy = hit.get("enemy")
				tethering = hit.kind == &"magnet"
				if tethering:
					anchor_pos = hit.position
					tension = 0.5
				if is_instance_valid(sound):
					sound.play_mag_latch()
					if tethering:
						sound.set_mag_tether_loop(true, tension)
			if tethering:
				prompt = "磁力牵引 · 松开右键或跳跃脱离"
	return {"consuming_tool": held or pressed, "prompt": prompt}


func tick(delta: float) -> void:
	_hardening_cooldown = maxf(_hardening_cooldown - delta, 0.0)


func pull(player, sand: SandTerrain, sound: SoundManager, delta: float, move_dir: Vector3) -> bool:
	if not tethering:
		return false
	var loadout = player.get_equipment_loadout()
	var offset: Vector3 = anchor_pos - (player.global_position + Vector3.UP * 0.9)
	var distance := offset.length()
	var reach := get_range(&"magnetic_gun", loadout)
	if (not Input.is_action_pressed("sculpt_demagnetize") or Input.is_action_just_pressed("jump")
			or distance <= Config.mag_gun_detach_distance or distance > reach * 1.35
			or sand == null or not sand.find_raised_magnet_pos(anchor_pos, sand.cell_size * 2.5).is_finite()
			or absf(sand.get_height_at_world_pos(anchor_pos) - anchor_pos.y) > maxf(sand.cell_size * 3.0, 1.6)):
		_detach_tether(sound)
		return false
	var direction := offset / distance
	var velocity: Vector3 = player.velocity
	var radial := velocity.dot(direction)
	var tangent := velocity - direction * radial
	var taper := smoothstep(0.0, 2.5, distance - Config.mag_gun_detach_distance)
	var max_radial: float = Config.mag_gun_max_speed * loadout.get_stat_mult("mag_max_speed_mult")
	var acceleration: float = Config.mag_gun_pull_accel * loadout.get_stat_mult("mag_pull_mult")
	radial = move_toward(radial, maxf(radial, max_radial), acceleration * taper * delta)
	tangent += move_dir.slide(direction) * Config.mag_gun_steer_accel * delta
	player.velocity = (direction * radial + tangent).limit_length(player.movement_config.slide_max_speed_safety)
	tension = clampf(distance / maxf(reach, 0.1), 0.15, 1.0)
	if sound != null:
		sound.set_mag_tether_loop(true, tension)
	return direction.y > 0.20 or player.velocity.y > 1.8


func is_mag_field_active() -> bool:
	return field_active


func get_mag_field_center() -> Vector3:
	return field_center


func step_magnetic_field(player: Player, sand: SandTerrain, sound: SoundManager, delta: float) -> void:
	if not field_active:
		return
	if not Input.is_action_pressed("sculpt_demagnetize"):
		detach(sound)
		return
	if _field_tracks_enemy:
		if not _is_magnetic_enemy(field_enemy):
			detach(sound)
			return
		field_center = field_enemy.global_position + Vector3.UP * 0.5
	elif not tethering and (not is_instance_valid(sand)
			or not sand.find_raised_magnet_pos(field_center, sand.cell_size * 2.5).is_finite()
			or absf(sand.get_height_at_world_pos(field_center) - field_center.y) > maxf(sand.cell_size * 3.0, 1.6)):
		detach(sound)
		return

	var loadout := player.get_equipment_loadout()
	var radius := Config.mag_field_radius * loadout.get_stat_mult("mag_range_mult")
	var pull_force := Config.mag_field_pull_force * loadout.get_stat_mult("mag_pull_mult")
	for candidate: Node in player.get_tree().get_nodes_in_group("arena_enemies"):
		if candidate == field_enemy or not _is_magnetic_enemy(candidate) or not candidate.has_method("apply_magnetic_force"):
			continue
		var enemy := candidate as Node3D
		var offset := field_center - (enemy.global_position + Vector3.UP * 0.45)
		var distance := offset.length()
		if distance < 1.35 or distance > radius:
			continue
		var direction := offset / distance
		if offset.y > 0.55:
			direction = (direction + Vector3.UP * 0.78).normalized()
		var force := pull_force * float(enemy.call("get_magnetic_response")) * lerpf(1.25, 0.45, distance / radius)
		enemy.call("apply_magnetic_force", direction * force, delta, &"pull")

	_field_pulse_cd -= delta
	if _field_pulse_cd <= 0.0:
		_field_pulse_cd = 0.28
		var host := player.cannon_effects_root if is_instance_valid(player.cannon_effects_root) else player.get_parent()
		Effects.spawn_shockwave_ring(host, field_center, 1.45, Color(0.24, 0.88, 1.0, 0.45), 0.26)


func detach(sound: SoundManager) -> void:
	field_active = false
	field_enemy = null
	_field_tracks_enemy = false
	_detach_tether(sound)


func _detach_tether(sound: SoundManager) -> void:
	if not tethering:
		return
	tethering = false
	tension = 0.0
	if sound != null:
		sound.set_mag_tether_loop(false)
		sound.play_mag_release()


func _forge(player, sand: SandTerrain, sound: SoundManager, hit: Dictionary) -> String:
	if hit.is_empty():
		return "钢化枪 · 瞄准隆起磁体"
	var raised: Vector3 = hit.raised
	var harden := not sand.is_hardened_magnet_cluster(raised)
	var result := sand.set_magnetized_cluster_hardened(raised, harden)
	if not result.ok:
		return "钢化枪 · 瞄准隆起磁体"
	var host: Node = player.cannon_effects_root if is_instance_valid(player.cannon_effects_root) else player.get_parent()
	var tint := GOLD if harden else CYAN
	Effects.spawn_detonation_beam(host, player.get_shoulder_muzzle_world_pos(), hit.position, tint)
	Effects.spawn_shockwave_ring(host, hit.position, clampf(result.radius, 1.2, 5.0), tint, 0.38, hit.normal)
	Effects.spawn_enemy_hit_sparks(host, hit.position, hit.normal, tint, 12)
	if sound != null:
		if harden:
			sound.play_harden_forge()
		else:
			sound.play_harden_release()
	return "钢化完成 · 持久磁体" if harden else "解除钢化 · 恢复普通磁体"
