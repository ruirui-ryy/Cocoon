extends SceneTree

const Arena = preload("res://scenes/arena/OpenArena.tscn")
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
	_check_uphill_sand_sculpt(arena.get_node("SandTerrain"))
	print("Worst synchronous reroll: %.1f ms" % worst_ms)
	_check(worst_ms < 400.0, "Reroll exceeded 400 ms")
	_check_interactions(arena)
	await process_frame
	await physics_frame
	_check(arena._proc_stage == 2 and arena._portal_state == arena.PortalState.IDLE, "Portal did not load Stage 2")
	_check(arena._proc_upgrades.size() == 2, "Stage 2 lost relic upgrades")
	_check_map(arena, arena._proc_map.seed_value)
	for key in [KEY_N, KEY_F4]:
		var previous_seed: int = arena._proc_map.seed_value
		_press_key(arena, key)
		await process_frame
		_check(arena._proc_stage == 1 and arena._proc_map.seed_value != previous_seed
			and arena._proc_upgrades.is_empty(), "Reroll shortcut did not start a fresh run")
	var keys := [KEY_F1, KEY_F2, KEY_F3]
	for preset in Presets.MapId.values():
		_press_key(arena, keys[preset])
		await process_frame
		_check(arena._proc_map == null and arena._preset.id == preset and get_nodes_in_group("arena_setpiece").is_empty(),
			"Classic preset did not clear procedural props")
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
	var setpieces := get_nodes_in_group("arena_setpiece")
	_check(setpieces.size() == 5, "Expected five setpieces in seed %d" % map_seed)
	var names := {}
	var mount_bodies := {}
	for body: StaticBody3D in setpieces:
		names[body.name] = true
		_check(body.collision_layer == (1 | 2), "Incorrect collision layer on %s" % body.name)
		var shapes := 0
		var has_underside := false
		for other: StaticBody3D in setpieces:
			if body != other:
				_check(body.position.distance_to(other.position) >= 110.0, "Setpiece separation too small")
		for child in body.get_children():
			if child is CollisionShape3D:
				shapes += 1
				_check(child.shape != null and child.transform.is_finite(), "Invalid setpiece collision")
				if child.shape is ConcavePolygonShape3D:
					for vertex: Vector3 in child.shape.get_faces():
						_check(vertex.is_finite(), "Invalid concave collision vertex")
			elif child is MeshInstance3D:
				_check(child.mesh != null and child.transform.is_finite(), "Invalid setpiece mesh")
				if child.mesh is ArrayMesh:
					for vertex: Vector3 in child.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
						_check(vertex.is_finite(), "Invalid procedural mesh vertex")
					has_underside = has_underside or _has_downward_face(child.mesh)
		_check(shapes > 0, "Missing setpiece collision on %s" % body.name)
		if body.name in [&"VIADUCT", &"DISH_BOWL", &"HULL_WRECK", &"REACTOR_RUIN"]:
			_check(has_underside, "Missing downward-facing shell on %s" % body.name)
	_check(names.size() == Mega.Kind.size(), "Setpiece types repeated")
	_check(arena._relics.size() == 4, "Expected four relics")
	_check(arena._arch_zones.size() == 1, "Expected one arch zone")
	_check_ride_surfaces(arena)
	_check_viaduct_climb_sculpt(arena.get_node("SandTerrain"), arena._props.get_node("VIADUCT"))
	var space := arena.get_world_3d().direct_space_state
	for relic: StaticBody3D in arena._relics:
		var mount := relic.global_position
		var query := PhysicsRayQueryParameters3D.create(mount + Vector3.UP * 0.3, mount - Vector3.UP * 0.3, 1 | 2)
		var hit := space.intersect_ray(query)
		var on_setpiece: bool = not hit.is_empty() and hit.collider.is_in_group("arena_setpiece")
		_check(on_setpiece, "Relic mount does not touch setpiece collision in seed %d at %s" % [map_seed, mount])
		if on_setpiece:
			mount_bodies[hit.collider.name] = true
			if hit.collider.name == &"VIADUCT":
				_check_elevated_sculpt(arena.get_node("SandTerrain"), mount, hit.collider)
	_check(mount_bodies.size() == 4, "Relics should occupy four distinct structures")
	var beacon_count := 0
	for mesh: MeshInstance3D in arena._props.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is CylinderMesh and mesh.mesh.height >= 75.0:
			beacon_count += 1
			_check(mesh.get_parent() == arena._props, "Relic has a distant beacon")
	_check(beacon_count == 1, "Expected only one portal beacon")


func _has_downward_face(mesh: ArrayMesh) -> bool:
	var faces := mesh.get_faces()
	for i in range(0, faces.size(), 3):
		var normal := (faces[i + 2] - faces[i]).cross(faces[i + 1] - faces[i]).normalized()
		if normal.y < -0.2:
			return true
	return false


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


func _check_ride_surfaces(arena: Node3D) -> void:
	var space := arena.get_world_3d().direct_space_state
	var bridge: StaticBody3D = arena._props.get_node("VIADUCT")
	for z: float in [-45.0, -31.0, -15.0, -4.0, 35.0, 48.0]:
		var hit := _floor_hit(space, bridge.to_global(Vector3(1.0, 27.0, z)), 31.0)
		_check(hit.get("collider") == bridge, "Bridge riding surface is blocked at z=%.1f" % z)
	var gap := _floor_hit(space, bridge.to_global(Vector3(1.0, 26.0, 16.0)), 9.0)
	_check(gap.is_empty(), "Bridge jump gap is obstructed")

	var dish: StaticBody3D = arena._props.get_node("DISH_BOWL")
	for i in range(8):
		var angle := (i + 0.3) * TAU / 8.0
		var bowl_point := Vector3(cos(angle) * 20.0, 8.0, sin(angle) * 20.0)
		bowl_point = bowl_point.rotated(Vector3.RIGHT, deg_to_rad(24.0))
		var hit := _floor_hit(space, dish.to_global(bowl_point + Vector3.UP * 2.0), 9.0)
		_check(hit.get("collider") == dish and hit.normal.dot(Vector3.UP) >= cos(deg_to_rad(52.0)),
			"Dish wall is blocked or too steep to ride")

	var hull: StaticBody3D = arena._props.get_node("HULL_WRECK")
	for z: float in [-23.0, -11.0, 1.0, 13.0, 25.0]:
		var t := (z + 36.0) / 72.0
		var top := _floor_hit(space, hull.to_global(Vector3(0.9, 31.0, z)), 32.0)
		var bottom := _floor_hit(space, hull.to_global(Vector3(0.9, 0.3 + 27.7 * t - 1.6, z)), 8.0)
		_check(top.get("collider") == hull and bottom.get("collider") == hull
			and top.position.y > bottom.position.y + 3.0, "Hull tunnel or sky-ramp is obstructed")


func _floor_hit(space: PhysicsDirectSpaceState3D, origin: Vector3, depth: float) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + Vector3.DOWN * depth, 1 | 2))


func _check_interactions(arena: Node3D) -> void:
	var zone: Dictionary = arena._arch_zones[0]
	var center: Vector3 = zone.center
	var direction: Vector3 = zone.forward
	arena._player.velocity = direction * 25.0
	arena._update_proc_sites(0.016, center - direction, center + direction)
	_check(is_equal_approx(arena._player.velocity.dot(direction), 35.0), "Missing arch speed burst")
	arena._update_proc_sites(0.016, center + direction, center - direction)
	_check(is_equal_approx(arena._player.velocity.dot(direction), 35.0), "Arch ignored its cooldown")
	arena._player.velocity = direction * 25.0
	arena._update_proc_sites(3.0, center - direction, center + direction)
	_check(is_equal_approx(arena._player.velocity.dot(direction), 35.0), "Arch cooldown failed to expire")

	var relic: StaticBody3D = arena._relics[0]
	var target: Vector3 = relic.crystal.global_position
	arena._player.velocity = direction * 20.0
	var props_before: int = arena._props.get_child_count()
	arena._update_proc_sites(0.016, target - direction * 3.0, target + direction * 3.0)
	_check(arena._relics.size() == 3 and relic.is_queued_for_deletion(), "Slam did not collect relic")
	_check(arena._props.get_child_count() >= props_before + 16, "Shatter did not spawn crystal fragments")
	_check(arena._player.velocity.y >= 5.0, "Relic launch impulse missing")

	relic = arena._relics[0]
	target = relic.crystal.global_position
	var cannon := ArenaPushPull.new()
	var hit := cannon._ray_terrain(arena._player, target + Vector3.UP * 2.0, Vector3.DOWN, 5.0)
	_check(hit.get("collider") == relic, "Kinetic cannon mask missed relic")
	_check(cannon._hit_cannon_target(hit, 0.5, false, arena._player), "Kinetic cannon did not hit relic")
	_check(arena._relics.size() == 2 and relic.is_queued_for_deletion(), "Shot did not collect relic")

	var portal: Vector3 = arena._portal_position + Vector3.UP
	arena._update_proc_sites(0.016, portal - Vector3.RIGHT * 8.0, portal + Vector3.RIGHT * 8.0)
	_check(arena._portal_state == arena.PortalState.BOSS_ACTIVE, "Surfing portal did not summon boss")
	arena._physics_process(0.016)
	_check(is_instance_valid(arena._boss), "Run director did not instantiate the boss")
	if is_instance_valid(arena._boss):
		arena._boss.take_cannon_hit(arena._boss.global_position + Vector3.UP * 13.0, 100000.0, 1.0, false)
	_check(arena._portal_state == arena.PortalState.WARP_READY, "Boss defeat did not charge portal")
	arena._update_proc_sites(0.016, portal + Vector3.RIGHT * 12.0, portal)

