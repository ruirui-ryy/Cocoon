extends Node3D

const EndlessTerrainGeneratorScript = preload("res://scripts/endless/EndlessTerrainGenerator.gd")
const EndlessCollectibleScript = preload("res://scripts/endless/EndlessCollectible.gd")
const DesertMonolithScript = preload("res://scripts/endless/DesertMonolith.gd")
const EndlessHUDScript = preload("res://scripts/endless/EndlessHUD.gd")
const ScenePauseMenuScript = preload("res://scripts/ui/ScenePauseMenu.gd")

const SHIFT_THRESHOLD_CELLS: int = 18
const LEAD_OFFSET_METERS: float = 22.0
const INITIAL_WORLD_OFFSET_Y: float = -4.0
const STORM_START_BEHIND: float = 26.0
const STORM_BASE_SPEED: float = 11.0
const STORM_MAX_SPEED: float = 22.0
const STORM_SPEED_RAMP_DIST: float = 1500.0
const STORM_RUBBERBAND_DIST: float = 55.0
const COMBO_MAX: int = 8
const COMBO_DURATION: float = 4.5
const HIGH_SPEED_THRESHOLD: float = 25.0
const SLOWMO_TIME_SCALE: float = 0.30

const ACCENT_CYAN := Color(0.45, 0.93, 1.0)
const ACCENT_GOLD := Color(1.0, 0.84, 0.35)
const ACCENT_GREEN := Color(0.45, 0.96, 0.68)

var _generator = EndlessTerrainGeneratorScript.new()
var _world_offset: Vector3 = Vector3.ZERO
var _run_seed: int = 1001
var _spawned_segments: Dictionary = {}

var _collectibles: Array[Node3D] = []
var _pillars: Array[Node3D] = []
var _props_root: Node3D
var _storm_node: Node3D
var _storm_particles: CPUParticles3D
var _pillar_material: StandardMaterial3D

var _run_active: bool = false
var _game_over: bool = false
var _pause_open: bool = false
var _slowmo_sculpt_enabled: bool = true
var _sculpt_preview_active: bool = false

var _player_s: float = 0.0
var _distance: float = 0.0
var _score: int = 0
var _combo: int = 1
var _max_combo: int = 1
var _combo_timer: float = 0.0
var _best_score: int = 0
var _best_distance: float = 0.0

var _storm_s: float = -STORM_START_BEHIND
var _prev_player_pos: Vector3 = Vector3.ZERO
var _mag_curve_elapsed: float = 0.0
var _high_speed_elapsed: float = 0.0
var _capture_before_pause: bool = true

@onready var _sand_terrain: SandTerrain = $SandTerrain
@onready var _player: Player = $Player
@onready var _sound: SoundManager = $SoundManager
@onready var _hud = $EndlessHUD
@onready var _pause_menu = $ScenePauseMenu


func _ready() -> void:
	_props_root = Node3D.new()
	_props_root.name = "EndlessProps"
	add_child(_props_root)

	_pillar_material = StandardMaterial3D.new()
	_pillar_material.albedo_color = Color(0.16, 0.17, 0.20, 1.0)
	_pillar_material.metallic = 0.25
	_pillar_material.roughness = 0.78

	_build_storm_wall()

	_player.set_sand_terrain(_sand_terrain)
	_player.set_sound_manager(_sound)
	_player.smart_brush_enabled = true
	_player.allowed_sculpt_shapes = [
		Player.SculptShape.SMART, Player.SculptShape.WALL, Player.SculptShape.RAMP, Player.SculptShape.FINE_BRUSH,
	]
	_player.set_sculpt_shape(Player.SculptShape.SMART)
	_player.auto_slide = false
	_player.enable_fall_respawn = false
	_player.lift_enabled = false
	_player.ray_length = 80.0
	_player.sculpt_ramp_half_width = 2.6
	_player.sculpt_wall_height = 9.5
	_player.sculpt_wall_length = 36.0

	_player.natural_launched.connect(_on_player_natural_launched)
	_player.landed_with_momentum.connect(_on_player_landed_with_momentum)
	_player.reset_requested.connect(_on_restart_requested)
	_player.sculpt_preview_changed.connect(_on_sculpt_preview_changed)

	_hud.bind_player(_player)
	_hud.restart_requested.connect(_on_restart_requested)

	_pause_menu.resume_requested.connect(_on_pause_resume)
	_pause_menu.restart_requested.connect(_on_restart_requested)
	_pause_menu.slowmo_sculpt_toggled.connect(_on_slowmo_sculpt_toggled)
	_pause_menu.set_slowmo_option(true, _slowmo_sculpt_enabled)

	_start_new_run()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func _process(delta: float) -> void:
	var want_slowmo: bool = _slowmo_sculpt_enabled and _sculpt_preview_active and _run_active and not _game_over and not _pause_open
	var target_scale: float = SLOWMO_TIME_SCALE if want_slowmo else 1.0
	if not is_equal_approx(Engine.time_scale, target_scale):
		var real_delta: float = delta / maxf(Engine.time_scale, 0.05)
		var rate: float = 16.0 if want_slowmo else 20.0
		Engine.time_scale = lerpf(Engine.time_scale, target_scale, 1.0 - exp(-rate * real_delta))
		if absf(Engine.time_scale - target_scale) < 0.01:
			Engine.time_scale = target_scale


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		if key == KEY_ESCAPE:
			_set_pause_open(not _pause_open)
			get_viewport().set_input_as_handled()
			return
		if _game_over and (key == KEY_R or key == KEY_SPACE):
			_start_new_run()
			get_viewport().set_input_as_handled()
			return
		if not _pause_open and key == KEY_R:
			_start_new_run()
			get_viewport().set_input_as_handled()
			return
		if not _pause_open and not _game_over and event.is_action_pressed(&"sculpt_slowmo"):
			_on_slowmo_sculpt_toggled(not _slowmo_sculpt_enabled)
			get_viewport().set_input_as_handled()
			return


func _physics_process(delta: float) -> void:
	if not _run_active or _game_over or _pause_open:
		return

	_update_player_s()
	_check_world_window_shift_2d()
	_update_distance_and_tricks(delta)
	_check_collectibles()
	_update_sandstorm(delta)

	var storm_dist: float = maxf(_player_s - _storm_s, 0.0)
	var combo_ratio: float = clampf(_combo_timer / COMBO_DURATION, 0.0, 1.0) if _combo > 1 else 0.0
	_hud.update_run_state(_distance, _score, _combo, combo_ratio, storm_dist)

	var avalanche_prox: float = clampf(1.0 - storm_dist / 42.0, 0.0, 1.0)
	_sound.set_avalanche_loop(maxf(_sand_terrain.active_collapse_intensity, avalanche_prox * 0.85))

	if _storm_s >= _player_s - 1.5:
		_trigger_game_over("被坍塌沙暴吞没")
		return

	var ground_y: float = _sand_terrain.get_height_at_world_pos(_player.global_position)
	if _player.global_position.y < minf(ground_y - 14.0, -24.0):
		_trigger_game_over("坠入无尽沙渊")
		return

	_prev_player_pos = _player.global_position


func _start_new_run() -> void:
	Engine.time_scale = 1.0
	_sculpt_preview_active = false
	_set_pause_open(false, false)
	_game_over = false
	_run_active = true
	_run_seed += 1
	_generator.reset(_run_seed)
	_spawned_segments.clear()
	_clear_all_props()

	# Place the initial 128m x 128m window slightly ahead of world (0, 0) along -Z.
	_world_offset = Vector3(0.0, INITIAL_WORLD_OFFSET_Y, -LEAD_OFFSET_METERS)
	_sand_terrain.reset_world_origin_offset()
	_sand_terrain.set_world_origin_offset(_world_offset)
	_sand_terrain.set_terrain_preset(_initial_height_sample, _initial_mag_sample)

	_player_s = 0.0
	_distance = 0.0
	_score = 0
	_combo = 1
	_max_combo = 1
	_combo_timer = 0.0
	_mag_curve_elapsed = 0.0
	_high_speed_elapsed = 0.0
	_storm_s = -STORM_START_BEHIND

	var spawn_local := Vector3(0.0, 0.0, LEAD_OFFSET_METERS)
	spawn_local.y = _sand_terrain.get_height_at_world_pos(spawn_local) + 0.9
	_player.teleport_to(spawn_local, 0.0)
	if not _player.is_sculpt_shape_allowed(_player.sculpt_shape):
		_player.set_sculpt_shape(Player.SculptShape.SMART)
	_player.reset_peak_speed()
	_player.set_controls_paused(false)
	_player.set_mouse_captured(true)
	_player.velocity = Vector3(0.0, 0.0, -10.0)
	_prev_player_pos = _player.global_position

	_hud.hide_game_over()
	_hud.set_crosshair_visible(true)
	_spawn_visible_segments()
	_update_storm_visual()
	_hud.update_run_state(0.0, 0, 1, 0.0, STORM_START_BEHIND)


func _initial_height_sample(local_x: float, local_z: float) -> float:
	return _sample_local_terrain(local_x, local_z).x


func _initial_mag_sample(local_x: float, local_z: float) -> bool:
	return _sample_local_terrain(local_x, local_z).y >= 0.5


func _sample_local_terrain(local_x: float, local_z: float) -> Vector2:
	var world_x: float = local_x + _world_offset.x
	var world_z: float = local_z + _world_offset.z
	var sample: Vector2 = _generator.sample_terrain(world_x, world_z)
	return Vector2(sample.x - _world_offset.y, sample.y)


func _update_player_s() -> void:
	var wx: float = _player.global_position.x + _world_offset.x
	var wz: float = _player.global_position.z + _world_offset.z
	var sd: Vector2 = _generator.project_world_xz(wx, wz)
	_player_s = sd.x


func _check_world_window_shift_2d() -> void:
	# Bias window center LEAD_OFFSET_METERS ahead along the current canyon tangent so visibility is maximized in ANY direction!
	var frame: Dictionary = _generator.get_spine_frame(_player_s)
	var tangent: Vector2 = frame["tangent"]
	var desired_local_x: float = -tangent.x * LEAD_OFFSET_METERS
	var desired_local_z: float = -tangent.y * LEAD_OFFSET_METERS

	var cell: float = _sand_terrain.cell_size
	var err_x_cells: int = int(round((desired_local_x - _player.global_position.x) / cell))
	var err_z_cells: int = int(round((desired_local_z - _player.global_position.z) / cell))
	if abs(err_x_cells) < SHIFT_THRESHOLD_CELLS and abs(err_z_cells) < SHIFT_THRESHOLD_CELLS:
		return

	var shift_x: int = clampi(err_x_cells, -36, 36) if abs(err_x_cells) >= 6 else 0
	var shift_z: int = clampi(err_z_cells, -36, 36) if abs(err_z_cells) >= 6 else 0
	if shift_x == 0 and shift_z == 0:
		return
	var dx_shift: float = float(shift_x) * cell
	var dz_shift: float = float(shift_z) * cell

	# Keep local terrain height at the player centered near +4m so we never hit vertical bounds.
	var target_world_offset_y: float = _generator.get_base_height_at_s(_player_s) + INITIAL_WORLD_OFFSET_Y
	var dy_shift: float = _world_offset.y - target_world_offset_y
	var shift_vec := Vector3(dx_shift, dy_shift, dz_shift)

	_world_offset -= shift_vec
	_sand_terrain.shift_window_2d(shift_x, shift_z, dy_shift, _sample_local_terrain)
	_player.apply_world_origin_shift(shift_vec)
	_prev_player_pos += shift_vec

	for item: Node3D in _collectibles:
		if is_instance_valid(item):
			item.position += shift_vec
	for pillar: Node3D in _pillars:
		if is_instance_valid(pillar):
			pillar.position += shift_vec

	_spawn_visible_segments()
	_cull_passed_props()


func _spawn_visible_segments() -> void:
	var horizon_s: float = _player_s + 135.0
	_generator.ensure_s_coverage(horizon_s + 40.0)
	if horizon_s < EndlessTerrainGeneratorScript.START_SAFE_S:
		return
	var max_seg: int = int(floor((horizon_s - EndlessTerrainGeneratorScript.START_SAFE_S) / EndlessTerrainGeneratorScript.SEGMENT_LENGTH)) + 1
	for seg_idx: int in range(0, max_seg + 1):
		if _spawned_segments.has(seg_idx):
			continue
		_spawned_segments[seg_idx] = true
		var props: Array[Dictionary] = _generator.get_segment_props(seg_idx)
		for desc: Dictionary in props:
			var kind: String = str(desc.get("kind", ""))
			var world_pos: Vector3 = desc.get("pos", Vector3.ZERO)
			var local_pos: Vector3 = world_pos - _world_offset
			match kind:
				"ring":
					var ring = EndlessCollectibleScript.new()
					ring.setup(EndlessCollectibleScript.Kind.SKY_RING, local_pos, float(desc.get("yaw", 0.0)))
					_props_root.add_child(ring)
					_collectibles.append(ring)
				"crystal":
					var crystal = EndlessCollectibleScript.new()
					crystal.setup(EndlessCollectibleScript.Kind.CRYSTAL, local_pos, 0.0)
					_props_root.add_child(crystal)
					_collectibles.append(crystal)
				"pillar":
					var pillar_size: Vector3 = desc.get("size", Vector3(4.5, 9.0, 4.5))
					var pillar := _create_rock_pillar(local_pos, pillar_size)
					_props_root.add_child(pillar)
					_pillars.append(pillar)


func _create_rock_pillar(local_pos: Vector3, size: Vector3) -> StaticBody3D:
	return DesertMonolithScript.create(local_pos, size, local_pos.x * 0.37 + local_pos.z * 0.19)


func _cull_passed_props() -> void:
	var min_keep_s: float = minf(_storm_s - 25.0, _player_s - 70.0)

	var kept_collectibles: Array[Node3D] = []
	for item: Node3D in _collectibles:
		if not is_instance_valid(item):
			continue
		var wx: float = item.position.x + _world_offset.x
		var wz: float = item.position.z + _world_offset.z
		if _generator.project_world_xz(wx, wz).x < min_keep_s:
			item.queue_free()
		else:
			kept_collectibles.append(item)
	_collectibles = kept_collectibles

	var kept_pillars: Array[Node3D] = []
	for pillar: Node3D in _pillars:
		if not is_instance_valid(pillar):
			continue
		var wx: float = pillar.position.x + _world_offset.x
		var wz: float = pillar.position.z + _world_offset.z
		if _generator.project_world_xz(wx, wz).x < min_keep_s:
			pillar.queue_free()
		else:
			kept_pillars.append(pillar)
	_pillars = kept_pillars


func _clear_all_props() -> void:
	for item: Node3D in _collectibles:
		if is_instance_valid(item):
			item.queue_free()
	_collectibles.clear()
	for pillar: Node3D in _pillars:
		if is_instance_valid(pillar):
			pillar.queue_free()
	_pillars.clear()


func _check_collectibles() -> void:
	var curr_pos: Vector3 = _player.global_position + Vector3.UP * 0.9
	var prev_pos: Vector3 = _prev_player_pos + Vector3.UP * 0.9
	var remaining: Array[Node3D] = []
	for item: Node3D in _collectibles:
		if not is_instance_valid(item) or item.collected:
			continue
		if item.check_segment_pickup(prev_pos, curr_pos):
			if item.kind == EndlessCollectibleScript.Kind.SKY_RING:
				_award_trick("穿环加速  +%d" % (500 * _combo), 500, 1, ACCENT_CYAN)
				_player.add_speed_boost(3.2, -_player.global_basis.z)
				_sound.play_ring_boost()
			else:
				_add_score(100)
				_refresh_combo(0)
				_player.add_speed_boost(0.8, -_player.global_basis.z)
				_sound.play_collect(_combo)
			continue
		remaining.append(item)
	_collectibles = remaining


func _update_distance_and_tricks(delta: float) -> void:
	var new_distance: float = maxf(_player_s, _distance)
	var delta_dist: float = new_distance - _distance
	if delta_dist > 0.0:
		_distance = new_distance
		_score += int(round(delta_dist * 2.0 * float(_combo)))

	if _combo > 1:
		_combo_timer = maxf(_combo_timer - delta, 0.0)
		if _combo_timer <= 0.0:
			_combo = 1

	var telem: Dictionary = _player.get_movement_telemetry()
	if telem.get("on_mag_curve", false):
		_mag_curve_elapsed += delta
		if _mag_curve_elapsed >= 0.75:
			_mag_curve_elapsed = 0.0
			_award_trick("磁壁过弯  MAG CURVE", 220, 1, ACCENT_CYAN)
	else:
		_mag_curve_elapsed = 0.0

	if float(telem.get("speed_3d", 0.0)) >= HIGH_SPEED_THRESHOLD:
		_high_speed_elapsed += delta
		if _high_speed_elapsed >= 1.8:
			_high_speed_elapsed = 0.0
			_award_trick("极速狂飙  >25 m/s", 180, 1, ACCENT_GOLD)
	else:
		_high_speed_elapsed = maxf(_high_speed_elapsed - delta * 2.0, 0.0)


func _on_player_natural_launched(_origin: Vector3, launch_velocity: Vector3, _angle_deg: float) -> void:
	if not _run_active or _game_over:
		return
	if launch_velocity.length() >= 13.0:
		_award_trick("自然起飞  %.0f m/s" % launch_velocity.length(), 200, 1, ACCENT_CYAN)


func _on_player_landed_with_momentum(_pos: Vector3, incoming: Vector3, _outgoing: Vector3, retention: float) -> void:
	if not _run_active or _game_over:
		return
	if incoming.length() >= 14.0 and retention >= 0.75:
		_award_trick("完美落地  %d%%" % int(round(retention * 100.0)), 260, 1, ACCENT_GREEN)


func _award_trick(label: String, base_points: int, combo_inc: int, color: Color) -> void:
	_refresh_combo(combo_inc)
	_add_score(base_points)
	_hud.push_trick(label, color)


func _refresh_combo(combo_inc: int) -> void:
	_combo = clampi(_combo + combo_inc, 1, COMBO_MAX)
	_max_combo = maxi(_max_combo, _combo)
	_combo_timer = COMBO_DURATION


func _add_score(base_points: int) -> void:
	_score += base_points * _combo


func _update_sandstorm(delta: float) -> void:
	var progress: float = clampf(_distance / STORM_SPEED_RAMP_DIST, 0.0, 1.0)
	var storm_speed: float = lerpf(STORM_BASE_SPEED, STORM_MAX_SPEED, progress)
	var gap: float = _player_s - _storm_s
	if gap > STORM_RUBBERBAND_DIST:
		storm_speed += (gap - STORM_RUBBERBAND_DIST) * 0.45
	_storm_s += storm_speed * delta
	_update_storm_visual()


func _build_storm_wall() -> void:
	_storm_node = Node3D.new()
	_storm_node.name = "SandstormWall"
	add_child(_storm_node)

	var wall_mesh_inst := MeshInstance3D.new()
	var wall_mesh := BoxMesh.new()
	wall_mesh.size = Vector3(140.0, 48.0, 8.0)
	wall_mesh_inst.mesh = wall_mesh
	wall_mesh_inst.position = Vector3(0.0, 18.0, 4.0)
	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.82, 0.27, 0.12, 0.88)
	wall_mat.emission_enabled = true
	wall_mat.emission = Color(0.95, 0.34, 0.10, 1.0)
	wall_mat.emission_energy_multiplier = 1.65
	wall_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wall_mat.roughness = 0.9
	wall_mesh_inst.material_override = wall_mat
	wall_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_storm_node.add_child(wall_mesh_inst)

	_storm_particles = CPUParticles3D.new()
	_storm_particles.amount = 48
	_storm_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_storm_particles.lifetime = 1.4
	_storm_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_storm_particles.emission_box_extents = Vector3(48.0, 14.0, 2.5)
	_storm_particles.direction = Vector3(0.0, 0.35, -1.0)
	_storm_particles.spread = 28.0
	_storm_particles.initial_velocity_min = 9.0
	_storm_particles.initial_velocity_max = 18.0
	_storm_particles.gravity = Vector3(0.0, -3.5, 0.0)
	var p_mesh := BoxMesh.new()
	p_mesh.size = Vector3(0.7, 0.7, 0.7)
	var p_mat := StandardMaterial3D.new()
	p_mat.albedo_color = Color(0.98, 0.48, 0.22, 0.85)
	p_mat.emission_enabled = true
	p_mat.emission = Color(1.0, 0.45, 0.16, 1.0)
	p_mat.emission_energy_multiplier = 1.3
	p_mesh.material = p_mat
	_storm_particles.mesh = p_mesh
	_storm_particles.position = Vector3(0.0, 8.0, -1.0)
	_storm_node.add_child(_storm_particles)


func _update_storm_visual() -> void:
	if _storm_node == null:
		return
	var frame: Dictionary = _generator.get_spine_frame(_storm_s)
	var w_pos: Vector2 = frame["pos"]
	var base_y: float = float(frame["base_y"]) - _world_offset.y
	_storm_node.position = Vector3(w_pos.x - _world_offset.x, base_y, w_pos.y - _world_offset.z)
	_storm_node.rotation = Vector3(0.0, -float(frame["heading"]), 0.0)


func _trigger_game_over(reason: String) -> void:
	Engine.time_scale = 1.0
	_sculpt_preview_active = false
	_game_over = true
	_run_active = false
	_best_score = maxi(_best_score, _score)
	_best_distance = maxf(_best_distance, _distance)
	_player.set_controls_paused(true)
	_player.set_mouse_captured(false)
	_sound.stop_loops()
	_hud.set_crosshair_visible(false)
	var telem: Dictionary = _player.get_movement_telemetry()
	_hud.show_game_over(reason, {
		"distance": _distance,
		"score": _score,
		"peak_speed": float(telem.get("peak_speed", 0.0)),
		"max_combo": _max_combo,
		"best_score": _best_score,
		"best_distance": _best_distance,
	})


func _set_pause_open(open: bool, restore_mouse: bool = true) -> void:
	if open == _pause_open:
		return
	if open:
		Engine.time_scale = 1.0
		_sculpt_preview_active = false
		_capture_before_pause = DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED
	_pause_open = open
	_pause_menu.set_open(open)
	get_tree().paused = open
	if not _game_over:
		_player.set_controls_paused(open)
		_hud.set_crosshair_visible(not open)
		if open:
			_player.set_mouse_captured(false)
		elif restore_mouse:
			_player.set_mouse_captured(_capture_before_pause)


func _on_pause_resume() -> void:
	_set_pause_open(false)


func _on_restart_requested() -> void:
	_start_new_run()


func _on_sculpt_preview_changed(active: bool) -> void:
	_sculpt_preview_active = active


func _on_slowmo_sculpt_toggled(enabled: bool) -> void:
	_slowmo_sculpt_enabled = enabled
	_pause_menu.set_slowmo_option(true, enabled)
	if not enabled:
		Engine.time_scale = 1.0
	if _hud != null and _run_active and not _game_over:
		_hud.push_trick("塑形慢放：开启" if enabled else "塑形慢放：关闭", ACCENT_CYAN if enabled else ACCENT_GOLD)
