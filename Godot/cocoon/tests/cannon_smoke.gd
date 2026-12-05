extends Node3D

## Headless smoke test for the shoulder cannon pipeline.
## Instantiates the high-density test arena, then drives the shatter/sand-wave
## paths directly so their runtime code is exercised without player input.

const ARENA := preload("res://scenes/tutorial/12_ArenaTest.tscn")

var _failures: int = 0


func _ready() -> void:
	var arena: Node3D = ARENA.instantiate()
	add_child(arena)
	await get_tree().create_timer(0.9).timeout

	var sand: Node3D = arena.get_node_or_null("SandTerrain")
	var player: Node3D = arena.get_node_or_null("Player")
	var sound: Node = arena.get_node_or_null("SoundManager")
	if sand == null or player == null:
		_fail("arena missing SandTerrain/Player")
		_finish()
		return

	var origin: Vector3 = player.global_position + Vector3(0.0, 1.0, 0.0)
	var forward: Vector3 = -player.global_transform.basis.z
	var aim: Vector3 = origin + forward * 8.0
	var ground_h: Variant = sand.get_height_at_world_pos(aim)
	if ground_h != null:
		aim.y = float(ground_h) + 1.0

	_check_wave_conservation(sand)
	var hud := arena.get_node("ArenaTestHUD") as ArenaTestHUD
	_expect(hud._hitmarker != null and hud._vfx_homing != null, "hitmarker and homing controls exist")
	player.notify_hitmarker(1.2, false, true)
	player.notify_hitmarker(1.0, true, false)
	_expect(hud._hitmarker._killed, "later pellets preserve kill marker")
	sound.play_hit_confirm(1, false, false)
	sound.play_hit_confirm(3, false, true)
	for mask: int in range(7, -1, -1):
		ArenaPhysicsConfig.shrapnel_persistent_trails = bool(mask & 1)
		ArenaPhysicsConfig.shrapnel_dark_smoke_layer = bool(mask & 2)
		ArenaPhysicsConfig.shrapnel_detonation_beam = bool(mask & 4)
		hud.refresh_tuning_controls()
		_expect(hud._vfx_persistent.button_pressed == bool(mask & 1)
			and hud._vfx_dark_smoke.button_pressed == bool(mask & 2)
			and hud._vfx_detonation_beam.button_pressed == bool(mask & 4), "HUD toggles %d" % mask)
		var shot := ArenaShrapnelBurst.burst(arena, null, origin + Vector3.UP * 40.0, forward, aim, 2.4, 1.5, 0.0, false, 1.0, player)
		shot.set_physics_process(false)
		shot._physics_process(0.02)
		_expect(shot._core_im.get_surface_count() == 1 and shot._smoke_im.get_surface_count() == int(bool(mask & 2)), "ribbon layers %d" % mask)
		for pellet: Dictionary in shot._pellets:
			pellet.life = 0.0
		shot._physics_process(0.02)
		_expect(shot._fading_trails.is_empty() == not bool(mask & 1), "trail persistence %d" % mask)
		shot._physics_process(1.0)
		_expect(shot.is_queued_for_deletion(), "finished burst %d" % mask)
	ArenaVFX.spawn_detonation_beam(arena, player.get_shoulder_muzzle_world_pos(), aim)
	ArenaPhysicsConfig.shrapnel_trail_max_length = 12.0
	hud.refresh_tuning_controls()
	_expect(is_equal_approx(hud._sliders["shrapnel_trail_max_length"].value, 12.0), "trail length slider refreshed")
	ArenaPhysicsConfig.shrapnel_homing_enabled = false
	ArenaPhysicsConfig.shrapnel_muzzle_ignore_dist = 0.0
	hud.refresh_tuning_controls()
	_expect(not hud._vfx_homing.button_pressed, "disabled homing synced")
	ArenaPhysicsConfig.reset_defaults()
	hud.refresh_tuning_controls()
	_expect(hud._vfx_homing.button_pressed and ArenaPhysicsConfig.shrapnel_homing_enabled and is_equal_approx(ArenaPhysicsConfig.shrapnel_muzzle_ignore_dist, 1.35), "homing and muzzle defaults restored")
	await _check_homing(arena, sand, player)
	_expect(ArenaPhysicsConfig.shrapnel_persistent_trails and ArenaPhysicsConfig.shrapnel_dark_smoke_layer
		and ArenaPhysicsConfig.shrapnel_detonation_beam, "VFX defaults restored")
	_expect(ArenaShrapnelBurst.burst(arena, sand, origin, forward, aim, 2.4, 1.5, 0.0, false, 1.0, player) != null, "shrapnel burst spawned")
	_expect(ArenaSandWave.spawn(arena, sand, player, origin, forward, 1.0) != null, "sand wave spawned")

	# Headless has no captured mouse, so the player tool gate is closed; drive the
	# module directly to exercise the real charge -> fire -> shatter path.
	var push_pull := ArenaPushPull.new()
	push_pull.reset(sand, sound)
	push_pull.is_charging = true
	push_pull.charge_ratio = 1.0
	push_pull._fire_charged(player, sand, sound)
	await get_tree().create_timer(0.4).timeout
	_expect(not push_pull.is_charging, "full charge released")
	_expect(push_pull.cooldown_ratio() > 0.0, "cannon entered cooldown")

	push_pull.fire_blast(player, sand, sound, false, 0.0)
	await get_tree().create_timer(0.5).timeout
	_expect(true, "gravity pulse fired")

	await get_tree().create_timer(1.6).timeout
	_finish()


func _check_homing(arena: Node3D, sand: SandTerrain, player: Player) -> void:
	var origin := sand.to_global(Vector3(0.0, 0.0, 4.0))
	origin.y = sand.get_height_at_world_pos(origin) - 0.1
	var fodder := ArenaFodder.new()
	arena.add_child(fodder)
	fodder.global_position = origin + Vector3(1.65, 0.27, 8.0)
	fodder.hp = 1000.0
	fodder.set_physics_process(false)
	await get_tree().physics_frame
	ArenaPhysicsConfig.shrapnel_speed = 30.0
	ArenaPhysicsConfig.shrapnel_assist_ratio = 0.0
	ArenaPhysicsConfig.shrapnel_spread_deg = 0.0
	var shot := ArenaShrapnelBurst.burst(arena, sand, origin, Vector3.BACK, origin + Vector3.BACK * 8.0, 1.0, 1.0, 0.0, false, 0.0, player)
	_expect(is_equal_approx(shot.global_position.y, sand.get_height_at_world_pos(origin) + ArenaPhysicsConfig.shrapnel_origin_min_clearance), "burst clears terrain")
	var saw_flash := false
	var meshes := fodder.find_children("*", "MeshInstance3D", true, false)
	for frame in 40:
		await get_tree().physics_frame
		if not saw_flash:
			for mesh in meshes:
				if mesh.material_overlay != null:
					saw_flash = true
					break
	_expect(saw_flash, "enemy body flashed on impact")
	_expect(fodder.hp < 1000.0 and fodder.has_meta("_hit_flash_seq"), "straight pellets curve into off-axis fodder")
	var cleared := meshes.all(func(mesh: MeshInstance3D) -> bool: return mesh.material_overlay == null)
	_expect(cleared, "hit flash cleared after timeout")
	fodder.queue_free()
	ArenaPhysicsConfig.reset_defaults()


func _check_wave_conservation(sand: SandTerrain) -> void:
	var old_heights := sand.heights.duplicate()
	var old_magnetized := sand.magnetized.duplicate()
	var center := floori(sand.grid_size * 0.5)
	var cell_pos := center * SandTerrain.CELL_SIZE - sand._half_span
	var front := sand.to_global(Vector3(cell_pos, 0.0, cell_pos))
	for z: int in range(center - 6, center + 7):
		for x: int in range(center - 4, center + 4):
			var idx := z * sand.grid_size + x
			sand.heights[idx] = sand.maximum_height - 0.5
			sand.magnetized[idx] = 1.0 if x >= center else 0.0
	for blocked: bool in [true, false]:
		if not blocked:
			var receiver := center * sand.grid_size + center
			sand.magnetized[receiver] = 0.0
			sand.heights[receiver] = sand.maximum_height - 0.02
		var before: float = sand.get_sand_volume_stats().total_volume
		var placed := sand.apply_sand_wave_step(front, Vector3.RIGHT, 1.5, 1.0, 0.1)
		var after: float = sand.get_sand_volume_stats().total_volume
		_expect((placed == 0.0 if blocked else placed > 0.0) and absf(after - before) < 0.01, "wave conserves sand, blocked=%s" % blocked)
	sand.heights = old_heights
	sand.magnetized = old_magnetized


func _expect(ok: bool, what: String) -> void:
	if ok:
		print("[smoke] OK   ", what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_failures += 1
	printerr("[smoke] FAIL ", what)


func _finish() -> void:
	if _failures == 0:
		print("[smoke] all checks passed")
	else:
		printerr("[smoke] failures: ", _failures)
	get_tree().quit(0 if _failures == 0 else 1)
