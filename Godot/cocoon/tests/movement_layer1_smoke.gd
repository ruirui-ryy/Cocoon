extends Node

const MovementConfigScript = preload("res://scripts/movement/MovementConfig.gd")
const MovementSolverScript = preload("res://scripts/movement/MovementSolver.gd")
const MovementPlaygroundScript = preload("res://scripts/playground/MovementPlayground.gd")
const MovementPlaygroundHUDScript = preload("res://scripts/playground/MovementPlaygroundHUD.gd")
const PLAYGROUND: PackedScene = preload("res://scenes/playground/MovementPlayground.tscn")

const PHYSICS_DELTA := 1.0 / 60.0
var _failures: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await _test_sound_manager()
	_test_magnetic_curve_solver()
	_test_solver()
	_test_natural_launch_solver()
	_test_landing_solver()
	var sand: SandTerrain = SandTerrain.new()
	sand.grid_size = 32
	sand.cell_size = 0.8
	sand.power_network_enabled = false
	sand.mesh_tile_size = 16
	add_child(sand)
	await _test_sculpting(sand)
	_test_mesh_tile_seams(sand)
	sand.free()

	var playground: MovementPlaygroundScript = PLAYGROUND.instantiate()
	add_child(playground)
	await _test_playground(playground)
	playground.queue_free()
	await get_tree().process_frame
	await _test_halfpipe()
	if _failures == 0:
		print("[movement_l1_smoke] all checks passed")
	else:
		printerr("[movement_l1_smoke] %d check(s) failed" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _test_sound_manager() -> void:
	var sound := SoundManager.new()
	add_child(sound)
	_check(sound._sfx_players.size() == 2, "sound manager should start with two oneshot voices")
	sound.set_slide_loop(1.0, 1.0)
	sound.set_air_wind_loop(1.0, 1.0)
	sound.set_avalanche_loop(1.0)
	for i: int in range(3):
		await get_tree().process_frame
	var playing_loops: int = 0
	for child: Node in sound.get_children():
		if child is AudioStreamPlayer and child.playing:
			playing_loops += 1
	_check(playing_loops == 1 and sound._loop_player.stream == sound._clip_slide_loop, "the shared loop should play only the highest-priority stream")

	sound.play_jump()
	sound.play_jump()
	var voices: int = 0
	for voice: AudioStreamPlayer in sound._sfx_players:
		if voice.playing and voice.stream == sound._clip_jump:
			voices += 1
	_check(voices == 1, "back-to-back jump cues should use one voice")
	sound._process(0.5)
	_check(is_equal_approx(sound._loop_player.volume_db, -31.0), "oneshots should duck the slide loop by 9 dB")
	sound.reset_mix()
	_check(not sound._loop_player.playing and not sound._sfx_players[0].playing, "reset_mix should stop playback")
	for clip: AudioStreamWAV in [sound._clip_jump, sound._clip_land, sound._clip_demagnetize,
			sound._clip_launch, sound._clip_pulverize]:
		sound._play_oneshot(clip, -12.0, 1.0)
	_check(sound._sfx_players.size() == SoundManager.MAX_ONESHOTS, "busy mix should grow up to its four-voice limit")
	var next := SoundManager.new()
	add_child(next)
	_check(next._clip_jump == sound._clip_jump and next._sfx_players.size() == 2,
		"new scene should reuse synthesized clips with its own idle voices")
	next.free()
	sound.reset_mix()
	sound.free()


func _test_magnetic_curve_solver() -> void:
	var cfg = MovementConfigScript.new()
	var normal: Vector3 = Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(70.0))
	var steep: Vector3 = Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(85.0))
	_check(MovementSolverScript.can_adhere_magnetic_curve(normal, 12.0, true, true, cfg), "70-degree magnetized wall should catch a fast slide")
	_check(not MovementSolverScript.can_adhere_magnetic_curve(normal, 12.0, true, false, cfg), "loose sand should not catch a curve slide")
	_check(not MovementSolverScript.can_adhere_magnetic_curve(normal, 3.0, true, true, cfg), "slow slides should peel off")
	_check(not MovementSolverScript.can_adhere_magnetic_curve(normal, 12.0, false, true, cfg), "curve riding should require holding slide")
	_check(not MovementSolverScript.can_adhere_magnetic_curve(steep, 12.0, true, true, cfg), "walls above the maximum angle should not catch")
	cfg.enable_magnetic_curve = false
	_check(not MovementSolverScript.can_adhere_magnetic_curve(normal, 12.0, true, true, cfg), "Layer 4 toggle should disable adhesion")
	cfg.reset_defaults()

	var velocity := Vector3.RIGHT * 12.0
	var downhill: Vector3 = MovementSolverScript.project_onto_plane(Vector3.DOWN, normal).normalized()
	for i: int in range(18):
		var next: Vector3 = MovementSolverScript.step_gravity_slide(velocity, normal, Vector3.ZERO, true, cfg, PHYSICS_DELTA, true).velocity
		_check(absf(next.dot(normal)) < 0.001 and next.dot(downhill) > velocity.dot(downhill) and next.x > 11.0, "curve slide should keep its tangent and turn downhill under gravity")
		velocity = next


func _test_solver() -> void:
	var cfg = MovementConfigScript.new()
	var slope: Vector3 = Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(25.0))
	var downhill: Vector3 = MovementSolverScript.project_onto_plane(Vector3.DOWN, slope).normalized()
	var down: Vector3 = _slide(downhill * 8.0, slope, Vector3.ZERO, true, cfg, 60)
	var up: Vector3 = _slide(-downhill * 8.0, slope, Vector3.ZERO, true, cfg, 36)
	_check(down.length() > 11.0, "25-degree magnetized downhill: expected >11.0 m/s, got %.4f" % down.length())
	_check(up.length() < 6.0, "25-degree magnetized uphill: expected <6.0 m/s, got %.4f" % up.length())
	_check(absf(down.dot(slope)) < 0.0001, "slide velocity must be tangent to the slope")

	for degrees: float in [0.0, 8.0]:
		var normal: Vector3 = Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(degrees))
		var start: Vector3 = MovementSolverScript.project_onto_plane(Vector3.BACK, normal).normalized() * 10.0
		var magnetized: float = _slide(start, normal, Vector3.ZERO, true, cfg, 60).length()
		var loose: float = _slide(start, normal, Vector3.ZERO, false, cfg, 60).length()
		_check(magnetized > loose, "%.0f-degree test: magnetized speed %.4f must exceed loose speed %.4f" % [degrees, magnetized, loose])

	# Remove all speed losses to isolate the effect of steering.
	cfg.slide_friction_magnetized = 0.0
	cfg.slide_air_drag_quad = 0.0
	cfg.slide_carve_scrub = 0.0
	var start: Vector3 = Vector3.FORWARD * 10.0
	var carved: Vector3 = _slide(start, Vector3.UP, Vector3.RIGHT, true, cfg, 24)
	var heading_change: float = rad_to_deg(start.angle_to(carved))
	_check(heading_change > 10.0, "carving: expected >10 degrees of heading change, got %.4f" % heading_change)
	_check(carved.length() <= start.length() + 0.001, "carving added speed: %.4f -> %.4f" % [start.length(), carved.length()])

	cfg.reset_defaults()
	var carryover: Vector3 = MovementSolverScript.step_ground_run(start * 2.0, Vector3.UP, Vector3.FORWARD, false, cfg, PHYSICS_DELTA)
	_check(carryover.length() < 20.0 and carryover.length() > cfg.run_speed, "run solver should bleed slide overspeed gradually")

	var in_air: Vector3 = MovementSolverScript.step_air(start * 2.0, Vector3.RIGHT, cfg, PHYSICS_DELTA)
	_check(is_equal_approx(Vector2(in_air.x, in_air.z).length(), 20.0) and in_air.x > 0.0 and in_air.y < 0.0, "air steering should redirect overspeed while falling")
	var reversing: Vector3 = MovementSolverScript.step_air(Vector3.FORWARD, Vector3.BACK, cfg, 0.1)
	_check(reversing.z > 0.0, "air countersteering should reverse momentum at low speed")

	_check(is_equal_approx(cfg.air_gravity_scale, 0.8), "default airborne gravity scale should be 0.8")
	var jump: Vector3 = Vector3.UP * cfg.jump_velocity
	var reduced_gravity: Vector2 = _measure_air_jump(jump, cfg)
	cfg.air_gravity_scale = 1.0
	var full_gravity: Vector2 = _measure_air_jump(jump, cfg)
	_check(reduced_gravity.x > full_gravity.x and reduced_gravity.y > full_gravity.y,
		"reduced airborne gravity should increase airtime and apex at the same jump speed")
	_check(absf(reduced_gravity.y - 1.54) < 0.1, "default jump should retain an apex near 1.54 m")

	var facet: Vector3 = Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(5.0))
	var clipped: Vector3 = MovementSolverScript.project_onto_plane(start, facet)
	var restored: Vector3 = MovementSolverScript.preserve_seam_momentum(start.length(), clipped, facet, Vector3.UP)
	_check(is_equal_approx(restored.length(), start.length()) and absf(restored.dot(facet)) < 0.0001, "seam restoration should recover minor clipping without leaving the tangent plane")


func _measure_air_jump(velocity: Vector3, cfg) -> Vector2:
	var height: float = 0.0
	var apex: float = 0.0
	var seconds: float = 0.0
	while height >= 0.0:
		velocity = MovementSolverScript.step_air(velocity, Vector3.ZERO, cfg, PHYSICS_DELTA)
		height += velocity.y * PHYSICS_DELTA
		apex = maxf(apex, height)
		seconds += PHYSICS_DELTA
	return Vector2(seconds, apex)


func _test_natural_launch_solver() -> void:
	var cfg = MovementConfigScript.new()
	const LOOKAHEAD := 0.08
	for degrees: float in [15.0, 25.0, 30.0]:
		var normal: Vector3 = Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(degrees))
		var tangent: Vector3 = Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(degrees)) * 15.0
		var crest: Dictionary = MovementSolverScript.evaluate_natural_launch(tangent + normal * 2.0, normal, Vector3.UP, 0.0, 0.0, true, LOOKAHEAD, cfg)
		_check(crest.should_launch and absf(crest.launch_angle_deg - degrees) < 0.01, "%.0f-degree crest should launch at its tangent angle" % degrees)
		_check(crest.launch_velocity.is_equal_approx(tangent), "launch should preserve the true tangent velocity")
		var straight: Dictionary = MovementSolverScript.evaluate_natural_launch(tangent, normal, normal, 0.0, tangent.y * LOOKAHEAD, true, LOOKAHEAD, cfg)
		_check(not straight.should_launch, "a constant slope should hold contact")
		var slow: Dictionary = MovementSolverScript.evaluate_natural_launch(tangent.normalized() * 7.0, normal, Vector3.UP, 0.0, 0.0, true, LOOKAHEAD, cfg)
		_check(not slow.should_launch, "a slow approach should hold contact")

	var flat: Dictionary = MovementSolverScript.evaluate_natural_launch(Vector3.FORWARD * 15.0, Vector3.UP, Vector3.UP, 0.0, 0.0, true, LOOKAHEAD, cfg)
	_check(not flat.should_launch, "flat ground should hold contact")
	var uphill: Vector3 = Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(25.0))
	var valley: Dictionary = MovementSolverScript.evaluate_natural_launch(Vector3.FORWARD * 15.0, Vector3.UP, uphill, 0.0, 0.3, true, LOOKAHEAD, cfg)
	_check(not valley.should_launch, "a concave valley should hold contact")
	cfg.enable_natural_launch = false
	var disabled: Dictionary = MovementSolverScript.evaluate_natural_launch(Vector3.FORWARD * 15.0, Vector3.UP, Vector3.UP, 0.0, -1.0, false, LOOKAHEAD, cfg)
	_check(not disabled.should_launch, "the Layer 2 toggle should suppress natural separation")


func _test_landing_solver() -> void:
	var cfg = MovementConfigScript.new()
	var fall := Vector3.DOWN * 20.0
	var slope: Vector3 = Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(30.0))
	var magnetic: Dictionary = MovementSolverScript.resolve_landing(fall, slope, true, true, cfg)
	var downhill: Vector3 = MovementSolverScript.project_onto_plane(Vector3.DOWN, slope).normalized()
	var horiz_speed: float = Vector2(magnetic.velocity.x, magnetic.velocity.z).length()
	_check(magnetic.speed_out > 10.0 and magnetic.speed_out <= 20.0 and horiz_speed > 8.0 and magnetic.velocity.dot(downhill) > 10.0,
		"vertical impact on a magnetic slope should redirect downhill within the incoming speed")
	var flat: Dictionary = MovementSolverScript.resolve_landing(fall, Vector3.UP, true, true, cfg)
	_check(Vector2(flat.velocity.x, flat.velocity.z).length() < 0.01, "vertical impact on flat ground should have no horizontal speed")

	slope = Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(25.0))
	downhill = MovementSolverScript.project_onto_plane(Vector3.DOWN, slope).normalized()
	var grazing: Dictionary = MovementSolverScript.resolve_landing(downhill * 20.0 - slope * 1.0, slope, true, true, cfg)
	_check(grazing.retention >= 0.95 and grazing.retention <= 1.0, "grazing magnetic landing should retain at least 95% of incoming speed")
	var oblique: Vector3 = downhill * 15.0 - slope * 10.0
	magnetic = MovementSolverScript.resolve_landing(oblique, slope, true, true, cfg)
	var loose: Dictionary = MovementSolverScript.resolve_landing(oblique, slope, true, false, cfg)
	var standing: Dictionary = MovementSolverScript.resolve_landing(oblique, slope, false, true, cfg)
	_check(loose.retention < magnetic.retention and standing.retention < magnetic.retention,
		"standing and loose landings should retain less speed than a magnetic slide")
	cfg.enable_landing_conversion = false
	var disabled: Dictionary = MovementSolverScript.resolve_landing(oblique, slope, true, true, cfg)
	_check(disabled.velocity.is_equal_approx(downhill * 15.0) and disabled.speed_out < magnetic.speed_out and not disabled.converted_slide,
		"disabled conversion should only project onto the contact plane")


func _slide(start: Vector3, normal: Vector3, steer: Vector3, magnetized: bool, cfg, frames: int) -> Vector3:
	var velocity: Vector3 = start
	for i: int in range(frames):
		var result: Dictionary = MovementSolverScript.step_gravity_slide(velocity, normal, steer, magnetized, cfg, PHYSICS_DELTA)
		velocity = result.velocity
	return velocity


func _test_sculpting(sand: SandTerrain) -> void:
	sand.set_terrain_preset(func(_x: float, z: float) -> float: return 2.0 + 0.25 * z)
	await _physics_frames(2)
	var sample := Vector3(1.2, 0.0, 2.0)
	var expected_normal := Vector3(0.0, 1.0, -0.25).normalized()
	_check(is_equal_approx(sand.get_height_at_world_pos(sample), 2.5), "0.8 m terrain should sample world heights")
	_check(sand.get_smooth_normal_at_world_pos(sample).is_equal_approx(expected_normal), "0.8 m terrain should sample world normals")
	var ray := PhysicsRayQueryParameters3D.create(sample + Vector3.UP * 6.0, sample - Vector3.UP * 6.0)
	var collision: Dictionary = sand.get_world_3d().direct_space_state.intersect_ray(ray)
	_check(not collision.is_empty() and is_equal_approx(collision.position.y, 2.5), "heightmap collision should match world heights at 0.8 m spacing")
	sand.set_terrain_preset(func(_x: float, _z: float) -> float: return 0.0)

	var wall_point := Vector3(-4.0, 0.0, 0.0)
	sand.begin_sculpt_preview()
	var wall: Dictionary = sand.preview_sculpt_wall(PackedVector3Array([wall_point, wall_point + Vector3.BACK * 4.0]), 2.8)
	var wall_center := wall_point + Vector3.BACK * 2.0
	var preview_height := sand.get_preview_add_at_world_pos(wall_center)
	_check(wall.ok and preview_height > 1.0, "wall preview should raise the center")
	_check(preview_height > sand.get_preview_add_at_world_pos(wall_point), "wall tip should taper below the center")
	_check(is_zero_approx(sand.get_height_at_world_pos(wall_center)), "preview must leave terrain unchanged")
	_check(sand.commit_sculpt_preview(true).ok and is_equal_approx(sand.get_height_at_world_pos(wall_center), preview_height)
		and sand.is_magnetized_at_world_pos(wall_center), "wall commit should match the preview and magnetize cells")

	var ramp_start := Vector3(2.0, 0.0, -4.0)
	var ramp_end := Vector3(2.0, 0.0, 3.0)
	var ramp: Dictionary = sand.preview_sculpt_ramp(ramp_start, ramp_end, 3.5)
	_check(ramp.ok and sand.commit_sculpt_preview(true).ok, "ramp preview and commit should succeed")
	var start_height: float = sand.get_height_at_world_pos(ramp_start + Vector3.BACK)
	var mid_height: float = sand.get_height_at_world_pos(ramp_start.lerp(ramp_end, 0.55))
	var crest_height: float = sand.get_height_at_world_pos(ramp_end)
	_check(start_height < mid_height and mid_height < crest_height and sand.is_magnetized_at_world_pos(ramp_end), "ramp should rise to a magnetized crest")

	var normal: Vector3 = sand.get_smooth_normal_at_world_pos(ramp_start.lerp(ramp_end, 0.5))
	_check(normal.is_normalized() and normal.y > 0.0 and normal.z < -0.1, "expected a normalized upward slope normal, got %s" % normal)

	var brush := Vector3(5.0, 0.0, -4.0)
	sand.apply_brush_raise(brush, 1.6, 0.2, 4.6)
	var raised: float = sand.get_height_at_world_pos(brush)
	_check(raised > 0.4 and sand.is_magnetized_at_world_pos(brush), "fine brush should raise and magnetize cells")
	sand.update_vacuum_visual(true, brush, brush + Vector3.UP * 2.0, 2.5)
	var dig: Dictionary = sand.apply_vacuum_suction(brush, 2.5, 0.2)
	sand.update_vacuum_visual(false, Vector3.ZERO, Vector3.ZERO, 0.0)
	_check(dig.modified and dig.demagnetized_count > 0 and dig.volume_removed > 0.0, "vacuum should report soil removal and demagnetization")
	_check(sand.get_height_at_world_pos(brush) < raised and not sand.is_magnetized_at_world_pos(brush), "vacuum should lower and demagnetize the brush cells")

	sand.set_terrain_preset(func(_x: float, _z: float) -> float: return 0.0)
	var eruption_point := Vector3(5.2, 0.0, -4.4)
	sand.preview_sculpt_wall(PackedVector3Array([eruption_point]), 3.0)
	_check(sand.commit_sculpt_preview(false).ok, "animated wall commit should enqueue an eruption")
	await _physics_frames(4)
	var animating: float = sand.get_height_at_world_pos(eruption_point)
	_check(animating > 0.0 and animating < 3.0, "animated wall should pass through intermediate heights")
	sand.preview_sculpt_wall(PackedVector3Array([eruption_point]), 2.0)
	var target: float = animating + sand.get_preview_add_at_world_pos(eruption_point)
	_check(sand.commit_sculpt_preview(false).ok, "overlapping stroke should commit during an eruption")
	await _physics_frames(20)
	_check(is_equal_approx(sand.get_height_at_world_pos(eruption_point), target), "overlapping eruption should reach its preview target")

	sand.preview_sculpt_wall(PackedVector3Array([brush]), 2.0)
	sand.commit_sculpt_preview(false)
	sand.set_terrain_preset(func(_x: float, _z: float) -> float: return 0.0)
	_check(is_zero_approx(sand.get_preview_add_at_world_pos(brush)) and is_zero_approx(sand.get_height_at_world_pos(brush)), "preset should discard a queued eruption and clear preview")


func _test_mesh_tile_seams(sand: SandTerrain) -> void:
	var world := sand.to_global(sand._vertices[8 * sand.grid_size + 16])
	sand.apply_brush_raise(world, 1.75, 0.6)
	sand.step_simulation()
	var left := sand.terrain_mesh.get_child(0) as MeshInstance3D
	var right := sand.terrain_mesh.get_child(1) as MeshInstance3D
	var left_arrays := (left.mesh as ArrayMesh).surface_get_arrays(0)
	var right_arrays := (right.mesh as ArrayMesh).surface_get_arrays(0)
	var seam_left := 8 * 17 + 16
	var seam_right := 8 * 16
	var left_vertex: Vector3 = left_arrays[Mesh.ARRAY_VERTEX][seam_left]
	var right_vertex: Vector3 = right_arrays[Mesh.ARRAY_VERTEX][seam_right]
	_check(left_vertex.is_equal_approx(right_vertex)
		and is_equal_approx(left_vertex.y, sand.get_height_at_world_pos(world)),
		"sculpting across render tiles should update both copies of the seam vertex")
	_check(left_arrays[Mesh.ARRAY_NORMAL][seam_left].is_equal_approx(right_arrays[Mesh.ARRAY_NORMAL][seam_right]),
		"render tiles should share normals at the seam")
	var empty := sand._baseline_heights.duplicate()
	sand.restore_terrain_preset()
	_check(sand.heights == empty and is_zero_approx(sand.get_height_at_world_pos(world)),
		"cached preset should reset sculpting")


func _test_playground(playground: MovementPlaygroundScript) -> void:
	var sand: SandTerrain = playground.get_node_or_null("SandTerrain")
	var player: Player = playground.get_node_or_null("Player")
	_check(sand != null and player != null and playground.has_node("MovementPlaygroundHUD"), "playground should instantiate terrain, player and HUD")
	if sand == null or player == null:
		return

	for property: String in MovementConfigScript.DEFAULTS:
		var default: Variant = MovementConfigScript.DEFAULTS[property]
		player.movement_config.set(property, not default if default is bool else default + 1.0)
	player.movement_config.reset_defaults()
	for property: String in MovementConfigScript.DEFAULTS:
		_check(player.movement_config.get(property) == MovementConfigScript.DEFAULTS[property], "reset_defaults failed to restore %s" % property)

	var loose_lane := Vector3(-2.0, 0.0, 14.0)
	var magnetic_lane := Vector3(-18.5, 0.0, loose_lane.z)
	var pit := Vector3(17.5, 0.0, -14.0)
	_check(sand.grid_size == 180 and is_equal_approx(sand.cell_size, 0.8) and not player.lift_enabled, "playground scene should use a 180 grid at 0.8 m spacing and disable E lift")
	_check(sand.is_magnetized_at_world_pos(magnetic_lane) and not sand.is_magnetized_at_world_pos(loose_lane), "slope lab should provide two different surfaces")
	_check(is_equal_approx(sand.get_height_at_world_pos(magnetic_lane), sand.get_height_at_world_pos(loose_lane)), "both slope lanes should have the same profile")
	sand.apply_brush_raise(pit, 1.6, 0.5)
	playground.reset_playground_terrain()
	_check(is_zero_approx(sand.get_height_at_world_pos(pit)) and not sand.is_magnetized_at_world_pos(pit), "reset should restore the flat loose sculpt pit")

	for zone: int in range(4):
		playground.teleport_to_zone(zone)
		_check(player.global_position.distance_to(MovementPlaygroundScript.ZONE_SPAWNS[zone]) <= 10.0, "zone %d should move the player to its spawn" % (zone + 1))
		_check(player.velocity.is_zero_approx(), "teleport should clear momentum")

	playground.teleport_to_zone(0)
	await _physics_frames(35)
	var telemetry: Dictionary = player.get_movement_telemetry()
	_check(telemetry.on_floor and telemetry.surface_kind == "ground", "drop-in spawn should settle on the static deck")
	player.teleport_to(Vector3(magnetic_lane.x, sand.get_height_at_world_pos(magnetic_lane) + 0.7, magnetic_lane.z), 0.0)
	await _physics_frames(35)
	telemetry = player.get_movement_telemetry()
	_check(telemetry.on_floor and telemetry.surface_kind == "magnetized", "left lane should register a magnetized floor contact")

	var loose_speed: float = await _test_drop_in(player, -2.0, "loose")
	var magnetized_speed: float = await _test_drop_in(player, magnetic_lane.x, "magnetized")
	_check(magnetized_speed > loose_speed, "player should carry more speed down the magnetic lane (%.2f vs %.2f m/s)" % [magnetized_speed, loose_speed])

	_key_event(KEY_SPACE, true)
	await _physics_frames(3)
	_key_event(KEY_SPACE, false)
	telemetry = player.get_movement_telemetry()
	_check(not telemetry.on_floor and not telemetry.is_sliding and telemetry.vert_speed > 1.0, "jump should leave the downhill slide without sticking to the floor")

	await _test_kicker_launch(player, playground.get_node("SkyRings"))
	await _test_underfoot_eruption(player, sand)
	playground.reset_playground_terrain()
	await _test_flat_bunny_hop(player)
	await _test_magnetic_bowl(playground, player)

	var hud: MovementPlaygroundHUDScript = playground.get_node("MovementPlaygroundHUD")
	_key_event(KEY_TAB, true)
	_key_event(KEY_TAB, false)
	_check(hud.is_drawer_open(), "Tab should open the tuning drawer")
	_key_event(KEY_F2, true)
	_key_event(KEY_F2, false)
	_check(is_equal_approx(player.global_position.x, MovementPlaygroundScript.ZONE_SPAWNS[1].x), "F2 should teleport with the tuning drawer open")
	_key_event(KEY_TAB, true)
	_key_event(KEY_TAB, false)
	_check(not hud.is_drawer_open(), "Tab should close the tuning drawer")
	await _physics_frames(65)


func _test_magnetic_bowl(playground: MovementPlaygroundScript, player: Player) -> void:
	playground.teleport_to_zone(2)
	await _physics_frames(25)
	Input.action_press("move_forward")
	Input.action_press("slide_hold")
	var far_wall_frames: int = 0
	var steepest: float = 0.0
	for _frame: int in range(300):
		await get_tree().physics_frame
		var data: Dictionary = player.get_movement_telemetry()
		if player.global_position.x > 36.0 and data.on_mag_curve:
			far_wall_frames += 1
			steepest = maxf(steepest, data.slope_deg)
		else:
			far_wall_frames = 0
			steepest = 0.0
		if far_wall_frames >= 5 and steepest >= 55.0:
			break
	Input.action_release("move_forward")
	Input.action_release("slide_hold")
	print("[movement_l1_smoke] Zone 3 far wall: %d consecutive magnetic frames, peak %.1f degrees" % [far_wall_frames, steepest])
	_check(far_wall_frames >= 5 and steepest >= 55.0, "Zone 3 drop-in should ride the far magnetic wall (got %d frames, %.1f degrees)" % [far_wall_frames, steepest])
	await _physics_frames(2)
	_check(not player.get_movement_telemetry().on_mag_curve, "releasing slide should peel away from the wall")


func _test_drop_in(player: Player, x: float, surface: String) -> float:
	player.teleport_to(Vector3(x, 19.4, 56.5), 0.0)
	await _physics_frames(35)
	Input.action_press("move_forward")
	# Enter the deck lip below the launch speed so the run tests the slope itself.
	await _physics_frames(11)
	_key_event(KEY_C, true)
	var slide_frames: int = 0
	for i: int in range(94):
		await get_tree().physics_frame
		var data: Dictionary = player.get_movement_telemetry()
		if data.is_sliding and data.surface_kind == surface:
			slide_frames += 1
	_key_event(KEY_C, false)
	Input.action_release("move_forward")
	var speed: float = player.get_movement_telemetry().speed_3d
	_check(slide_frames >= 40 and speed > 10.0, "deck drop-in should sustain a %s slide (got %d frames, %.2f m/s)" % [surface, slide_frames, speed])
	return speed


func _test_kicker_launch(player: Player, sky_rings: Node3D) -> void:
	player.teleport_to(Vector3(-18.5, 19.4, 56.5), 0.0)
	await _physics_frames(35)
	Input.action_press("move_forward")
	await _physics_frames(11)
	_key_event(KEY_C, true)
	var trough_speed: float = 0.0
	var launch: Dictionary = {}
	var launch_position: Vector3
	for i: int in range(360):
		await get_tree().physics_frame
		var data: Dictionary = player.get_movement_telemetry()
		if absf(player.global_position.z - 6.0) < 2.0 and data.is_sliding:
			trough_speed = maxf(trough_speed, data.speed_3d)
		if not data.on_floor and data.air_origin_kind == "launch":
			launch_position = player.global_position
			launch = data
			break
	Input.action_release("move_forward")
	_check(trough_speed > 15.0, "magnetic lane should build speed through the trough (%.2f m/s)" % trough_speed)
	_check(not launch.is_empty() and player.global_position.z < -10.0 and launch.vert_speed > 2.0 and launch.last_launch_speed >= 18.0 and launch.last_launch_angle_deg > 10.0,
		"kicker should launch without jump input (position %s, telemetry %s)" % [player.global_position, launch])
	if not launch.is_empty():
		var rings: Array[Node] = sky_rings.get_children()
		var next_ring: int = 0
		var previous: Vector3 = launch_position
		for i: int in range(180):
			await get_tree().physics_frame
			var data: Dictionary = player.get_movement_telemetry()
			var current: Vector3 = player.global_position
			if next_ring < rings.size():
				var ring: CSGTorus3D = rings[next_ring]
				if current.z <= ring.global_position.z and previous.z > ring.global_position.z:
					var crossing: Vector3 = previous.lerp(current, inverse_lerp(previous.z, current.z, ring.global_position.z))
					_check(crossing.distance_to(ring.global_position) < ring.inner_radius and not ring.use_collision,
						"kicker flight should pass through visual sky ring %d" % (next_ring + 1))
					next_ring += 1
			previous = current
			if data.on_floor:
				break
		_check(rings.size() == 3 and next_ring == 3, "kicker flight should reach all three sky rings")
		var landing: Dictionary = player.get_movement_telemetry()
		print("[movement_l1_smoke] kicker %s -> %s, %.2f m/s at %.2f deg, %.2f s, %.2f m, landing %.1f%% (%.2f -> %.2f m/s)" % [launch_position, player.global_position, landing.last_launch_speed, landing.last_launch_angle_deg, landing.last_air_time, landing.last_air_distance, landing.last_landing_retention * 100.0, landing.last_landing_speed_in, landing.last_landing_speed_out])
		_check(landing.on_floor and landing.last_air_kind == "launch" and landing.last_air_time >= 1.0 and landing.last_air_distance >= 20.0,
			"kicker landing should report at least 1 s and 20 m of flight (telemetry %s)" % landing)


		_check(landing.surface_kind == "magnetized" and landing.slope_deg > 10.0 and landing.last_landing_retention >= 0.85
			and landing.last_landing_speed_out >= 18.0 and landing.is_sliding,
			"kicker touchdown should retain at least 85%% and 18 m/s in a magnetic downslope slide (telemetry %s)" % landing)
	_key_event(KEY_C, false)


func _test_underfoot_eruption(player: Player, sand: SandTerrain) -> void:
	player.teleport_to(Vector3(36.0, 0.55, -10.0), 0.0)
	await _physics_frames(35)
	_check(player.get_movement_telemetry().on_floor, "underfoot eruption should start with the player grounded")
	var start: Vector3 = player.global_position
	start.y = sand.get_height_at_world_pos(start)
	var preview: Dictionary = sand.preview_sculpt_wall(PackedVector3Array([start]), 3.0)
	var eruption: Dictionary = sand.commit_sculpt_preview(false)
	_check(preview.ok and eruption.ok, "underfoot wall should preview and commit as an eruption")
	for frame: int in range(15):
		await get_tree().physics_frame
		var terrain_y: float = sand.get_height_at_world_pos(player.global_position)
		_check(player.velocity.y <= 1.5 and player.global_position.y <= terrain_y + 1.0,
			"underfoot eruption frame %d should keep the player near the surface (y %.2f, terrain %.2f, vy %.2f)" %
			[frame + 1, player.global_position.y, terrain_y, player.velocity.y])
	_check(player.global_position.y > start.y + 1.0, "underfoot eruption should raise the standing player")


func _test_flat_bunny_hop(player: Player) -> void:
	player.teleport_to(Vector3(36.0, 0.55, -10.0), 0.0)
	await _physics_frames(20)
	Input.action_press("move_forward")
	await _physics_frames(24)
	var peak_horiz: float = 0.0
	for _cycle: int in range(4):
		Input.action_press("slide_hold")
		await _physics_frames(6)
		peak_horiz = maxf(peak_horiz, player.get_movement_telemetry().horiz_speed)
		_key_event(KEY_SPACE, true)
		await _physics_frames(3)
		_key_event(KEY_SPACE, false)
		Input.action_release("slide_hold")
		for _f: int in range(70):
			await get_tree().physics_frame
			var telemetry: Dictionary = player.get_movement_telemetry()
			peak_horiz = maxf(peak_horiz, telemetry.horiz_speed)
			if telemetry.on_floor and _f >= 40:
				break
	Input.action_release("move_forward")
	var cap: float = player.movement_config.run_speed + player.movement_config.slide_entry_boost + 0.5
	_check(peak_horiz <= cap, "bunny-hopping flat ground must not stack slide boost past %.2f m/s (got %.2f m/s)" % [cap, peak_horiz])


func _test_halfpipe() -> void:
	var scene: PackedScene = load("res://scenes/tutorial/07_HalfPipe.tscn")
	var room: Node3D = scene.instantiate()
	add_child(room)
	# Check the landing without letting the tutorial change the test scene.
	room.set_physics_process(false)
	var player: Player = room.get_node("Player")
	_check(player.movement_config.gravity == 30.0 and player.movement_config.jump_velocity == 8.6 and player.movement_config.air_gravity_scale == 0.8 and player.movement_config.enable_natural_launch,
		"HalfPipe should use the reduced airborne gravity and updated jump defaults")
	_check(player.legacy_controls and player.lift_enabled, "HalfPipe should preserve its tutorial controls")
	await _physics_frames(24)
	Input.action_press("move_forward")
	await _physics_frames(18)
	_key_event(KEY_C, true)
	var jumped: bool = false
	var landed: bool = false
	var closest_z: float = player.global_position.z
	var height_at_edge: float = -INF
	var deck: CSGBox3D = room.get_node("SkyGoalPlatform")
	var deck_back: float = deck.global_position.z - deck.size.z * 0.5
	var deck_top: float = deck.global_position.y + deck.size.y * 0.5
	for i: int in range(220):
		await get_tree().physics_frame
		var pos: Vector3 = player.global_position
		closest_z = minf(closest_z, pos.z)
		if not jumped and pos.z <= -7.6:
			_key_event(KEY_SPACE, true)
			jumped = true
		elif jumped:
			_key_event(KEY_SPACE, false)
		if pos.z <= -15.95:
			height_at_edge = maxf(height_at_edge, pos.y)
		if pos.z < -16.2 and pos.z > deck_back and pos.y >= deck_top and player.get_movement_telemetry().on_floor:
			landed = player.get_movement_telemetry().last_air_kind == "jump"
			break
	_key_event(KEY_C, false)
	_key_event(KEY_SPACE, false)
	Input.action_release("move_forward")
	_check(landed, "HalfPipe tutorial jump should reach the goal deck (closest z %.2f, edge height %.2f)" % [closest_z, height_at_edge])
	player.set_controls_paused(true)
	player.velocity = Vector3.ZERO
	# Let the jump, landing and slide audio finish before tearing down the scene.
	await _physics_frames(65)
	room.queue_free()
	await get_tree().process_frame


func _key_event(key: Key, pressed: bool) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _physics_frames(count: int) -> void:
	for i: int in range(count):
		await get_tree().physics_frame


func _check(condition: bool, detail: String) -> void:
	if not condition:
		_failures += 1
		printerr("[movement_l1_smoke] " + detail)
