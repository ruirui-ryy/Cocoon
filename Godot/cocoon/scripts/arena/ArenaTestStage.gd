class_name ArenaTestStage
extends Node3D

const ARENA_HALF_SIZE: float = 18.0
const FODDER_COUNT: int = 12
const JACKAL_COUNT: int = 3
const ROLLER_COUNT: int = 2
const DRONE_COUNT: int = 2
var _roster_targets := {ArenaFodder: FODDER_COUNT, ArenaJackal: JACKAL_COUNT, ArenaRoller: ROLLER_COUNT, ArenaDrone: DRONE_COUNT}

@onready var sand: SandTerrain = $SandTerrain
@onready var player: Player = $Player
@onready var hud: ArenaTestHUD = $ArenaTestHUD
@onready var sound: SoundManager = $SoundManager
@onready var arch_root: Node3D = $ArenaArchitecture
@onready var enemies_root: Node3D = $Enemies

var god_mode_enabled := false
var auto_respawn_enabled := false
var total_kills := 0
var max_hp := 100.0
var hp := 100.0
var _elapsed_sec := 0.0
var _invuln_timer := 0.0
var _telemetry_timer := 0.0
var _respawn_timer := 0.0
var _initial_sand_volume := 0.0
var _speed := 0.0
var _sliding := false


func _enter_tree() -> void:
	# Terrain allocates its grid in the child's _ready().
	$SandTerrain.grid_size = 80


func _ready() -> void:
	sand.minimum_height = -2.4
	sand.power_network_enabled = true
	sand.use_primary_power_source = false
	sand.leveling_bounds_half_extent = ARENA_HALF_SIZE
	# This is the only place the new magnet-hazard rules are switched on. The formal
	# arena and the tutorials keep the legacy behaviour.
	sand.magnet_hazard_mode = true
	_apply_tuning_to_scene()
	sand.set_height_profile(_initial_sand_profile)
	_initial_sand_volume = float(sand.get_sand_volume_stats(ARENA_HALF_SIZE)["total_volume"])
	ArenaModels.build_compact_arena_architecture(arch_root, ARENA_HALF_SIZE)
	player.set_sand_terrain(sand)
	player.set_sound_manager(sound)
	player.brush_enabled = true
	player.lift_enabled = true
	player.push_pull_enabled = true
	player.reset_requested.connect(full_reset)
	player.target_prompt_changed.connect(hud.set_target_prompt)
	player.hitmarker_triggered.connect(hud.trigger_hitmarker)
	player.speed_changed.connect(_on_speed_changed)
	player.kinetic_state_changed.connect(hud.set_kinetic_state)
	player.brush_radius_changed.connect(_refresh_readout)
	GameState.sculpt_shape_changed.connect(_refresh_readout)
	GameState.sculpt_mode_changed.connect(_refresh_readout)
	hud.full_reset_requested.connect(full_reset)
	hud.respawn_enemies_requested.connect(respawn_enemies_only)
	hud.reset_terrain_requested.connect(reset_terrain_only)
	hud.preset_ramps_requested.connect(spawn_preset_ramps)
	hud.tuning_changed.connect(_apply_tuning_to_scene)
	hud.magnet_hazard_toggled.connect(func(enabled: bool): sand.magnet_hazard_mode = enabled)
	hud.god_mode_toggled.connect(_set_god_mode)
	hud.auto_respawn_toggled.connect(func(enabled: bool): auto_respawn_enabled = enabled)
	hud.panel_visibility_changed.connect(_set_tuning_open)
	hud.return_title_requested.connect(_leave.bind("res://scenes/Title.tscn"))
	hud.open_formal_arena_requested.connect(_leave.bind("res://scenes/tutorial/11_Arena.tscn"))
	respawn_enemies_only()
	_set_god_mode(false)
	_refresh_readout(0)
	_update_telemetry()


func _initial_sand_profile(x: float, z: float) -> float:
	return 0.65 * (1.0 - smoothstep(0.0, 2.8, Vector2(absf(x) - 11.5, absf(z) - 11.5).length()))


func _spawn(kind: Script, x: float, z: float) -> void:
	var enemy: Node3D = kind.new()
	enemy.call("setup", sand, player, sound)
	var pos := Vector3(x, 0, z)
	pos.y = sand.get_height_at_world_pos(pos) + (1.4 if enemy is ArenaRoller else 0.35)
	if enemy is ArenaDrone:
		enemy.arena_half_extent = ARENA_HALF_SIZE - 1.4
		pos.y = 4.5
	elif enemy is ArenaRoller:
		enemy.arena_half_extent = ARENA_HALF_SIZE - 1.3
	elif enemy is ArenaJackal:
		enemy.arena_half_extent = ARENA_HALF_SIZE - 1.0
	enemy.position = pos
	enemies_root.add_child(enemy)
	enemy.connect("died", _on_enemy_died)
	enemy.connect("player_hit", _on_enemy_hit)


func spawn_initial_roster() -> void:
	for child in enemies_root.get_children():
		enemies_root.remove_child(child)
		child.queue_free()
	for i in FODDER_COUNT:
		var angle := TAU * i / (FODDER_COUNT * 0.5)
		var center := -5.5 if i < FODDER_COUNT / 2 else 5.5
		_spawn(ArenaFodder, center + 3.4 * cos(angle), -2.0 + 3.4 * sin(angle))
	for x in [-10.0, 0.0, 10.0]:
		_spawn(ArenaJackal, x, -13.0 if x == 0.0 else -11.5)
	for side in [-1, 1]:
		_spawn(ArenaRoller, side * 12.5, 1.0)
		_spawn(ArenaDrone, side * 8.0, -7.5)


func respawn_enemies_only() -> void:
	ArenaCollisionPhysics.clear_cooldowns()
	spawn_initial_roster()
	_respawn_timer = 0.0


func reset_terrain_only() -> void:
	sand.reset_terrain()


func full_reset() -> void:
	total_kills = 0
	_elapsed_sec = 0.0
	_invuln_timer = 0.0
	hp = max_hp
	reset_terrain_only()
	sand.set_height_profile(_initial_sand_profile)
	player.respawn()
	respawn_enemies_only()
	hud.set_hp(hp, max_hp, god_mode_enabled)
	_update_telemetry()


func _counts() -> Dictionary:
	var counts := {ArenaFodder: 0, ArenaJackal: 0, ArenaRoller: 0, ArenaDrone: 0}
	for enemy in enemies_root.get_children():
		if enemy.is_in_group("arena_enemies") and not enemy.is_queued_for_deletion() and not enemy.get("_dead"):
			var sc: Script = enemy.get_script()
			if counts.has(sc):
				counts[sc] += 1
	return counts


func _top_up() -> void:
	var counts := _counts()
	var origin := Vector2(player.position.x, player.position.z)
	for kind: Script in _roster_targets:
		for i in range(counts[kind], _roster_targets[kind]):
			var pos := Vector2(randf_range(-15.5, 15.5), randf_range(-15.5, 15.5))
			if pos.distance_to(origin) < 10.0:
				pos.x = randf_range(10.0, 15.5) * (-1.0 if origin.x >= 0.0 else 1.0)
			_spawn(kind, pos.x, pos.y)


func _physics_process(delta: float) -> void:
	sound.set_avalanche_loop(sand.active_collapse_intensity)
	_elapsed_sec += delta
	_invuln_timer = maxf(0.0, _invuln_timer - delta)
	if auto_respawn_enabled:
		_respawn_timer += delta
		if _respawn_timer >= 2.5:
			_respawn_timer = 0.0
			_top_up()
	_telemetry_timer += delta
	if _telemetry_timer >= 0.15:
		_telemetry_timer = 0.0
		_update_telemetry()


func _update_telemetry() -> void:
	hud.update_telemetry(_elapsed_sec, total_kills, _counts(), ArenaCollisionPhysics.last_collision_report,
			sand.get_sand_volume_stats(ARENA_HALF_SIZE), _initial_sand_volume)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_TAB, KEY_F1: _set_tuning_open(not hud.is_tuning_visible())
			KEY_F2: respawn_enemies_only()
			KEY_F3: reset_terrain_only()
			_: return
		get_viewport().set_input_as_handled()


func _set_tuning_open(open: bool) -> void:
	hud.set_tuning_visible(open)
	get_tree().paused = open
	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_VISIBLE if open else DisplayServer.MOUSE_MODE_CAPTURED)
	GameState.active_modal_close_callback = _close_tuning if open else Callable()
	if not open:
		player.set_primary_lockout(0.18)


func _close_tuning() -> void:
	_set_tuning_open(false)


func _exit_tree() -> void:
	var gs := get_node_or_null("/root/GameState")
	if gs != null and gs.active_modal_close_callback == _close_tuning:
		gs.active_modal_close_callback = Callable()
		get_tree().paused = false


func _leave(path: String) -> void:
	_close_tuning()
	GameState.transition_to_scene(path)


func spawn_preset_ramps() -> void:
	for x in [-8.5, 8.5]:
		sand.rasterize_vector_ramp(Vector3(x, 0, 5.5), Vector3(x, 0, -1.5), 2.4, 1.75)


func _apply_tuning_to_scene() -> void:
	sand.gravity_leveling_enabled = ArenaPhysicsConfig.leveling_enabled
	sand.leveling_flow_speed = ArenaPhysicsConfig.leveling_flow_speed
	sand.leveling_slope_threshold_deg = ArenaPhysicsConfig.leveling_slope_threshold_deg
	sand.leveling_tick_interval = ArenaPhysicsConfig.leveling_tick_interval
	sand.leveling_collision_threshold = ArenaPhysicsConfig.leveling_collision_threshold
	for enemy in enemies_root.get_children():
		if enemy is ArenaRoller:
			enemy.sync_physics_config()


func _on_enemy_died(_enemy: Node3D, world_pos: Vector3, _tag: String, _value: int, sand_vol: float) -> void:
	total_kills += 1
	if maxf(absf(world_pos.x), absf(world_pos.z)) <= ARENA_HALF_SIZE - 1.6:
		sand.drop_loose_sand(world_pos, 1.6, sand_vol * 0.5)


func _on_enemy_hit(actor: Player, damage: float, knockback: Vector3) -> void:
	if actor == player:
		_on_player_damaged(damage, knockback)


func _on_player_damaged(dmg: float, knockback: Vector3) -> void:
	if god_mode_enabled:
		player.apply_external_knockback(knockback * 0.5)
		return
	if _invuln_timer > 0.0:
		return
	_invuln_timer = 0.85
	hp = maxf(0.0, hp - dmg)
	player.apply_external_knockback(knockback)
	GameState.flash_hit()
	sound.play_hit()
	if hp <= 0.0:
		hp = max_hp
		player.respawn()
		hud.show_banner("护盾重置", Color.WHITE, 2.0)
	hud.set_hp(hp, max_hp, god_mode_enabled)


func _set_god_mode(enabled: bool) -> void:
	god_mode_enabled = enabled
	if enabled:
		hp = max_hp
	hud.set_hp(hp, max_hp, enabled)


func _on_speed_changed(speed: float, sliding: bool) -> void:
	_speed = speed
	_sliding = sliding
	_refresh_readout(0)


func _refresh_readout(_value: float) -> void:
	hud.set_readout(_speed, _sliding, player.brush_radius)
