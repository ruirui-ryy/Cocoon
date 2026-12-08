extends RefCounted

const Config = preload("res://scripts/arena/ArenaPhysicsConfig.gd")
const Effects = preload("res://scripts/arena/ArenaVFX.gd")
const GOLD := Color(1.0, 0.56, 0.14)
const CYAN := Color(0.24, 0.88, 1.0)

var tethering := false
var anchor_pos := Vector3.ZERO
var tension := 0.0
var _hardening_cooldown := 0.0


func get_range(weapon_id: StringName, loadout) -> float:
	if weapon_id == &"hardening_gun":
		return Config.hardening_range
	return Config.mag_gun_range * loadout.get_stat_mult("mag_range_mult")


func aim(player, sand: SandTerrain, weapon_id: StringName) -> Dictionary:
	var origin: Vector3 = player.camera.global_position
	var forward: Vector3 = -player.camera.global_basis.z
	var reach := get_range(weapon_id, player.get_equipment_loadout())
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * reach, player.collision_mask, [player.get_rid()])
	var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.get("collider") != sand:
		return {}
	var raised := sand.find_raised_magnet_pos(hit.position)
	if not raised.is_finite():
		return {}
	hit["raised"] = raised
	return hit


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
				anchor_pos = hit.position
				tethering = true
				tension = 0.5
				if sound != null:
					sound.play_mag_latch()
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
		detach(sound)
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


func detach(sound: SoundManager) -> void:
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
