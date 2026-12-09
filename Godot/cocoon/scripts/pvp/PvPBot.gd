extends RefCounted

const Fighter = preload("res://scripts/pvp/PvPPlayer.gd")
const Terrain = preload("res://scripts/pvp/PvPTerrainSync.gd")
const NetInput = preload("res://scripts/pvp/PvPInput.gd")

var _elapsed := 0.0
var _bypass_side := 0.0
var _bypass_remaining := 0.0


func sample(fighter: Fighter, fighters: Array[Fighter], terrain: Terrain, core_active: bool, delta: float) -> Array:
	_elapsed += delta
	_bypass_remaining = maxf(0.0, _bypass_remaining - delta)
	var origin := fighter.view_origin()
	var target: Fighter
	var distance := INF
	for enemy in fighters:
		if enemy.team == fighter.team or enemy.health <= 0:
			continue
		var candidate := origin.distance_to(enemy.global_position + Vector3.UP)
		if candidate < distance:
			target = enemy
			distance = candidate
	if target == null:
		return [0, Vector2.ZERO, fighter.rotation.y, fighter.view_pitch(), 0, 1]

	var target_point := target.global_position + Vector3.UP
	var throw_range := minf(terrain.preset.blast_range, 26.0)
	var wall: VerticalMagneticWall
	var build := Vector3.INF
	var aim_point := target_point
	var obstructed := false
	if distance < throw_range:
		var hit := _ray(fighter, origin, target_point)
		if hit.get("collider") == terrain:
			wall = terrain.get_vertical_magnetic_wall(hit.shape)
			if is_instance_valid(wall) and (wall.hardened or wall.is_queued_for_deletion()):
				wall = null
		obstructed = wall == null and not hit.is_empty()
		if hit.is_empty() and not core_active and fighter.wall_charges > 0:
			build = _find_build_point(fighter, terrain, origin, target_point)
			if build.is_finite():
				aim_point = build - Vector3.UP * 0.10

	var aim := aim_point - origin
	var yaw := rotate_toward(fighter.rotation.y, atan2(-aim.x, -aim.z), delta * 3.5)
	var pitch := move_toward(fighter.view_pitch(), atan2(aim.y, aim.slide(Vector3.UP).length()), delta * 2.5)
	var strafe := sin(_elapsed * 1.6 + fighter.slot * 2.1)
	var movement := Vector2(strafe * 0.18 if distance < throw_range else 0.0, -1.0)
	if wall != null or build.is_finite():
		movement = Vector2.ZERO
		_bypass_remaining = 0.0
	elif obstructed or _bypass_remaining > 0.0:
		var lateral := (target_point - origin).slide(Vector3.UP).normalized().cross(Vector3.UP)
		if _bypass_remaining <= 0.0:
			_bypass_remaining = 1.1
			# Bias toward the opposing lane's Z when a trench or a ledge blocks pursuit.
			var shift := target_point.z - fighter.global_position.z
			_bypass_side = signf(shift * lateral.z) if absf(shift) > 1.0 else (1.0 if fighter.slot % 2 == 0 else -1.0)
			if is_zero_approx(_bypass_side):
				_bypass_side = 1.0
		var side_direction := Basis(Vector3.UP, -yaw) * (lateral * _bypass_side)
		movement = Vector2(side_direction.x, side_direction.z)
	if core_active and wall == null:
		var toward_core := -fighter.global_position.slide(Vector3.UP)
		var local_dir := Basis(Vector3.UP, -yaw) * toward_core.normalized()
		movement = Vector2(local_dir.x, local_dir.z) if toward_core.length() > 3.0 else Vector2.ZERO

	var flags := 0
	if fighter.is_on_floor() and not obstructed and wall == null and not build.is_finite() and fmod(_elapsed + fighter.slot * 0.3, 1.75) < delta:
		flags |= NetInput.JUMP
	var aimed := (Basis.from_euler(Vector3(pitch, yaw, 0.0)) * Vector3.FORWARD).dot(aim.normalized()) > 0.9998
	if wall != null and aimed and fighter.reversal_time <= 0.0:
		if not fighter.cannon_held or fighter.cannon_charge < 0.83:
			flags |= NetInput.FIRE
	elif build.is_finite() and aimed and fighter.velocity.slide(Vector3.UP).length() < Player.WALL_REVERSAL_MIN_SPEED:
		flags |= NetInput.SCULPT
	return [0, movement.limit_length(), yaw, clampf(pitch, -1.48, 1.48), flags, 2]


func _find_build_point(fighter: Fighter, terrain: Terrain, origin: Vector3, target: Vector3) -> Vector3:
	var heading := (target - origin).slide(Vector3.UP)
	for reach: float in [6.0, 9.0, 12.0]:
		if reach + 2.0 >= heading.length():
			break
		var candidate := origin + heading.normalized() * reach
		candidate.y = terrain.get_height_at_world_pos(candidate)
		if not terrain.can_build_at(candidate, 3.15):
			continue
		var surface := _ray(fighter, origin, candidate - Vector3.UP * 0.15)
		if surface.get("collider") == terrain and surface.position.distance_to(candidate) < 1.2:
			return candidate
	return Vector3.INF


func _ray(fighter: Fighter, from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, 3, [fighter.get_rid()])
	return fighter.get_world_3d().direct_space_state.intersect_ray(query)
