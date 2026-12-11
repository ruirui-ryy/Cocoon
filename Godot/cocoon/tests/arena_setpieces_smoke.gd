extends SceneTree

const Arena = preload("res://scenes/arena/OpenArena.tscn")
const Boss = preload("res://scripts/arena/ArenaBoss.gd")
const Mega = preload("res://scripts/arena/ArenaMegaSetpieces.gd")
const Presets = preload("res://scripts/arena/ArenaMapPresets.gd")
const SmartSculpt = preload("res://scripts/sculpt/SmartSculptSolver.gd")

var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error(message)


func _run() -> void:
	var arena := Arena.instantiate()
	root.add_child(arena)
	var rng := RandomNumberGenerator.new()
	rng.seed = 804601
	var worst_ms := 0.0
	for i in range(8):
		var map_seed := int(rng.randi() & ~3) | (i % 4)
		var start := Time.get_ticks_usec()
		arena._load_proc_stage(map_seed, 1)
		worst_ms = maxf(worst_ms, (Time.get_ticks_usec() - start) / 1000.0)
		await physics_frame
		await process_frame
		_check_map(arena, map_seed)
		print("Validated seed %d (biome %d)" % [map_seed, i % 4])
	var terrain: SandTerrain = arena.get_node("SandTerrain")
	_check_uphill_sand_sculpt(terrain)
	await _check_elevated_sculpt_fixture(arena, terrain)
	print("Worst synchronous reroll: %.1f ms" % worst_ms)
	_check(worst_ms < 400.0, "Reroll exceeded 400 ms")
	await _check_combat(arena._player)
	var old_seed: int = arena._proc_map.seed_value
	_check_interactions(arena)
	var upgrades: Dictionary = arena._proc_upgrades.duplicate()
	var cores: Array[StringName] = arena._player.get_equipment_loadout().unlocked_cores.duplicate()
	await process_frame
	await physics_frame
	_check(arena._proc_stage == 2 and arena._portal_state == arena.PortalState.IDLE, "Portal did not load Stage 2")
	_check(arena._proc_map.seed_value != old_seed and arena._proc_upgrades == upgrades
		and arena._player.get_equipment_loadout().unlocked_cores == cores, "Stage 2 lost progression or reused the seed")
	_check_map(arena, arena._proc_map.seed_value)
	arena._boss_summon.pressed.emit()
	arena._physics_process(0.016)
	_check(is_instance_valid(arena._boss) and arena._portal_state == arena.PortalState.IDLE,
		"Manual boss summon must work without starting extraction")
	for key in [KEY_N, KEY_F4]:
		var previous_seed: int = arena._proc_map.seed_value
		_press_key(arena, key)
		await process_frame
		_check(arena._proc_stage == 1 and arena._proc_map.seed_value != previous_seed
			and arena._proc_upgrades.is_empty() and not is_instance_valid(arena._boss), "Reroll shortcut did not start a fresh run")
	var retry_seed: int = arena._proc_first_seed
	for relic: StaticBody3D in arena._relics.duplicate():
		arena._collect_relic(relic)
	arena._extraction_time_left = 0.01
	arena._process(0.02)
	_check(arena._run_overlay.visible and arena._run_title.text == "撤离超时", "Timeout did not show the failure overlay")
	_press_key(arena, KEY_R)
	_check(not paused and arena._proc_map.seed_value == retry_seed and arena._relics.size() == 3,
		"Retry did not reset extraction on the same seed")
	var keys := [KEY_F1, KEY_F2, KEY_F3]
	for preset in Presets.MapId.values():
		_press_key(arena, keys[preset])
		await process_frame
		_check(arena._proc_map == null and arena._preset.id == preset and get_nodes_in_group("arena_setpiece").is_empty(),
			"Classic preset did not clear procedural props")
		_check(is_equal_approx(terrain.cell_size * (terrain.grid_size - 1), 408.0) and terrain.minimum_height == -12.0,
			"Classic preset lost its original terrain sizing")
	arena.queue_free()
	# Let the audio server retire the one-shots from the last interaction.
	await create_timer(0.2).timeout
	quit(1 if failed else 0)


func _press_key(arena: Node3D, key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	arena._input(event)


func _check_map(arena: Node3D, map_seed: int) -> void:
	var map = arena._proc_map
	var terrain: SandTerrain = arena.get_node("SandTerrain")
	var by_kind := {}
	_check(map.core_sites.size() == 3 and arena._relics.size() == 3, "Expected three cores in seed %d" % map_seed)
	_check(map.setpiece_sites.is_empty() and get_nodes_in_group("arena_setpiece").size() == 2,
		"Expected only the two canyon recovery props")
	_check(is_equal_approx(terrain.cell_size * (terrain.grid_size - 1), 480.0), "Procedural terrain must span 480m")
	for site: Dictionary in map.core_sites:
		by_kind[site.kind] = site.pos
		var point: Vector2 = site.pos
		for other: Dictionary in map.core_sites:
			if site.kind != other.kind:
				_check(point.distance_to(other.pos) >= 140.0, "Core sites are too close")
	if not (&"mesa" in by_kind and &"canyon" in by_kind and &"sinkhole" in by_kind):
		_check(false, "Core biomes are missing")
		return
	var hub: float = map.height_at(0, 0)
	var mesa: Vector2 = by_kind[&"mesa"]
	var mesa_height: float = map.height_at(mesa.x, mesa.y)
	_check(mesa_height >= 34.0 and mesa_height - hub >= 26.0, "Mesa relief is too low")
	var canyon: Vector2 = by_kind[&"canyon"]
	var chasm_floor := INF
	for i in range(1, 20):
		var point := canyon * (i / 20.0)
		chasm_floor = minf(chasm_floor, map.height_at(point.x, point.y))
	_check(chasm_floor <= -12.0, "Missing chasm between hub and canyon core")
	var sink: Vector2 = by_kind[&"sinkhole"]
	var sink_dir := -sink.normalized()
	var floor_y: float = map.height_at(sink.x, sink.y)
	var rim_y := -INF
	for r_rim in range(58, 67):
		var p_rim := sink + sink_dir * float(r_rim)
		rim_y = maxf(rim_y, map.height_at(p_rim.x, p_rim.y))
	_check(floor_y <= -16.0 and rim_y >= 10.0 and rim_y - floor_y >= 26.0, "Insufficient sinkhole relief")
	var max_lip_slope_deg := 0.0
	for r_step in range(44, 65):
		var p0 := sink + sink_dir * float(r_step)
		var p1 := sink + sink_dir * float(r_step + 1)
		max_lip_slope_deg = maxf(max_lip_slope_deg, rad_to_deg(atan2(map.height_at(p1.x, p1.y) - map.height_at(p0.x, p0.y), 1.0)))
	_check(max_lip_slope_deg >= 56.0, "Sinkhole upper cliff lip is walkable (%.1f deg)" % max_lip_slope_deg)
	var spawn: Vector2 = map.spawn
	_check(spawn.is_finite() and is_finite(map.spawn_yaw) and map.height_at(spawn.x, spawn.y) >= 12.0
		and arena._player.global_position.is_finite(), "Spawn overlook is unsafe")
	_check(arena._living_bug_count() == 6 and arena._local_bugs.size() == 6
		and arena._portal_state == arena.PortalState.IDLE and not arena._props.has_node("ExtractionBeacon"),
		"Exploration must start with only sentinels and no extraction beacon")
	var space := arena.get_world_3d().direct_space_state
	for body: StaticBody3D in get_nodes_in_group("arena_setpiece"):
		_check(body.collision_layer == (1 | 2), "Recovery pillar must support sculpting")
		var hit := _floor_hit(space, body.global_position + Vector3.UP * 40.0, 40.0)
		_check(hit.get("collider") == body, "Recovery pillar has no exposed top")
	for relic: StaticBody3D in arena._relics:
		var hit := _floor_hit(space, relic.global_position + Vector3.UP * 0.5, 1.0)
		_check(hit.get("collider") == terrain, "Core mount is not flush with terrain")
		_check(_beacon_count(relic, 120.0) == 1, "Core requires one tall, fog-independent beacon")


func _beacon_count(parent: Node3D, height: float) -> int:
	var count := 0
	for node: MeshInstance3D in parent.find_children("*", "MeshInstance3D", true, false):
		if node.mesh is CylinderMesh and is_equal_approx(node.mesh.height, height):
			_check(node.material_override.disable_fog, "Beacon should pierce the fog")
			count += 1
	return count


func _check_elevated_sculpt_fixture(arena: Node3D, terrain: SandTerrain) -> void:
	var fixture := Node3D.new()
	arena.add_child(fixture)
	var spec := {"kind": Mega.Kind.VIADUCT, "point": Vector2.ZERO, "height": 8.0, "yaw": 0.0}
	var result := Mega.new().build(fixture, spec, arena._proc_map.height_at)
	await physics_frame
	var bridge: StaticBody3D = fixture.get_node("VIADUCT")
	_check_elevated_sculpt(terrain, result.mount, bridge)
	_check_viaduct_climb_sculpt(terrain, bridge)
	fixture.queue_free()
	await process_frame

func _check_elevated_sculpt(terrain: SandTerrain, mount: Vector3, bridge: StaticBody3D) -> void:
	var sand_y := terrain.get_height_at_world_pos(mount)
	var surface_y := terrain.get_sculpt_surface_height_at_world_pos(mount, mount.y)
	_check(surface_y > sand_y + 5.0 and absf(surface_y - mount.y) < 0.3, "Sculpt query missed the viaduct mount")
	_check(is_equal_approx(terrain.get_sculpt_surface_height_at_world_pos(mount, mount.y - 5.0), sand_y),
		"Sculpt query snapped to the viaduct from below")
	var forward := bridge.global_basis.z
	var ramp := SmartSculpt.compute_launch_ramp(mount - forward * 3.0, 8.0, forward,
		0.0, 0.0, terrain, 1.5, 5.0, 1.0, 6.0, mount)
	var start: Vector3 = ramp.start
	_check(ramp.valid and absf(start.y - mount.y) < 0.3, "Launch ramp did not start on the viaduct")
	var preview := terrain.preview_sculpt_ramp(start, ramp.tip, ramp.target_top_y, ramp.half_width)
	_check(preview.cell_count > 0, "Could not preview a ramp on the viaduct")
	if preview.cell_count > 0:
		var ramp_bounds := terrain._parametric_preview_inst.mesh.get_aabb()
		_check(ramp_bounds.position.y + terrain.global_position.y > surface_y - 1.0,
			"Viaduct ramp preview extends below the deck")
	var wall_points := SmartSculpt.build_heading_wall_arc(mount - forward * 3.0, forward,
		0.1, 5.0, 2.0, terrain, 1.05, mount.y)
	_check(absf(wall_points[0].y - mount.y) < 0.3, "Arc wall did not start on the viaduct")
	var wall_preview := terrain.preview_sculpt_wall(wall_points, 2.0, 1.05, 1.45, 1.0)
	_check(wall_preview.cell_count > 0, "Could not preview an arc wall on the viaduct")
	if wall_preview.cell_count > 0:
		var wall_bounds := terrain._parametric_preview_inst.mesh.get_aabb()
		_check(wall_bounds.position.y + terrain.global_position.y > surface_y - 1.0,
			"Viaduct arc wall preview extends below the deck")
	terrain.clear_sculpt_preview()


func _check_viaduct_climb_sculpt(terrain: SandTerrain, bridge: StaticBody3D) -> void:
	var space := bridge.get_world_3d().direct_space_state
	var start_hit := _floor_hit(space, bridge.to_global(Vector3(0.0, 27.0, -30.0)), 31.0)
	var tip_hit := _floor_hit(space, bridge.to_global(Vector3(0.0, 27.0, -15.0)), 31.0)
	var on_climb: bool = start_hit.get("collider") == bridge and tip_hit.get("collider") == bridge
	_check(on_climb, "Could not locate the viaduct climb for the sculpt test")
	if not on_climb:
		return
	var start: Vector3 = start_hit.position
	var forward := bridge.global_basis.z
	var ramp := SmartSculpt.compute_launch_ramp(start - forward * 3.0, 8.0, forward,
		0.0, 0.0, terrain, 1.5, 15.0, 1.0, 6.0, start)
	var tip: Vector3 = ramp.tip
	var tip_surface_y: float = tip_hit.position.y
	_check(tip_surface_y > start.y + 4.0, "Viaduct test needs a climb beyond the initial ray height")
	_check(ramp.valid and absf(tip.y - tip_surface_y) < 0.1 and ramp.target_top_y > tip_surface_y + 0.5,
		"Launch ramp did not clear the viaduct climb")
	var preview := terrain.preview_sculpt_ramp(ramp.start, tip, ramp.target_top_y, ramp.half_width)
	_check(preview.cell_count > 0, "Could not preview a ramp on the viaduct climb")
	if preview.cell_count > 0:
		var arrays: Array = terrain._parametric_preview_inst.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var weights: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var edges_follow_deck := true
		for i in vertices.size():
			if weights[i].x > 0.001:
				continue
			var vertex := terrain.to_global(vertices[i])
			if (vertex - tip).dot(forward) > 0.001:
				continue
			var deck := _floor_hit(space, Vector3(vertex.x, bridge.global_position.y + 27.0, vertex.z), 31.0)
			edges_follow_deck = (edges_follow_deck and deck.get("collider") == bridge
				and absf(vertex.y - deck.position.y) < 0.35)
		_check(edges_follow_deck, "Launch ramp edges do not follow the viaduct climb")
	terrain.clear_sculpt_preview()


func _check_uphill_sand_sculpt(terrain: SandTerrain) -> void:
	var saved_heights := terrain.heights.duplicate()
	var start := terrain.global_position
	var span := 12.0
	var first_x := floori(terrain._half_span / terrain.cell_size)
	var last_x := first_x + ceili(span / terrain.cell_size) + 1
	var center_z := roundi(terrain._half_span / terrain.cell_size)
	for z in range(center_z - 1, center_z + 2):
		for x in range(first_x, last_x + 1):
			var local_x := x * terrain.cell_size - terrain._half_span
			terrain.heights[z * terrain.grid_size + x] = local_x * 0.75
	start.y = terrain.get_height_at_world_pos(start)
	var ramp := SmartSculpt.compute_launch_ramp(start - Vector3.RIGHT * 3.0, 8.0, Vector3.RIGHT,
		0.0, 0.0, terrain, 1.5, span, 1.0, 6.0, start)
	terrain.heights = saved_heights
	var tip: Vector3 = ramp.tip
	_check(absf(tip.y - start.y - span * 0.75) < 0.1, "Uphill sculpt test did not sample the steep sand slope")
	_check(ramp.valid and ramp.target_top_y > tip.y + 0.5, "Launch ramp did not clear the uphill sand slope")



func _floor_hit(space: PhysicsDirectSpaceState3D, origin: Vector3, depth: float) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + Vector3.DOWN * depth, 1 | 2))


func _check_combat(player: Player) -> void:
	var fixture := Node3D.new()
	fixture.position = Vector3.UP * 500.0
	root.add_child(fixture)
	var boss := Boss.new()
	boss.player = player
	fixture.add_child(boss)
	boss.set_physics_process(false)
	var bug := ArenaFodder.new()
	bug.position = Vector3(24.0, 0.0, 0.0)
	fixture.add_child(bug)
	bug.set_physics_process(false)
	var other := ArenaFodder.new()
	other.position = Vector3(32.0, 0.0, 0.0)
	fixture.add_child(other)
	other.set_physics_process(false)
	var wall := StaticBody3D.new()
	var wall_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.0, 4.0, 0.2)
	wall_shape.shape = box
	wall.add_child(wall_shape)
	wall.position = bug.position + Vector3.FORWARD * 0.7
	fixture.add_child(wall)
	await physics_frame

	var ground_origin := boss.to_global(Vector3(0.0, 2.0, 20.0))
	var hit := ArenaPushPull._ray_terrain(player, ground_origin, Vector3.FORWARD, 48.0)
	_check(hit.get("collider") == boss and boss.shape_owner_get_owner(boss.shape_find_owner(hit.shape)) == boss._shield_collider,
		"Boss shield did not intercept a horizontal ground-level shot")
	var core_dir := ground_origin.direction_to(boss.to_global(Vector3(0.0, 16.8, -1.75)))
	hit = ArenaPushPull._ray_terrain(player, ground_origin, core_dir, 48.0)
	_check(hit.get("collider") == boss and boss.to_local(hit.position).z > 2.2,
		"Boss shield did not intercept a ground shot aimed at the head")
	_check(ArenaPushPull.has_wave_target(player, ground_origin, core_dir), "Cannon readiness missed the boss")
	if hit.get("collider") == boss:
		var boss_hp := boss.hp
		boss.take_cannon_hit(hit.position, 100.0, 0.0, false)
		_check(is_equal_approx(boss_hp - boss.hp, 30.0), "Shield hit did not use the 0.30x damage multiplier")

	var origin := bug.global_position + Vector3(0.0, 0.45, 5.0)
	_check(ArenaPushPull.has_wave_target(player, origin, Vector3.FORWARD), "Cannon readiness missed fodder in the cone")
	var camera_transform := player.camera.global_transform
	player.camera.global_transform = Transform3D(Basis.IDENTITY, origin)
	player._update_weapon_aim(Vector3.INF, false)
	var aim := player.get_weapon_aim_hint()
	_check(aim.get("target_in_range", false) and aim.crosshair == "◈" and aim.text == "",
		"Cannon crosshair did not signal readiness while aiming into the air")
	player.camera.global_transform = camera_transform
	var bug_hp := bug.hp
	var cannon := ArenaPushPull.new()
	_check(cannon._push_enemies(player, origin, Vector3.FORWARD, 0.0) == 1 and bug.hp < bug_hp and bug.hp > 0.0,
		"Kinetic wave did not deal light direct damage to one fodder enemy")
	bug_hp = bug.hp
	var other_hp := other.hp
	bug._transfer_impact(other, Vector3.RIGHT * 24.0, Vector3.LEFT, 24.0)
	_check(bug.hp == bug_hp and other.hp == other_hp, "Enemy-to-enemy collision dealt damage")
	bug.velocity = Vector3.FORWARD * 36.0
	bug._pre_step_velocity = bug.velocity
	bug.move_and_slide()
	_check(bug.get_slide_collision_count() > 0 and bug.get_slide_collision(0).get_collider() == wall,
		"Fodder collision fixture did not hit the wall")
	bug._resolve_slide_collisions()
	_check(bug.hp == bug_hp, "Wall collision dealt damage")
	bug._resolve_surface_impact(wall, bug.global_position, Vector3.UP, Vector3.DOWN * 24.0, true)
	_check(bug.hp == bug_hp, "Hard landing dealt damage")
	boss._enter_stagger()
	await process_frame
	_check(boss._shield_collider.disabled, "Boss shield collider stayed active during stagger")
	boss._physics_process(boss.stagger_duration)
	await process_frame
	_check(not boss._shield_collider.disabled, "Boss shield collider did not return after stagger")
	fixture.queue_free()


func _check_interactions(arena: Node3D) -> void:
	var loadout = arena._player.get_equipment_loadout()
	arena._run.elapsed = 44.9
	arena._physics_process(1.0)
	_check(arena._living_bug_count() == 6, "A classic phase change spawned waves in exploration")
	var relic: StaticBody3D = arena._relics[0]
	var target: Vector3 = relic.crystal.global_position
	var direction := Vector3.RIGHT
	arena._player.velocity = direction * 20.0
	var props_before: int = arena._props.get_child_count()
	arena._update_proc_sites(0.016, target - direction * 3.0, target + direction * 3.0)
	_check(arena._relics.size() == 2 and relic.is_queued_for_deletion() and not relic.visible, "Slam did not remove the core and its beacon")
	_check(arena._props.get_child_count() >= props_before + 16, "Shatter did not spawn crystal fragments")
	_check(arena._player.velocity.y >= 5.0, "Relic launch impulse missing")
	_check(loadout.unlocked_cores.size() == 1 and arena._living_bug_count() == 12
		and arena._portal_state == arena.PortalState.IDLE, "First core failed to unlock or started extraction early")

	relic = arena._relics[0]
	target = relic.crystal.global_position
	var cannon := ArenaPushPull.new()
	var hit := ArenaPushPull._ray_terrain(arena._player, target + Vector3.UP * 2.0, Vector3.DOWN, 5.0)
	_check(hit.get("collider") == relic, "Kinetic cannon mask missed relic")
	_check(ArenaPushPull.has_wave_target(arena._player, target + Vector3.UP * 2.0, Vector3.DOWN), "Cannon readiness missed the relic")
	_check(cannon._hit_cannon_target(hit, 0.5, false, arena._player), "Kinetic cannon did not hit relic")
	_check(arena._relics.size() == 1 and relic.is_queued_for_deletion(), "Shot did not collect relic")
	_check(loadout.unlocked_cores.size() == 2 and arena._portal_state == arena.PortalState.IDLE
		and arena._extraction_time_left == 0.0, "Second core failed to unlock or started extraction early")
	arena._physics_process(1.0)
	_check(arena._living_bug_count() == 18, "Bugs respawned between core ambushes")

	relic = arena._relics[0]
	target = relic.crystal.global_position
	arena._player.global_position = target
	arena._collect_relic(relic)
	_check(arena._relics.is_empty() and loadout.unlocked_cores.size() == 3
		and arena._portal_state == arena.PortalState.WARP_READY
		and is_equal_approx(arena._extraction_time_left, 60.0), "Third core did not start the 60-second extraction")
	_check(arena._proc_upgrades.values().reduce(func(total, stacks): return total + stacks, 0) == 3,
		"Each core must apply an upgrade")
	var portal: Vector3 = arena._portal_position
	var portal_xz := Vector2(portal.x, portal.z)
	var player_xz := Vector2(target.x, target.z)
	var distance := portal_xz.distance_to(player_xz)
	_check(distance >= 260.0 and _beacon_count(arena._props, 140.0) == 1, "Extraction beacon is missing or too close")
	for candidate: Vector2 in arena._proc_map.extraction_candidates:
		_check(distance >= candidate.distance_to(player_xz) - 0.01, "Extraction did not select the farthest beacon")

	arena._previous_position = target
	arena._physics_process(6.0 / arena._bug_rate_scale)
	_check(arena._living_bug_count() == 25, "Extraction did not spawn pursuit")
	arena._update_proc_sites(0.016, portal + Vector3.RIGHT * 12.0, portal + Vector3.UP)

