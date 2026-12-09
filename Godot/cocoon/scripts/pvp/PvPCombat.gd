extends RefCounted

const NetInput = preload("res://scripts/pvp/PvPInput.gd")
const Fighter = preload("res://scripts/pvp/PvPPlayer.gd")
const NetworkTerrain = preload("res://scripts/pvp/PvPTerrainSync.gd")
const Equipment = preload("res://scripts/equipment/EquipmentController.gd")
const Config = preload("res://scripts/arena/ArenaPhysicsConfig.gd")

signal shot(slot: int, from: Vector3, to: Vector3, charge: float)
signal shrapnel_spawned(slot: int, at: Vector3, forward: Vector3, charge: float)
signal hit_confirmed(slot: int, hits: int)
signal tool_effect(at: Vector3, kind: int)
signal fodder_killed(player: Fighter)

var terrain: NetworkTerrain
var _bursts: Array[ArenaShrapnelBurst] = []
var _pending_hits: Dictionary[Fighter, int] = {}
var _fodder_hits: Array = []
var _confirmed_hits: Dictionary[int, int] = {}


func advance_shrapnel(delta: float) -> void:
	for index in range(_bursts.size() - 1, -1, -1):
		var burst := _bursts[index]
		if not is_instance_valid(burst) or burst.is_queued_for_deletion():
			_bursts.remove_at(index)
		else:
			burst.manual_step(delta)
	for target: Fighter in _pending_hits:
		if target.apply_shrapnel_damage(_pending_hits[target]):
			tool_effect.emit(target.global_position + Vector3.UP * 0.9, 6)
	_pending_hits.clear()
	for entry: Array in _fodder_hits:
		var bug: ArenaFodder = entry[0]
		var shooter: Fighter = entry[1]
		if is_instance_valid(bug) and not bug.is_queued_for_deletion():
			bug.take_damage(entry[2], "铁砂霰弹", Vector3.ZERO, false, ArenaVFX.DamageType.PHYSICAL, false)
			if bug.hp <= 0.0 and is_instance_valid(shooter) and shooter.health > 0:
				fodder_killed.emit(shooter)
	_fodder_hits.clear()
	for slot: int in _confirmed_hits:
		hit_confirmed.emit(slot, _confirmed_hits[slot])
	_confirmed_hits.clear()


func clear_shrapnel() -> void:
	for burst in _bursts:
		if is_instance_valid(burst):
			burst.set_physics_process(false)
			burst.hide()
			burst.queue_free()
	_bursts.clear()
	_pending_hits.clear()
	_fodder_hits.clear()
	_confirmed_hits.clear()


func tick_tools(player: Fighter, command: Array, delta: float) -> void:
	player.cannon_cooldown = maxf(0.0, player.cannon_cooldown - delta)
	player.sculpt_cooldown = maxf(0.0, player.sculpt_cooldown - delta)
	player.harden_cooldown = maxf(0.0, player.harden_cooldown - delta)
	player.demag_cooldown = maxf(0.0, player.demag_cooldown - delta)
	player.reversal_time = maxf(0.0, player.reversal_time - delta)
	player.reversal_fire_buffer = maxf(0.0, player.reversal_fire_buffer - delta)
	if player.wall_charges < Player.MAX_VERTICAL_WALL_CHARGES:
		player.wall_recharge -= delta
		if player.wall_recharge <= 0.0:
			player.wall_charges += 1
			player.wall_recharge = Player.VERTICAL_WALL_RECHARGE_TIME
	var flags: int = command[4]
	if flags & NetInput.SCULPT and player.sculpt_cooldown <= 0.0:
		player.sculpt_cooldown = 0.38
		_sculpt(player, command)
	if flags & NetInput.HARDEN and player.harden_cooldown <= 0.0:
		player.harden_cooldown = 0.38
		_harden(player)
	if flags & NetInput.DEMAG and player.demag_cooldown <= 0.0:
		player.demag_cooldown = 0.60
		_demagnetize(player)
	if player.fire_locked:
		player.fire_locked = bool(flags & NetInput.FIRE)
		return
	if flags & NetInput.FIRE_PRESS and (command[5] == NetInput.SMART or command[5] == 2 or player.can_wall_reverse()):
		player.reversal_fire_buffer = Player.WALL_REVERSAL_CLICK_BUFFER
	if player.reversal_fire_buffer > 0.0 and player.can_wall_reverse():
		fire(player, Config.shatter_charge_threshold)
		player.reversal_fire_buffer = 0.0
		player.cannon_held = false
		player.cannon_charge = 0.0
		player.cannon_cooldown = Config.cannon_cooldown
		player.fire_locked = bool(flags & NetInput.FIRE)
		return
	if flags & NetInput.FIRE:
		if player.cannon_cooldown <= 0.0:
			player.cannon_held = true
			player.cannon_charge = minf(1.0, player.cannon_charge + delta / player.get_effective_charge_duration())
	elif player.cannon_held:
		fire(player, player.cannon_charge)
		player.cannon_held = false
		player.cannon_charge = 0.0
		player.cannon_cooldown = Config.cannon_cooldown


func _sculpt(player: Fighter, command: Array) -> void:
	var tool: int = command[5]
	var hit := player.trace_aim(38.0)
	if tool == NetInput.SMART:
		var aim := Vector3.INF
		if hit.get("collider") == terrain:
			if terrain.get_vertical_magnetic_wall(hit.shape) != null:
				return
			aim = hit.position
		var drag: Vector2i = command[6] if command.size() > 6 else Vector2i.ZERO
		if Vector2(drag).length() < Player.SmartSculpt.DEADZONE_PX:
			_place_vertical(player, aim, player.view_direction().slide(Vector3.UP).normalized(), true)
			return
		var direction: Vector2 = command[1]
		if player.commit_smart_stroke(aim, drag, direction.x):
			tool_effect.emit(aim if aim.is_finite() else player.global_position, 1)
		return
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


func _place_vertical(player: Fighter, aimed_point: Vector3, forward: Vector3, smart_tap: bool = false) -> void:
	if player.wall_charges <= 0:
		return
	var horizontal := player.velocity.slide(Vector3.UP)
	var speed := horizontal.length()
	var moving_fast := speed >= Player.WALL_REVERSAL_MIN_SPEED
	var center := aimed_point
	if moving_fast:
		forward = horizontal / speed
	if moving_fast or (smart_tap and not center.is_finite()):
		var lead := clampf(speed * 0.20, 3.8, 7.2) if moving_fast else Player.SMART_WALL_FALLBACK_DISTANCE
		center = player.global_position + forward * lead
		center.y = terrain.get_height_at_world_pos(center)
	if not center.is_finite() or player.global_position.slide(Vector3.UP).distance_to(center.slide(Vector3.UP)) < 1.5:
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
		var result := Equipment.toggle_hardening(terrain, position, 7.5)
		if result.ok:
			tool_effect.emit(position, 3 if result.hardened else 4)


func _demagnetize(player: Fighter) -> void:
	var hit := player.trace_aim(35.0)
	if hit.get("collider") == terrain and terrain.can_build_at(hit.position):
		var wall := terrain.get_vertical_magnetic_wall(hit.shape)
		if wall != null:
			if terrain.shatter_vertical_magnetic_wall(wall, player.global_position).shattered:
				tool_effect.emit(hit.position, 4)
		elif terrain.apply_brush_demagnetize(hit.position, 2.8) > 0:
			tool_effect.emit(hit.position, 4)


func fire(player: Fighter, charge: float) -> void:
	var origin := player.view_origin()
	var forward := player.view_direction()
	var reach := terrain.preset.blast_range
	var hit := player.trace_aim(reach)
	var finish: Vector3 = hit.get("position", origin + forward * reach)
	var result: Dictionary = {}
	if player.can_wall_reverse():
		finish = player.reversal_wall.closest_point(origin)
		result = terrain.shatter_vertical_magnetic_wall(player.reversal_wall, player.global_position)
		if result.shattered:
			player.apply_wall_reversal(player.reversal_velocity)
			tool_effect.emit(finish, 5)
		player.reversal_wall = null
		player.reversal_time = 0.0
	elif hit.get("collider") == terrain:
		result = _strike_magnet(player, hit, charge)
	if result.get("shattered", false):
		var launch := finish + forward * 0.18
		launch.y = maxf(launch.y, terrain.get_height_at_world_pos(launch) + Config.shrapnel_origin_min_clearance)
		var burst := ArenaShrapnelBurst.aimed_burst(terrain.get_parent(), terrain, launch, forward, charge, player)
		burst.set_physics_process(false)
		burst.manual_hit.connect(_on_pellet_hit.bind(player, charge))
		_bursts.append(burst)
		shrapnel_spawned.emit(player.slot, launch, forward, charge)
	shot.emit(player.slot, origin, finish, charge)


func _strike_magnet(player: Fighter, hit: Dictionary, charge: float) -> Dictionary:
	var point: Vector3 = hit.position
	var wall := terrain.get_vertical_magnetic_wall(hit.shape)
	var raised := point if wall != null else terrain.find_raised_magnet_pos(point)
	if not raised.is_finite() or not terrain.can_build_at(raised):
		return {}
	if charge < Config.shatter_charge_threshold and not terrain.is_unstable_at_world_pos(raised, 2.4):
		if terrain.mark_magnetized_cluster_unstable(raised, 7.5):
			tool_effect.emit(point, 2)
		return {}
	var result := terrain.shatter_vertical_magnetic_wall(wall, player.global_position) if wall != null \
		else terrain.shatter_magnet_cluster_at_world_pos(raised, 7.5, player.global_position)
	if result.shattered:
		if result.has("surface_normal"):
			player.apply_explosion_boost(result.surface_normal, result.closest_surface_dist, result.closest_surface_pos)
		tool_effect.emit(raised, 4)
	return result


static func pellet_damage(charge: float, distance: float) -> int:
	var falloff := lerpf(1.0, 0.65, smoothstep(9.0, 26.0, distance))
	return roundi(lerpf(8.0, 10.0, clampf(charge, 0.0, 1.0)) * falloff)


func _on_pellet_hit(target: Object, _point: Vector3, distance: float, shooter: Fighter, charge: float) -> void:
	if not is_instance_valid(shooter):
		return
	var damage := pellet_damage(charge, distance)
	if target is Fighter:
		if target.team == shooter.team or target.health <= 0 or not target.connected:
			return
		var fighter := target as Fighter
		_pending_hits[fighter] = _pending_hits.get(fighter, 0) + damage
	elif target is ArenaFodder and not target.is_queued_for_deletion():
		_fodder_hits.append([target, shooter, damage])
	else:
		return
	_confirmed_hits[shooter.slot] = int(_confirmed_hits.get(shooter.slot, 0)) + 1
