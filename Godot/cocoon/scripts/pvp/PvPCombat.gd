extends RefCounted

const NetInput = preload("res://scripts/pvp/PvPInput.gd")
const Fighter = preload("res://scripts/pvp/PvPPlayer.gd")
const NetworkTerrain = preload("res://scripts/pvp/PvPTerrainSync.gd")
const Config = preload("res://scripts/arena/ArenaPhysicsConfig.gd")

signal shot(slot: int, from: Vector3, to: Vector3, charge: float, hits: int)
signal tool_effect(at: Vector3, kind: int)

var terrain: NetworkTerrain
var _simultaneous := false
var _pending_hits := {}


func begin_tick() -> void:
	_simultaneous = true


func flush_hits() -> void:
	for target: Fighter in _pending_hits:
		var hit: Array = _pending_hits[target]
		target.apply_hit(hit[0], hit[1])
	_pending_hits.clear()
	_simultaneous = false


func tick_tools(player: Fighter, command: Array, delta: float, fighters: Array[Fighter]) -> void:
	player.cannon_cooldown = maxf(0.0, player.cannon_cooldown - delta)
	player.sculpt_cooldown = maxf(0.0, player.sculpt_cooldown - delta)
	player.harden_cooldown = maxf(0.0, player.harden_cooldown - delta)
	player.demag_cooldown = maxf(0.0, player.demag_cooldown - delta)
	player.reversal_time = maxf(0.0, player.reversal_time - delta)
	if player.wall_charges < Player.MAX_VERTICAL_WALL_CHARGES:
		player.wall_recharge -= delta
		if player.wall_recharge <= 0.0:
			player.wall_charges += 1
			player.wall_recharge = Player.VERTICAL_WALL_RECHARGE_TIME
	var flags: int = command[4]
	if flags & NetInput.SCULPT and player.sculpt_cooldown <= 0.0:
		player.sculpt_cooldown = 0.38
		_sculpt(player, command[5])
	if flags & NetInput.HARDEN and player.harden_cooldown <= 0.0:
		player.harden_cooldown = 0.38
		_harden(player)
	if flags & NetInput.DEMAG and player.demag_cooldown <= 0.0:
		player.demag_cooldown = 0.60
		_demagnetize(player)
	if flags & NetInput.FIRE:
		if player.cannon_cooldown <= 0.0:
			player.cannon_held = true
			player.cannon_charge = minf(1.0, player.cannon_charge + delta / player.get_effective_charge_duration())
	elif player.cannon_held:
		fire(player, player.cannon_charge, fighters)
		player.cannon_held = false
		player.cannon_charge = 0.0
		player.cannon_cooldown = Config.cannon_cooldown


func _sculpt(player: Fighter, tool: int) -> void:
	var hit := player.trace_aim(38.0)
	if hit.get("collider") != terrain:
		return
	var point: Vector3 = hit.position
	if terrain.get_vertical_magnetic_wall(hit.shape) != null or not terrain.can_build_at(point):
		return
	var forward := player.view_direction()
	forward = Vector3(forward.x, 0.0, forward.z).normalized()
	if tool == 2:
		_place_vertical(player, point, forward)
		return
	var length := Player.SCULPT_RAMP_LENGTH if tool == 1 else 10.0
	var end := point + forward * length
	if tool == 0:
		var side := forward.cross(Vector3.UP)
		terrain.preview_sculpt_wall(PackedVector3Array([point - side * 4, point, point + side * 4]), 4.0, 1.15)
	else:
		terrain.preview_sculpt_ramp(point, end, point.y + 4.3, 2.7)
	var result := terrain.commit_sculpt_preview()
	if result.ok:
		tool_effect.emit(point, tool)


func _place_vertical(player: Fighter, aimed_point: Vector3, forward: Vector3) -> void:
	if player.wall_charges <= 0:
		return
	var horizontal := player.velocity.slide(Vector3.UP)
	var speed := horizontal.length()
	var moving_fast := speed >= Player.WALL_REVERSAL_MIN_SPEED
	var center := aimed_point
	if moving_fast:
		forward = horizontal / speed
		center = player.global_position + forward * clampf(speed * 0.20, 3.8, 7.2)
		center.y = terrain.get_height_at_world_pos(center)
	if player.global_position.distance_to(center) < 1.5:
		return
	var wall := terrain.deploy_wall(center, forward.cross(Vector3.UP))
	if wall == null:
		return
	if player.wall_charges == Player.MAX_VERTICAL_WALL_CHARGES:
		player.wall_recharge = Player.VERTICAL_WALL_RECHARGE_TIME
	player.wall_charges -= 1
	if moving_fast:
		player.reversal_wall = wall
		player.reversal_velocity = horizontal
		player.reversal_time = Player.WALL_REVERSAL_WINDOW
	tool_effect.emit(center, 2)


func _harden(player: Fighter) -> void:
	var hit := player.trace_aim(Config.hardening_range)
	if hit.get("collider") != terrain:
		return
	var position := terrain.find_raised_magnet_pos(hit.position)
	if position.is_finite() and terrain.can_build_at(position):
		var hardened := terrain.is_hardened_magnet_cluster(position, 7.5)
		var result := terrain.set_magnetized_cluster_hardened(position, not hardened, 7.5)
		if result.ok:
			tool_effect.emit(position, 3 if not hardened else 4)


func _demagnetize(player: Fighter) -> void:
	var hit := player.trace_aim(35.0)
	if hit.get("collider") == terrain and terrain.can_build_at(hit.position):
		var wall := terrain.get_vertical_magnetic_wall(hit.shape)
		if wall != null:
			if terrain.shatter_vertical_magnetic_wall(wall, player.global_position).shattered:
				tool_effect.emit(hit.position, 4)
		elif terrain.apply_brush_demagnetize(hit.position, 2.8) > 0:
			tool_effect.emit(hit.position, 4)


func fire(player: Fighter, charge: float, fighters: Array[Fighter]) -> void:
	var origin := player.view_origin()
	var forward := player.view_direction()
	var reach := terrain.preset.blast_range
	var hit := player.trace_aim(reach)
	var forced_wall := player.reversal_wall
	var reversing := player.reversal_time > 0.0 and is_instance_valid(forced_wall) \
		and not forced_wall.is_queued_for_deletion() and not forced_wall.hardened
	if reversing:
		var contact := forced_wall.closest_point(origin)
		reversing = contact.distance_to(origin) <= Config.explosion_boost_radius
		if reversing:
			forward = (contact - origin).normalized()
			hit = {"position": contact}
	var hits := _damage_enemies(player, fighters, origin, forward, charge)
	var finish: Vector3 = hit.get("position", origin + forward * reach)
	if reversing:
		var result := terrain.shatter_vertical_magnetic_wall(forced_wall, player.global_position)
		if result.shattered:
			player.apply_wall_reversal(player.reversal_velocity)
			tool_effect.emit(finish, 4)
		player.reversal_wall = null
		player.reversal_time = 0.0
	elif hit.get("collider") == terrain:
		_strike_magnet(player, finish, charge)
	shot.emit(player.slot, origin, finish, charge, hits)


func _strike_magnet(player: Fighter, point: Vector3, charge: float) -> void:
	var raised := terrain.find_raised_magnet_pos(point)
	if not raised.is_finite() or not terrain.can_build_at(raised):
		return
	if charge < Config.shatter_charge_threshold and not terrain.is_unstable_at_world_pos(raised, 2.4):
		if terrain.mark_magnetized_cluster_unstable(raised, 7.5):
			tool_effect.emit(raised, 2)
		return
	var result := terrain.shatter_magnet_cluster_at_world_pos(raised, 7.5, player.global_position)
	if result.shattered:
		if result.has("surface_normal"):
			player.apply_explosion_boost(result.surface_normal, result.closest_surface_dist, result.closest_surface_pos)
		tool_effect.emit(raised, 4)


func _damage_enemies(player: Fighter, fighters: Array[Fighter], origin: Vector3, forward: Vector3, charge: float) -> int:
	var cos_half := cos(deg_to_rad(Config.blast_cone_angle_deg))
	var reach := terrain.preset.blast_range
	var hits := 0
	for target in fighters:
		if target.team == player.team or target.health <= 0:
			continue
		var chest := target.global_position + Vector3.UP
		var offset := chest - origin
		var distance := offset.length()
		if distance < 0.1 or distance > reach:
			continue
		var direction := offset / distance
		var alignment := forward.dot(direction)
		if alignment < cos_half:
			continue
		var query := PhysicsRayQueryParameters3D.create(origin, chest, 3, [player.get_rid()])
		if not player.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			continue
		var falloff := lerpf(1.0, 0.52, distance / reach)
		var focus := lerpf(0.65, 1.0, (alignment - cos_half) / (1.0 - cos_half))
		var momentum := clampf(player.velocity.dot(forward) / 25.0, 0.0, 1.0)
		var damage := maxi(1, roundi((27.0 + 34.0 * charge + 10.0 * momentum) * falloff * focus))
		var impulse := (forward * 0.72 + direction * 0.28 + Vector3.UP * 0.24).normalized()
		var push := impulse * (10.0 + 13.0 * charge + 5.0 * momentum) * falloff * focus
		if _simultaneous:
			var previous: Array = _pending_hits.get(target, [0, Vector3.ZERO])
			_pending_hits[target] = [previous[0] + damage, previous[1] + push]
		else:
			target.apply_hit(damage, push)
		hits += 1
	return hits
