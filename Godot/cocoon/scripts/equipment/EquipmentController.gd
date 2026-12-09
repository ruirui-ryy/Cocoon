extends RefCounted

const Config = preload("res://scripts/arena/ArenaPhysicsConfig.gd")
const Effects = preload("res://scripts/arena/ArenaVFX.gd")
const GOLD := Color(1.0, 0.56, 0.14)
const CYAN := Color(0.24, 0.88, 1.0)

enum OrbState { INACTIVE, FLYING, STUCK }

var orb_state := OrbState.INACTIVE
var orb_pos := Vector3.ZERO
var orb_vel := Vector3.ZERO
var orb_normal := Vector3.UP
var orb_remaining: float = 0.0
var orb_cooldown: float = 0.0
var grapple_cooldown: float = 0.0
var _grapple_elapsed: float = 0.0
var _grapple_rope_length: float = 0.0
var _grapple_tracks_orb := false
var tethering := false
var anchor_pos := Vector3.ZERO
var tension := 0.0
var field_active := false
var field_center := Vector3.ZERO
var field_enemy: Node3D
var _field_tracks_enemy := false
var _magnetic_wall: WeakRef
var effective_field_radius := 0.0
var pulled_enemy_positions := PackedVector3Array()
var sand_spraying := false
var _hardening_cooldown := 0.0


func get_range(weapon_id: StringName, loadout) -> float:
	if weapon_id == &"hardening_gun":
		return Config.hardening_range
	return Config.mag_gun_range * loadout.get_stat_mult("mag_range_mult")


func aim(player, sand: SandTerrain, weapon_id: StringName) -> Dictionary:
	var origin: Vector3 = player.camera.global_position
	var forward: Vector3 = -player.camera.global_basis.z
	var reach := get_range(weapon_id, player.get_equipment_loadout())
	if weapon_id == &"sand_sculptor_gun":
		reach = minf(player.ray_length, 38.0)
	var mask: int = player.collision_mask
	if weapon_id == &"magnetic_gun":
		mask |= 8
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * reach, mask, [player.get_rid()])
	var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(query)
	var collider: Object = hit.get("collider")
	if weapon_id == &"magnetic_gun" and orb_state == OrbState.STUCK:
		var orb_offset := field_center - origin
		var along_ray := orb_offset.dot(forward)
		var ray_end: Vector3 = hit.get("position", origin + forward * reach)
		if along_ray > 0.0 and orb_offset.length_squared() <= reach * reach \
				and (along_ray <= origin.distance_to(ray_end) + 0.45 or collider == field_enemy) \
				and orb_offset.slide(forward).length_squared() <= 2.6 * 2.6:
			return {"kind": &"magnet", "position": field_center, "normal": orb_normal, "orb": true}
	if is_instance_valid(sand) and collider == sand:
		if weapon_id == &"sand_sculptor_gun":
			return {"position": hit.position}
		var raised := sand.find_raised_magnet_pos(hit.position)
		if raised.is_finite():
			return {"kind": &"magnet", "position": hit.position, "normal": hit.normal, "raised": raised,
				"wall": sand.get_vertical_magnetic_wall(hit.shape)}
	elif weapon_id == &"magnetic_gun" and _is_magnetic_enemy(collider):
		return {"kind": &"enemy", "position": hit.position, "normal": hit.normal, "enemy": collider}
	return {}


func _is_magnetic_enemy(candidate) -> bool:
	return (is_instance_valid(candidate) and candidate is Node3D
		and not candidate.is_queued_for_deletion() and candidate.is_in_group("arena_enemies")
		and candidate.get("_dead") != true and candidate.has_method("get_magnetic_response")
		and float(candidate.call("get_magnetic_response")) > 0.05)


func fire_hardening(player: Player, sand: SandTerrain, sound: SoundManager, hit: Dictionary) -> String:
	if _hardening_cooldown > 0.0:
		return ""
	_hardening_cooldown = Config.hardening_cooldown
	player.trigger_shoulder_recoil(0.7, false)
	return _forge(player, sand, sound, hit)


func engage_magnetic(player: Player, sound: SoundManager, hit: Dictionary) -> void:
	if tethering or hit.get("kind") != &"magnet" or grapple_cooldown > 0.0:
		return
	var wall: CollisionShape3D = hit.get("wall")
	_magnetic_wall = weakref(wall) if wall != null else null
	tethering = true
	anchor_pos = hit.position
	_grapple_tracks_orb = hit.get("orb", false)
	_grapple_elapsed = 0.0
	_grapple_rope_length = maxf(
		(anchor_pos - (player.global_position + Vector3.UP * 0.9)).length(),
		Config.mag_gun_detach_distance + 1.5
	)
	tension = 0.5
	var host: Node = player.cannon_effects_root if is_instance_valid(player.cannon_effects_root) else player.get_parent()
	Effects.spawn_shockwave_ring(host, anchor_pos, 2.4, Color(0.66, 0.30, 1.0, 0.58), 0.28, hit.normal)
	if is_instance_valid(sound):
		sound.play_mag_latch()
		sound.set_mag_tether_loop(true, tension)


func launch_magnetic_orb(player: Player, sound: SoundManager) -> bool:
	if orb_cooldown > 0.0:
		return false
	_clear_orb(sound)
	var forward := (-player.camera.global_basis.z).normalized()
	orb_pos = player.camera.global_position + forward * 1.1
	orb_vel = forward * Config.mag_orb_speed + player.velocity * 0.25
	field_center = orb_pos
	orb_state = OrbState.FLYING
	orb_remaining = 2.5
	orb_cooldown = Config.mag_orb_cooldown
	player.trigger_shoulder_recoil(0.45, false)
	if sound != null:
		sound.play_throw()
	return true


func step_sand_spray(player: Player, sand: SandTerrain, sound: SoundManager, held: bool, pressed: bool, hit: Dictionary, delta: float) -> Dictionary:
	if held and not hit.is_empty():
		var hit_pos: Vector3 = hit.position
		var radius: float = player.fine_brush_radius
		sand_spraying = true
		sand.apply_brush_raise(hit_pos, radius, delta, 5.2)
		sand.update_brush_indicator(true, hit_pos, radius, 1)
		player.sand_raised.emit(hit_pos)
		if is_instance_valid(sound):
			var height_factor := clampf(sand.get_height_at_world_pos(hit_pos) / 6.0, 0.0, 1.0)
			sound.set_magnetize_loop(true, 0.85, height_factor)
	else:
		stop_sand_spray(sand, sound)
	return {"consuming_tool": held or pressed, "prompt": ""}


func stop_sand_spray(sand: SandTerrain, sound: SoundManager) -> void:
	if not sand_spraying:
		return
	sand_spraying = false
	if is_instance_valid(sand):
		sand.update_brush_indicator(false, Vector3.ZERO, 0.0, 0)
	if is_instance_valid(sound):
		sound.set_magnetize_loop(false)


func tick(delta: float, rail_boost_active: bool = false) -> void:
	_hardening_cooldown = maxf(_hardening_cooldown - delta, 0.0)
	var cd_mult := 3.0 if rail_boost_active else 1.0
	orb_cooldown = maxf(orb_cooldown - delta * cd_mult, 0.0)
	if not tethering:
		grapple_cooldown = maxf(grapple_cooldown - delta * cd_mult, 0.0)


func pull(player, sand: SandTerrain, sound: SoundManager, delta: float, move_dir: Vector3, held: bool) -> bool:
	if not tethering:
		return false
	if _grapple_tracks_orb:
		anchor_pos = field_center
	var loadout = player.get_equipment_loadout()
	var offset: Vector3 = anchor_pos - (player.global_position + Vector3.UP * 0.9)
	var distance := offset.length()
	var reach := get_range(&"magnetic_gun", loadout)
	if (not held
			or distance <= Config.mag_gun_detach_distance or distance > reach * 1.35
			or not (_has_magnetic_anchor(sand, anchor_pos) or player.has_preset_magnetic_anchor(anchor_pos))):
		_detach_tether(sound)
		return false
	_grapple_elapsed += delta
	var direction := offset / distance
	var velocity: Vector3 = player.velocity
	var pre_speed := velocity.length()
	var radial := velocity.dot(direction)
	var tangent := velocity - direction * radial
	var taper := smoothstep(0.0, 2.5, distance - Config.mag_gun_detach_distance)
	var safety_speed: float = player.movement_config.slide_max_speed_safety
	match Config.mag_gun_mode:
		0:
			var cap_speed: float = Config.mag_gun_capped_speed * loadout.get_stat_mult("mag_max_speed_mult")
			var acceleration: float = Config.mag_gun_pull_accel * loadout.get_stat_mult("mag_pull_mult")
			radial = move_toward(radial, maxf(radial, cap_speed), acceleration * taper * delta)
			tangent += move_dir.slide(direction) * Config.mag_gun_steer_accel * delta
			var next_vel := direction * radial + tangent
			var speed_ceiling := minf(maxf(pre_speed, cap_speed), safety_speed)
			player.velocity = next_vel.limit_length(speed_ceiling)
		1:
			var cam_fwd: Vector3 = (-player.camera.global_basis.z).normalized()
			if player.has_method("view_direction"):
				cam_fwd = player.view_direction()
			var look_dot := cam_fwd.dot(direction)
			if _grapple_elapsed >= 0.22 and look_dot < -0.05:
				_detach_tether(sound)
				return false
			_grapple_rope_length = clampf(minf(_grapple_rope_length, distance),
				Config.mag_gun_detach_distance + 1.5, reach * 1.35)
			if distance >= _grapple_rope_length - 0.6 and radial < 0.0:
				radial = 0.0
			var pull_accel: float = maxf(Config.mag_gun_pull_accel * 0.62, 28.0) * loadout.get_stat_mult("mag_pull_mult")
			radial = move_toward(radial, maxf(radial, 24.0), pull_accel * taper * delta)
			var tangent_speed := tangent.length()
			radial += minf(tangent_speed * tangent_speed / maxf(distance, 2.8), 45.0) * 0.70 * delta
			var look_tangent := cam_fwd.slide(direction)
			var look_away := clampf(1.0 - maxf(look_dot, 0.0), 0.0, 1.0)
			if look_tangent.length_squared() > 0.04 and look_away > 0.12:
				tangent += (look_tangent.normalized() + move_dir.slide(direction)) \
					* Config.mag_grapple_slingshot_accel * look_away * delta
			var speed_ceiling := minf(maxf(pre_speed, Config.mag_gun_max_speed), safety_speed)
			player.velocity = (direction * radial + tangent).limit_length(speed_ceiling)
		_:
			var max_radial: float = Config.mag_gun_max_speed * loadout.get_stat_mult("mag_max_speed_mult")
			var acceleration: float = Config.mag_gun_pull_accel * loadout.get_stat_mult("mag_pull_mult")
			radial = move_toward(radial, maxf(radial, max_radial), acceleration * taper * delta)
			tangent += move_dir.slide(direction) * Config.mag_gun_steer_accel * delta
			player.velocity = (direction * radial + tangent).limit_length(safety_speed)
	tension = clampf(distance / maxf(reach, 0.1), 0.15, 1.0)
	if sound != null:
		sound.set_mag_tether_loop(true, tension)
	return direction.y > 0.20 or player.velocity.y > 1.8


func is_mag_field_active() -> bool:
	return field_active


func get_mag_field_center() -> Vector3:
	return field_center


func step_magnetic_field(player: Player, _sand: SandTerrain, sound: SoundManager, delta: float) -> void:
	if orb_state == OrbState.INACTIVE:
		return
	if orb_state == OrbState.FLYING:
		orb_vel.y -= 14.0 * delta
		var next_pos := orb_pos + orb_vel * delta
		var mask := player.collision_mask | 2 | 4 | 8
		var query := PhysicsRayQueryParameters3D.create(orb_pos, next_pos, mask, [player.get_rid()])
		var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			orb_pos = next_pos
			field_center = orb_pos
			orb_remaining -= delta
			if orb_remaining <= 0.0:
				_clear_orb(sound)
			return
		orb_state = OrbState.STUCK
		orb_remaining = Config.mag_orb_duration
		orb_normal = hit.normal
		orb_pos = hit.position + orb_normal * 0.45
		field_center = orb_pos
		if _is_magnetic_enemy(hit.collider):
			_field_tracks_enemy = true
			field_enemy = hit.collider
			field_center = field_enemy.global_position + Vector3.UP * 0.5
		var host: Node = player.cannon_effects_root if is_instance_valid(player.cannon_effects_root) else player.get_parent()
		Effects.spawn_shockwave_ring(host, orb_pos, 2.4, Color(0.66, 0.30, 1.0, 0.58), 0.28, orb_normal)
		if sound != null:
			sound.play_mag_latch()
	else:
		orb_remaining -= delta
		if orb_remaining <= 0.0 or (_field_tracks_enemy and not _is_magnetic_enemy(field_enemy)):
			_clear_orb(sound)
			return
		if _field_tracks_enemy:
			field_center = field_enemy.global_position + Vector3.UP * 0.5
	field_active = true

	var loadout := player.get_equipment_loadout()
	var radius := Config.mag_field_radius * loadout.get_stat_mult("mag_range_mult")
	effective_field_radius = radius
	pulled_enemy_positions.clear()
	var pull_force := Config.mag_field_pull_force * loadout.get_stat_mult("mag_pull_mult")
	for candidate: Node in player.get_tree().get_nodes_in_group("arena_enemies"):
		if candidate == field_enemy or not _is_magnetic_enemy(candidate) or not candidate.has_method("apply_magnetic_force"):
			continue
		var enemy := candidate as Node3D
		var offset := field_center - (enemy.global_position + Vector3.UP * 0.45)
		var distance := offset.length()
		if distance < 1.35 or distance > radius:
			continue
		if pulled_enemy_positions.size() < 6:
			pulled_enemy_positions.append(enemy.global_position + Vector3.UP * 0.45)
		var direction := offset / distance
		if offset.y > 0.55:
			direction = (direction + Vector3.UP * 0.78).normalized()
		var force := pull_force * float(enemy.call("get_magnetic_response")) * lerpf(1.25, 0.45, distance / radius)
		enemy.call("apply_magnetic_force", direction * force, delta, &"pull")


func _has_magnetic_anchor(sand: SandTerrain, position: Vector3) -> bool:
	if orb_state == OrbState.STUCK and position.distance_squared_to(field_center) <= 3.0 * 3.0:
		return true
	if _magnetic_wall != null:
		var wall := _magnetic_wall.get_ref() as CollisionShape3D
		return is_instance_valid(wall) and not wall.is_queued_for_deletion()
	return is_instance_valid(sand) and sand.find_raised_magnet_pos(position, sand.cell_size * 2.5).is_finite() \
		and absf(sand.get_height_at_world_pos(position) - position.y) <= maxf(sand.cell_size * 3.0, 1.6)


func detach(sound: SoundManager) -> void:
	_detach_tether(sound)


func clear_all(sound: SoundManager) -> void:
	detach(sound)
	_clear_orb(sound)
	orb_cooldown = 0.0
	grapple_cooldown = 0.0


func _clear_orb(sound: SoundManager) -> void:
	if _grapple_tracks_orb:
		_detach_tether(sound)
	orb_state = OrbState.INACTIVE
	orb_remaining = 0.0
	field_active = false
	pulled_enemy_positions.clear()
	field_enemy = null
	_field_tracks_enemy = false


func _detach_tether(sound: SoundManager) -> void:
	if not tethering:
		return
	tethering = false
	tension = 0.0
	if orb_state == OrbState.INACTIVE:
		field_active = false
	_magnetic_wall = null
	_grapple_tracks_orb = false
	var max_cooldown := Config.mag_grapple_cooldown * 1.25
	grapple_cooldown = clampf(
		Config.mag_grapple_cooldown * clampf(0.45 + _grapple_elapsed * 0.45, 0.45, 1.25),
		minf(1.8, max_cooldown), max_cooldown
	)
	_grapple_elapsed = 0.0
	if sound != null:
		sound.set_mag_tether_loop(false)
		sound.play_mag_release()


static func toggle_hardening(sand: SandTerrain, at: Vector3, radius: float = 14.0) -> Dictionary:
	var harden := not sand.is_hardened_magnet_cluster(at, radius)
	var result := sand.set_magnetized_cluster_hardened(at, harden, radius)
	result["hardened"] = harden
	return result


func _forge(player, sand: SandTerrain, sound: SoundManager, hit: Dictionary) -> String:
	if hit.is_empty():
		return "钢化枪 · 瞄准隆起磁体"
	var raised: Vector3 = hit.raised
	var result := toggle_hardening(sand, raised)
	if not result.ok:
		return "钢化枪 · 瞄准隆起磁体"
	var host: Node = player.cannon_effects_root if is_instance_valid(player.cannon_effects_root) else player.get_parent()
	var harden: bool = result.hardened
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
