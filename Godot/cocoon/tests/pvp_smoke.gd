extends Node

const Arena = preload("res://scripts/pvp/PvPArena.gd")
const Presets = preload("res://scripts/pvp/PvPMapPresets.gd")
const Fighter = preload("res://scripts/pvp/PvPPlayer.gd")
const Combat = preload("res://scripts/pvp/PvPCombat.gd")
const NetInput = preload("res://scripts/pvp/PvPInput.gd")
const Rules = preload("res://scripts/pvp/PvPRound.gd")
const PlayerScene = preload("res://scenes/pvp/PvPPlayer.tscn")
const Maps := [preload("res://scenes/pvp/SeveredRing.tscn"), preload("res://scenes/pvp/BipolarFoundry.tscn")]

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_check(NetInput.validate([1, Vector2.INF, 0.0, 0.0, 0, 1]).is_empty(), "nonfinite input rejected")
	_check(NetInput.validate([1, Vector2(4, -4), 42.0, 8.0, 65535, 42])[1].length() <= 1.0001,
		"out-of-range inputs bounded")
	for mode in 2:
		var arena := Maps[mode].instantiate() as Arena
		arena.authoritative = true
		add_child(arena)
		await get_tree().physics_frame
		_test_geometry(arena)
		await _test_opening(arena)
		if mode == Presets.RING:
			await _test_outer_lap(arena)
			await _test_terrain_and_reversal(arena)
			await _test_shrapnel_and_shields(arena)
			await _test_rules_and_combat(arena)
		remove_child(arena)
		arena.queue_free()
		await get_tree().process_frame
	print("[pvp_smoke] %s" % ("PASS" if failures == 0 else "%d failed" % failures))
	get_tree().quit(int(failures > 0))


func _test_geometry(arena: Arena) -> void:
	var preset := arena.preset
	var terrain := arena.terrain
	var foundry := preset.mode == Presets.FOUNDRY
	_check(preset.half_size == (Vector2(77, 56) if foundry else Vector2(50, 40)), "map dimensions")
	_check(preset.round_seconds == (120.0 if foundry else 90.0)
		and preset.wins_needed == (5 if foundry else 4), "map-specific match format")
	for lane in preset.team_size:
		var a := preset.spawn(lane)
		var b := preset.spawn(lane + preset.team_size)
		_check(is_equal_approx(a.y, b.y) and is_equal_approx(a.x, -b.x)
			and is_equal_approx(a.z, -b.z), "spawn symmetry")
		_check(is_equal_approx(terrain.get_height_at_world_pos(a), a.y - 0.08)
			and not terrain.can_build_at(a) and not terrain.can_build_at(b), "flat protected spawn")
	_check(is_zero_approx(terrain.get_height_at_world_pos(Vector3.ZERO)), "core elevation")
	# Trace a closed loop on the inset perimeter and check each successive sample.
	var ring_magnetic := 0
	var last := Vector3.INF
	for i in 361:
		var angle := deg_to_rad(float(i))
		var unit := Vector2(cos(angle), sin(angle))
		var low := 0.0
		var high := preset.half_size.length()
		for step in 13:
			var point := unit * (low + high) * 0.5
			if preset._ring_distance(point.x, point.y) < -1.0:
				low = point.length()
			else:
				high = point.length()
		var xz := unit * low
		var world := Vector3(xz.x, 0.0, xz.y)
		world.y = terrain.get_height_at_world_pos(world)
		ring_magnetic += int(terrain.is_magnetized_at_world_pos(world))
		if last.is_finite():
			_check(absf(world.y - last.y) < 1.6, "perimeter has no vertical seams")
		last = world
	_check(ring_magnetic == 361, "outer magnetic loop is continuous")
	if foundry:
		for side in [-1.0, 1.0]:
			for z in [-40.0, -12.0, 12.0, 40.0]:
				var low_point := Vector3(0, 0, z)
				var high_point := Vector3(side * 22, 0, z)
				_check(terrain.get_height_at_world_pos(low_point) < -7.9
					and absf(terrain.get_height_at_world_pos(high_point)) < 0.01, "cooling channel recovery elevation")
				for x in 22:
					var p := Vector3(side * x, 0, z)
					var q := Vector3(side * (x + 1), 0, z)
					_check(not terrain.can_build_at(p) and absf(terrain.get_height_at_world_pos(p)
						- terrain.get_height_at_world_pos(q)) < 1.0, "protected recovery ramp")
		for side in [-1.0, 1.0]:
			var magnet_samples := 0
			var previous := terrain.get_height_at_world_pos(Vector3.ZERO)
			for i in 361:
				var angle := deg_to_rad(float(i))
				var point := Vector3(side * (32.0 - 32.0 * cos(angle)), 0, 36.0 * sin(angle))
				var h := terrain.get_height_at_world_pos(point)
				magnet_samples += int(terrain.is_magnetized_at_world_pos(point))
				_check(absf(h - previous) < 1.5, "figure eight has no vertical seams")
				previous = h
			_check(magnet_samples == 361, "connected magnetic wing")
		_check(absf(_top_hit(arena, 0, 24) - 5.0) < 0.04, "north bridge deck")
		_check(absf(_top_hit(arena, 0, -24) - 5.0) < 0.04, "south bridge deck")
	else:
		_check(is_equal_approx(terrain.get_height_at_world_pos(Vector3(0, 0, 17)), -4.0), "U-channel elevation")
		_check(absf(_top_hit(arena, 10, -16) - 5.0) < 0.04, "upper deck")
		_check(_top_hit(arena, 8, 3) > 3.3, "static basalt cover")


func _top_hit(arena: Arena, x: float, z: float) -> float:
	var query := PhysicsRayQueryParameters3D.create(Vector3(x, 25, z), Vector3(x, -12, z), 3)
	return arena.get_world_3d().direct_space_state.intersect_ray(query).get("position", Vector3.INF).y


func _new_fighter(arena: Arena, point: Vector3, team: int = 0) -> Fighter:
	var fighter := PlayerScene.instantiate() as Fighter
	fighter.team = team
	arena.add_child(fighter)
	fighter.set_sand_terrain(arena.terrain)
	fighter.reset_round(point, -PI / 2.0 if team == 0 else PI / 2.0)
	fighter.connected = true
	return fighter


func _test_opening(arena: Arena) -> void:
	var preset := arena.preset
	var west := _new_fighter(arena, preset.spawn(0))
	var east := _new_fighter(arena, preset.spawn(preset.team_size), 1)
	var peak_speed := 0.0
	var first_shot := 0.0
	var center_time := 0.0
	const STEP := 1.0 / 60.0
	for tick in 480:
		await get_tree().physics_frame
		for fighter in [west, east]:
			var yaw: float = preset.spawn_yaw(fighter.team * preset.team_size)
			fighter.simulate([tick, Vector2.UP, yaw, -0.14, NetInput.SLIDE, 1], STEP)
		peak_speed = maxf(peak_speed, west.velocity.length())
		var a := west.view_origin()
		var b := east.view_origin()
		if first_shot <= 0.0 and a.distance_to(b) <= preset.blast_range:
			var query := PhysicsRayQueryParameters3D.create(a, b, 3)
			if arena.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
				first_shot = tick * STEP
		if absf(west.position.x) <= 5.0:
			center_time = tick * STEP
			break
	_check(peak_speed > 15.0 and center_time > 0.0, "spawn downhill path reaches the combat zone at speed")
	_check(absf(west.position.x + east.position.x) < 1.0, "opening path has symmetric travel")
	_check(first_shot >= (3.0 if preset.mode == Presets.RING else 4.0)
		and first_shot <= (5.0 if preset.mode == Presets.RING else 7.0), "opening engagement timing")
	print("[pvp_smoke] %s opening LOS %.2f s, center %.2f s, peak %.1f m/s" %
		[preset.title, first_shot, center_time, peak_speed])
	west.queue_free()
	east.queue_free()


func _test_outer_lap(arena: Arena) -> void:
	var start := Vector3(0, 0.13, -35.5)
	var fighter := _new_fighter(arena, start)
	fighter.velocity = Vector3.RIGHT * 19.0
	var previous_angle := atan2(start.z, start.x)
	var travel := 0.0
	var fast_ticks := 0
	for tick in 2160:
		await get_tree().physics_frame
		var point := fighter.position
		var distance := arena.preset._ring_distance(point.x, point.z)
		var normal := Vector3(
			arena.preset._ring_distance(point.x + 0.25, point.z) - distance, 0,
			arena.preset._ring_distance(point.x, point.z + 0.25) - distance).normalized()
		var steer := (Vector3.UP.cross(-normal) - normal * ((distance + 0.5) * 0.34)).normalized()
		var yaw := atan2(-steer.x, -steer.z)
		fighter.simulate([tick, Vector2.UP, yaw, -0.14, NetInput.SLIDE, 1], 1.0 / 60.0)
		var angle := atan2(point.z, point.x)
		travel += angle_difference(previous_angle, angle)
		previous_angle = angle
		fast_ticks += int(fighter.velocity.length() >= 11.0)
		if absf(travel) >= TAU:
			break
	_check(absf(travel) >= TAU and fast_ticks >= 440, "continuous lap with sustained speed on the magnetic perimeter")
	print("[pvp_smoke] outer lap %.2f turns, %.2f s at 11+ m/s" % [absf(travel) / TAU, fast_ticks / 60.0])
	fighter.queue_free()


func _test_shrapnel_and_shields(arena: Arena) -> void:
	var terrain := arena.terrain
	var shooter_at := Vector3(-9, 0, 26)
	var target_at := Vector3(7, 0, 26)
	shooter_at.y = terrain.get_height_at_world_pos(shooter_at) + 0.08
	target_at.y = terrain.get_height_at_world_pos(target_at) + 0.08
	var shooter := _new_fighter(arena, shooter_at)
	var target := _new_fighter(arena, target_at, 1)
	var combat := Combat.new()
	combat.terrain = terrain
	await get_tree().physics_frame
	var aim := shooter.view_origin().direction_to(target.global_position + Vector3.UP)
	shooter.simulate([1, Vector2.ZERO, atan2(-aim.x, -aim.z), asin(aim.y), 0, 2], 1.0 / 60.0)
	combat.fire(shooter, 1.0)
	combat.advance_shrapnel(0.1)
	_check(target.shield == Fighter.MAX_SHIELD, "pointing at a player without shattering causes no damage")

	var at := Vector3(0, terrain.get_height_at_world_pos(Vector3(0, 0, 26)), 26)
	var wall := terrain.deploy_wall(at, Vector3.BACK)
	_check(is_instance_valid(wall), "valid shrapnel test wall")
	if is_instance_valid(wall):
		await get_tree().physics_frame
		combat.fire(shooter, 1.0)
		_check(target.shield == Fighter.MAX_SHIELD, "wall shatter takes travel time to hit")
		var initial_velocity := Vector3.RIGHT * 20.0
		target.velocity = initial_velocity
		for tick in 30:
			combat.advance_shrapnel(1.0 / 60.0)
		_check(target.shield == 0.0 and target.health > 0 and target.health < Fighter.MAX_HEALTH,
			"aimed full burst breaks the shield but cannot one-shot a full target")
		_check(is_equal_approx(target.velocity.x, 15.0) and target.shield_break_remaining > 0.0,
			"shield breaks apply exactly one 25 percent horizontal slowdown")
		target.apply_shrapnel_damage(4)
		_check(is_equal_approx(target.velocity.x, 15.0), "unshielded follow-up pellets do not slow again")

	target.reset_round(target_at + Vector3.BACK * 4.0, PI / 2.0)
	var friendly := _new_fighter(arena, target_at)
	var miss_wall := terrain.deploy_wall(at, Vector3.BACK)
	_check(is_instance_valid(miss_wall), "second wall for the off-axis and friendly tests")
	if is_instance_valid(miss_wall):
		await get_tree().physics_frame
		combat.fire(shooter, 1.0)
		for tick in 30:
			combat.advance_shrapnel(1.0 / 60.0)
		_check(target.shield == Fighter.MAX_SHIELD, "missed aim cannot lock onto a nearby opponent")
		_check(friendly.shield == Fighter.MAX_SHIELD, "friendly pellets cause no damage")
	friendly.queue_free()

	target.reset_round(target_at, PI / 2.0)
	target.velocity = Vector3(16, 4, 0)
	target.apply_shrapnel_damage(40)
	_check(target.health == Fighter.MAX_HEALTH and target.shield == 10.0 and target.velocity == Vector3(16, 4, 0)
		and target.shield_break_remaining == 0.0, "intact shield absorbs damage without changing velocity")
	target.advance_shield(Fighter.SHIELD_RECHARGE_DELAY - 0.5)
	_check(target.shield == 10.0, "shield does not recharge early")
	target.advance_shield(1.0)
	_check(is_equal_approx(target.shield, 20.0), "shield recharges at the configured rate after delay")
	combat.clear_shrapnel()
	shooter.queue_free()
	target.queue_free()


func _test_terrain_and_reversal(arena: Arena) -> void:
	var terrain := arena.terrain
	var other := Maps[0].instantiate() as Arena
	other.position.y = -100.0
	add_child(other)
	var area := Vector3(-2, 0, -25)
	terrain.preview_sculpt_ramp(area, area + Vector3.RIGHT * 13.0, 4.0, 2.7)
	_check(terrain.commit_sculpt_preview(true).ok, "native sand ramp commit")
	var tip := Vector3(10, 0, -25)
	_check(terrain.get_height_at_world_pos(tip) > 2.5 and terrain.is_magnetized_at_world_pos(tip),
		"native magnetic ramp height and magnetization")
	terrain.set_magnetized_cluster_hardened(tip, true)
	terrain.preview_sculpt_wall(PackedVector3Array([Vector3(-43, 8, 0), Vector3(-36, 8, 0)]), 4.5)
	_check(not terrain.commit_sculpt_preview(true).ok, "spawn mask blocks intersecting wall cells")
	var wall := terrain.deploy_wall(Vector3(19, terrain.get_height_at_world_pos(Vector3(19, 0, -25)), -25), Vector3.BACK)
	_check(is_instance_valid(wall), "vertical wall placement")
	if wall == null:
		other.queue_free()
		return
	var update := terrain.collect_changes()
	other.terrain.apply_state(terrain.revision, update.cells, update.walls)
	var replica_tip := tip - Vector3.UP * 100.0
	_check(is_equal_approx(terrain.get_height_at_world_pos(tip) - 100.0,
		other.terrain.get_height_at_world_pos(replica_tip))
		and terrain.hardened == other.terrain.hardened and terrain.magnetized == other.terrain.magnetized,
		"height, magnetization and hardening match on replica")
	_check(other.terrain.get_child_count() == terrain.get_child_count(), "replica received vertical wall")
	var tether_start := wall.global_position + Vector3.RIGHT * 10.0
	tether_start.y = terrain.get_height_at_world_pos(tether_start) + 0.08
	var tether := _new_fighter(arena, tether_start, 1)
	await get_tree().physics_frame
	var aim := tether.view_origin().direction_to(wall.global_position)
	var pull: Array = [1, Vector2.ZERO, atan2(-aim.x, -aim.z), asin(aim.y), NetInput.TETHER, 2]
	tether.update_tether(pull)
	_check(tether.tether_anchor().is_finite(), "player can latch onto a shared vertical magnet")
	for tick in 15:
		await get_tree().physics_frame
		tether.simulate(pull, 1.0 / 60.0)
	_check(tether.velocity.x < -3.0, "native magnetic pull accelerates the player")
	pull[4] = 0
	tether.update_tether(pull)
	_check(not tether.tether_anchor().is_finite(), "release detaches tether")
	tether.queue_free()
	var fighter := _new_fighter(arena, wall.global_position - Vector3.RIGHT * 5.0 - Vector3.UP * 2.0)
	fighter.velocity = Vector3.RIGHT * 17.0
	fighter.reversal_wall = wall
	fighter.reversal_velocity = fighter.velocity
	fighter.reversal_time = 0.35
	var combat := Combat.new()
	combat.terrain = terrain
	await get_tree().physics_frame
	combat.fire(fighter, 0.25)
	_check(fighter.velocity.x < -17.0 and fighter.velocity.y > 6.0 and wall.is_queued_for_deletion(),
		"cannon reverses high-speed approach and lifts player")
	await get_tree().process_frame
	await get_tree().process_frame
	var removed := terrain.collect_changes()
	other.terrain.apply_state(terrain.revision, removed.cells, removed.walls)
	_check(removed.walls.is_empty(), "replica removes destroyed wall")
	terrain.restore_preset(true)
	_check(terrain.revision == 0 and is_zero_approx(terrain.get_height_at_world_pos(tip))
		and not terrain.is_hardened_at_world_pos(tip), "reset restores map and steel state")
	fighter.queue_free()
	other.queue_free()


func _test_rules_and_combat(arena: Arena) -> void:
	var a := _new_fighter(arena, Vector3(-4, 0.1, -6))
	var friendly := _new_fighter(arena, Vector3(-1, 0.1, -6))
	var b := _new_fighter(arena, Vector3(5, 0.1, -6), 1)
	var fighters: Array[Fighter] = [a, b, friendly]
	await get_tree().physics_frame
	var rules := Rules.new()
	rules.preset = arena.preset
	rules.start_round()
	rules.start_live()
	rules.seconds = 20.0
	a.position = Vector3.ZERO
	b.position = Vector3(1, 0, 0)
	rules.step_live(1.0, fighters)
	_check(rules.core_team == -1 and is_zero_approx(rules.core_hold), "contested capture resets progress")
	b.position = Vector3(10, 0, 0)
	for tick in 300:
		rules.step_live(1.0 / 60.0, fighters)
	_check(rules.phase == Rules.Phase.INTERMISSION and rules.score.x == 1, "five seconds of single-team capture")
	rules.score.x = 3
	rules.start_round()
	rules.start_live()
	b.health = 0
	rules.step_live(1.0 / 60.0, fighters)
	_check(rules.phase == Rules.Phase.FINISHED and rules.score.x == 4, "BO7 ends on four wins")
	a.reset_round(arena.preset.spawn(0), arena.preset.spawn_yaw(0))
	_check(a.health == 100 and a.shield == Fighter.MAX_SHIELD and a.wall_charges == 2 and is_zero_approx(a.cannon_charge), "round resets equipment and health")
	for fighter in fighters:
		fighter.queue_free()


func _check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		printerr("[pvp_smoke] FAIL: ", description)
