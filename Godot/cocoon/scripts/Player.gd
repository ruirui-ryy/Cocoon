class_name Player
extends CharacterBody3D

const MovementConfigScript = preload("res://scripts/movement/MovementConfig.gd")
const MovementSolverScript = preload("res://scripts/movement/MovementSolver.gd")
const UserSettings = preload("res://scripts/ui/UserSettings.gd")

const RAMP_HEIGHT_MIN: float = 1.6
const RAMP_HEIGHT_MAX: float = 8.5
const RAMP_HEIGHT_DEFAULT: float = 3.2

const LIFT_PROMPT := "[按住 E 上下拖动] 磁力拔高 / 压塌摊宽（质量守恒）"

enum SculptShape { WALL, RAMP, FINE_BRUSH }

signal brush_radius_changed(new_radius: float)
signal mouse_capture_changed(is_captured: bool)
signal target_prompt_changed(prompt_text: String)
signal speed_changed(speed: float, is_sliding: bool)
signal reset_requested
signal kinetic_state_changed(kinetic_ratio: float, charge_ratio: float, is_charging: bool, wave_ready: bool, cooldown_ratio: float, charge_time: float)
signal sand_sliced(at_position: Vector3, chunk: Node3D)
signal hitmarker_triggered(strength: float, armored: bool, killed: bool)
signal jumped(from_position: Vector3, horizontal_speed: float)
signal natural_launched(origin: Vector3, launch_velocity: Vector3, launch_angle_deg: float)
signal landed_with_momentum(at_position: Vector3, incoming_velocity: Vector3, outgoing_velocity: Vector3, retention: float)
signal sand_raised(at_position: Vector3)
signal sand_demagnetized(at_position: Vector3)
signal sand_lifted(anchor: Vector3, peak_height: float)
signal sculpt_shape_changed(new_shape: int)
signal sculpt_preview_changed(active: bool)
signal sculpt_snap_state_changed(snapped: bool)
signal sculpt_committed(shape: int, snapped: bool)

@export var kinetic_cannon_enabled: bool = false
var require_mouse_capture_for_tools: bool = true
@export var move_speed: float = 6.8
@export var sprint_speed: float = 10.5
@export var mouse_sensitivity: float = 0.0022

@export var min_brush_radius: float = 1.5
@export var max_brush_radius: float = 6.0
@export var brush_radius_step: float = 0.25
@export var fine_brush_radius: float = 1.6
@export var legacy_controls: bool = false
@export var ray_length: float = 38.0
@export var interact_length: float = 16.0

@export var sand_terrain_path: NodePath
@export var brush_enabled: bool = true
@export var lift_enabled: bool = true
@export var lift_drag_sensitivity: float = 6.2
@export var auto_slide: bool = false
@export var enable_fall_respawn: bool = true
@export var sculpt_wall_height: float = 8.5
@export var sculpt_ramp_half_width: float = 2.2
@export var heading_aligned_sculpt: bool = true
@export var sculpt_wall_length: float = 34.0

var allow_slide_input: bool = true
var allow_steer_input: bool = true
var allow_brake_input: bool = true
var allow_jump_input: bool = true
var allow_vacuum_input: bool = true
var allowed_sculpt_shapes: Array[int] = []

var brush_radius: float = 3.0
var sculpt_shape: int = SculptShape.RAMP
var movement_config = MovementConfigScript.new()
var _pitch: float = -0.18
var _spawn_position: Vector3 = Vector3(0.0, 1.2, 11.0)
var _spawn_yaw: float = 0.0
var _sand_terrain: SandTerrain
var _sound_manager: SoundManager
var _highlighted_block: RustyBlock = null

var _is_sliding: bool = false
var _is_crouching: bool = false
var _was_on_floor: bool = false
var _coyote_remaining: float = 0.0
var _slide_toggled: bool = false
var _jump_buffer_remaining: float = 0.0
var _just_jumped: bool = false
var _launch_grace_remaining: float = 0.0
var _air_origin_kind: String = "fall"
var _air_start_pos: Vector3 = Vector3.ZERO
var _air_elapsed: float = 0.0
var _last_launch_speed: float = 0.0
var _last_launch_angle_deg: float = 0.0
var _last_air_distance: float = 0.0
var _last_air_time: float = 0.0
var _last_air_kind: String = ""
var _was_sliding: bool = false
var _on_mag_curve: bool = false
var _surface_contact_normal: Vector3 = Vector3.UP
var _surface_contact_pos: Vector3 = Vector3.ZERO
var _smoothed_normal: Vector3 = Vector3.UP
var _slide_kick_cooldown: float = 0.0
var _slope_deg: float = 0.0
var _surface_kind: String = "air"
var _accel_signed: float = 0.0
var _last_landing_retention: float = 0.0
var _last_landing_speed_in: float = 0.0
var _last_landing_speed_out: float = 0.0
var _last_landing_impact: float = 0.0
var _peak_speed: float = 0.0
var _carve_roll: float = 0.0
var _controls_paused: bool = false
var _movement_frozen: bool = false
var _sculpt_snap_guide: Dictionary = {}
var _sculpt_snapped: bool = false
var _primary_lockout: bool = false
var _vector_press_pending: bool = false
var _vacuum_lockout: bool = false
var _sculpt_dragging: bool = false
var _sculpt_points: PackedVector3Array = PackedVector3Array()
var _sculpt_tip: Vector3
var _sculpt_ledge_y: float = -INF
var _sculpt_anchor: Vector3 = Vector3.ZERO
var _sculpt_forward: Vector3 = Vector3.FORWARD
var _sculpt_right: Vector3 = Vector3.RIGHT
var _sculpt_wall_curve: float = 0.0
var _sculpt_ramp_height: float = RAMP_HEIGHT_DEFAULT
var _preview_dirty: bool = false
var _demag_sfx_cooldown: float = 0.0
var _base_head_y: float = 1.6
var _crouch_head_y: float = 1.08
var _is_magnetic_lifting: bool = false
var _lift_anchor_world: Vector3 = Vector3.ZERO
var _lift_last_y: float = 0.0
var _lift_last_pitch: float = 0.0
var _current_prompt: String = ""
var _slide_sparks: CPUParticles3D
var _slide_spark_mat: StandardMaterial3D

var _kinetic_meter: float = 0.0
var _charge_ratio: float = 0.0
var _is_charging_cannon: bool = false
var _wave_ready: bool = false
var _cannon_cooldown_ratio: float = 0.0
var _shoulder_rig: Node3D
var _shoulder_barrel: Node3D
var _shoulder_core_mat: StandardMaterial3D
var _shoulder_ring_pivots: Array[Node3D] = []
var _shoulder_fins: Array[MeshInstance3D] = []
var _shoulder_recoil: float = 0.0
var _shoulder_charge_visual: float = 0.0
var _shoulder_deploy: float = 0.0
var _shoulder_idle: float = 0.0
var _cam_kick_pitch: float = 0.0
var _cam_kick_roll: float = 0.0
var _cam_kick_fov: float = 0.0
var _boost_control_remaining: float = 0.0
var _boost_ready_aim: bool = false
var _last_move_dir: Vector3 = Vector3.ZERO
var cannon_effects_root: Node3D
var _push_pull: ArenaPushPull
var _cannon_rmb_lockout := false


@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D


func _ready() -> void:
	UserSettings.ensure_loaded()
	_spawn_position = global_position
	_spawn_yaw = rotation.y
	head.rotation.x = _pitch
	_base_head_y = head.position.y

	if not sand_terrain_path.is_empty():
		_sand_terrain = get_node_or_null(sand_terrain_path) as SandTerrain

	floor_max_angle = deg_to_rad(movement_config.floor_max_angle_deg)
	floor_snap_length = 0.25
	floor_stop_on_slope = false
	floor_constant_speed = false

	set_mouse_captured(true)
	brush_radius_changed.emit(brush_radius)
	_setup_slide_sparks()
	_build_shoulder_cannon()


func set_sand_terrain(terrain: SandTerrain) -> void:
	_sand_terrain = terrain


func set_sound_manager(sound_mgr: SoundManager) -> void:
	_sound_manager = sound_mgr


func _unhandled_input(event: InputEvent) -> void:
	if _controls_paused:
		return

	if event.is_action_pressed("ui_cancel"):
		_toggle_mouse_capture()
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed \
			and DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED:
		_primary_lockout = true
		set_mouse_captured(true)
		return

	if event is InputEventMouseMotion and DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		if _sculpt_dragging and heading_aligned_sculpt and sculpt_shape != SculptShape.FINE_BRUSH:
			if sculpt_shape == SculptShape.WALL:
				_sculpt_wall_curve = clampf(_sculpt_wall_curve + motion.relative.x * 0.0052, -1.0, 1.0)
			else:
				_sculpt_ramp_height = clampf(_sculpt_ramp_height - motion.relative.y * 0.018, RAMP_HEIGHT_MIN, RAMP_HEIGHT_MAX)
			_preview_dirty = true
			return
		var sens: float = UserSettings.mouse_sensitivity
		var y_sign: float = -1.0 if UserSettings.invert_y else 1.0
		rotate_y(-motion.relative.x * sens)
		var previous_pitch := _pitch
		_pitch = clampf(_pitch - motion.relative.y * sens * y_sign, deg_to_rad(-85.0), deg_to_rad(85.0))
		head.rotation.x = head.rotation.x + _pitch - previous_pitch if kinetic_cannon_enabled else _pitch
		return

	if event.is_action_pressed("reset_terrain"):
		reset_requested.emit()
		return
	if event.is_action_pressed("slide_toggle") and not legacy_controls and allow_slide_input:
		_slide_toggled = not _slide_toggled
		return
	if event.is_action_released("sculpt_raise"):
		_primary_lockout = false
	elif event.is_action_pressed("sculpt_raise") and brush_enabled and not legacy_controls and not _primary_lockout \
			and DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED:
		_vector_press_pending = true
	if not brush_enabled or DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED:
		return
	if event.is_action_pressed("brush_increase") or event.is_action_pressed("brush_decrease"):
		var step: int = 1 if event.is_action_pressed("brush_increase") else -1
		if legacy_controls:
			_adjust_brush_radius(step * brush_radius_step)
		elif not allowed_sculpt_shapes.is_empty():
			var idx: int = allowed_sculpt_shapes.find(sculpt_shape)
			var next_idx: int = 0 if idx < 0 else posmod(idx - step, allowed_sculpt_shapes.size())
			set_sculpt_shape(allowed_sculpt_shapes[next_idx])
		else:
			set_sculpt_shape(posmod(sculpt_shape - step, SculptShape.size()))
	elif event is InputEventKey and event.pressed and not event.echo and not legacy_controls:
		var key: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		match key:
			KEY_1:
				if is_sculpt_shape_allowed(SculptShape.WALL):
					set_sculpt_shape(SculptShape.WALL)
			KEY_2:
				if is_sculpt_shape_allowed(SculptShape.RAMP):
					set_sculpt_shape(SculptShape.RAMP)
			KEY_3:
				if is_sculpt_shape_allowed(SculptShape.FINE_BRUSH):
					set_sculpt_shape(SculptShape.FINE_BRUSH)


func _physics_process(delta: float) -> void:
	if _demag_sfx_cooldown > 0.0:
		_demag_sfx_cooldown = maxf(_demag_sfx_cooldown - delta, 0.0)

	if not _movement_frozen:
		_handle_movement(delta)
	_update_kinetic_meter(delta)
	_handle_interaction_and_sculpting(delta)
	_sync_cannon_state()
	_update_shoulder_cannon(delta)
	_update_camera_feel(delta)
	_update_slide_sparks()

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	var speed_3d: float = velocity.length()
	_peak_speed = maxf(_peak_speed, speed_3d)
	speed_changed.emit(horiz_speed, _is_sliding)

	if _sound_manager != null:
		var slide_intensity: float = 0.0
		if (is_on_floor() or _on_mag_curve) and (_is_sliding or horiz_speed > 11.0):
			slide_intensity = clampf((horiz_speed - 3.5) / 14.0, 0.0, 1.0)
		_sound_manager.set_slide_loop(slide_intensity, horiz_speed / movement_config.slide_max_speed_safety)
		var wind_intensity: float = clampf((speed_3d - 8.0) / 22.0, 0.0, 1.0) if not _was_on_floor and not _on_mag_curve else 0.0
		_sound_manager.set_air_wind_loop(wind_intensity, clampf(speed_3d / 32.0, 0.0, 1.0))

	if enable_fall_respawn and global_position.y < -18.0:
		respawn()


func respawn() -> void:
	teleport_to(_spawn_position, _spawn_yaw)


func set_checkpoint(checkpoint_position: Vector3) -> void:
	_spawn_position = checkpoint_position


func apply_world_origin_shift(offset: Vector3) -> void:
	global_position += offset
	_air_start_pos += offset
	_surface_contact_pos += offset
	_spawn_position += offset
	if _sculpt_dragging:
		_sculpt_anchor += offset
		_sculpt_tip += offset
		for i: int in range(_sculpt_points.size()):
			_sculpt_points[i] = _sculpt_points[i] + offset
		if is_finite(_sculpt_ledge_y):
			_sculpt_ledge_y += offset.y
		_preview_dirty = true
	if _is_magnetic_lifting:
		_lift_anchor_world += offset
		_lift_last_y += offset.y


func add_speed_boost(delta_speed: float, fallback_dir: Vector3 = Vector3.ZERO) -> void:
	if delta_speed <= 0.0:
		return
	var speed: float = velocity.length()
	var dir: Vector3
	if speed > 0.25:
		dir = velocity / speed
	elif fallback_dir.length_squared() > 0.0001:
		dir = fallback_dir.normalized()
	else:
		var horiz_fwd := Vector3(-global_basis.z.x, 0.0, -global_basis.z.z)
		dir = horiz_fwd.normalized() if horiz_fwd.length_squared() > 0.0001 else Vector3.FORWARD
	var max_speed: float = movement_config.slide_max_speed_safety
	velocity = dir * minf(speed + delta_speed, max_speed)


func teleport_to(pos: Vector3, yaw_rad: float) -> void:
	global_position = pos
	rotation.y = yaw_rad
	velocity = Vector3.ZERO
	_boost_control_remaining = 0.0
	_boost_ready_aim = false
	_last_move_dir = Vector3.ZERO
	_slide_toggled = false
	_is_sliding = false
	_was_sliding = false
	_is_crouching = false
	_was_on_floor = false
	_just_jumped = false
	_coyote_remaining = 0.0
	_jump_buffer_remaining = 0.0
	_launch_grace_remaining = 0.0
	_air_origin_kind = "fall"
	_air_start_pos = pos
	_air_elapsed = 0.0
	_last_launch_speed = 0.0
	_last_launch_angle_deg = 0.0
	_last_air_distance = 0.0
	_last_air_time = 0.0
	_last_landing_retention = 0.0
	_last_landing_speed_in = 0.0
	_last_landing_speed_out = 0.0
	_last_landing_impact = 0.0
	_last_air_kind = ""
	_slide_kick_cooldown = 0.0
	_on_mag_curve = false
	_surface_contact_normal = Vector3.UP
	_surface_contact_pos = pos
	_smoothed_normal = Vector3.UP
	_slope_deg = 0.0
	_surface_kind = "air"
	_accel_signed = 0.0
	_carve_roll = 0.0
	floor_snap_length = 0.25
	_end_magnetic_lift()
	cancel_sculpting()


func is_sculpt_shape_allowed(shape: int) -> bool:
	return allowed_sculpt_shapes.is_empty() or shape in allowed_sculpt_shapes


func is_slide_toggled() -> bool:
	return _slide_toggled


func set_slide_toggled(enabled: bool) -> void:
	_slide_toggled = enabled


func trigger_buffered_jump() -> void:
	if allow_jump_input:
		_jump_buffer_remaining = movement_config.jump_buffer_time


func get_movement_telemetry() -> Dictionary:
	return {
		"speed_3d": velocity.length(),
		"horiz_speed": Vector2(velocity.x, velocity.z).length(),
		"vert_speed": velocity.y,
		"peak_speed": _peak_speed,
		"slope_deg": _slope_deg,
		"surface_kind": _surface_kind,
		"is_sliding": _is_sliding,
		"slide_toggled": _slide_toggled,
		"on_floor": _was_on_floor,
		"on_mag_curve": _on_mag_curve,
		"accel_signed": _accel_signed,
		"sculpt_shape": sculpt_shape,
		"air_origin_kind": _air_origin_kind,
		"last_launch_speed": _last_launch_speed,
		"last_launch_angle_deg": _last_launch_angle_deg,
		"last_air_distance": _last_air_distance,
		"last_air_time": _last_air_time,
		"last_air_kind": _last_air_kind,
		"last_landing_retention": _last_landing_retention,
		"last_landing_speed_in": _last_landing_speed_in,
		"last_landing_speed_out": _last_landing_speed_out,
		"last_landing_impact": _last_landing_impact,
		"in_launch_grace": _launch_grace_remaining > 0.0,
	}


func reset_peak_speed() -> void:
	_peak_speed = velocity.length()


func set_sculpt_shape(shape: int) -> void:
	if shape < 0 or shape >= SculptShape.size() or shape == sculpt_shape:
		return
	sculpt_shape = shape
	if _sculpt_dragging:
		if shape == SculptShape.FINE_BRUSH:
			_cancel_vector_drag()
		else:
			_preview_dirty = true
	sculpt_shape_changed.emit(sculpt_shape)


func set_controls_paused(paused: bool) -> void:
	_controls_paused = paused
	if paused:
		_boost_ready_aim = false
		_jump_buffer_remaining = 0.0
		_end_magnetic_lift()
		cancel_sculpting()


func set_movement_frozen(frozen: bool) -> void:
	_movement_frozen = frozen
	if frozen:
		_jump_buffer_remaining = 0.0
		if _sound_manager != null:
			_sound_manager.stop_loops()


func set_sculpt_snap_guide(guide: Dictionary) -> void:
	_sculpt_snap_guide = guide
	_sculpt_snapped = false


func clear_sculpt_snap_guide() -> void:
	_sculpt_snap_guide.clear()
	if _sculpt_snapped:
		_sculpt_snapped = false
		sculpt_snap_state_changed.emit(false)


func set_mouse_captured(captured: bool) -> void:
	if captured and Input.is_action_pressed("sculpt_raise"):
		_primary_lockout = true
	if not captured:
		_end_magnetic_lift()
		cancel_sculpting()
	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_CAPTURED if captured else DisplayServer.MOUSE_MODE_VISIBLE)
	mouse_capture_changed.emit(captured)


func _toggle_mouse_capture() -> void:
	set_mouse_captured(DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED)


func _adjust_brush_radius(delta_r: float) -> void:
	var updated: float = clampf(brush_radius + delta_r, min_brush_radius, max_brush_radius)
	if not is_equal_approx(updated, brush_radius):
		brush_radius = updated
		brush_radius_changed.emit(brush_radius)


func _handle_movement(delta: float) -> void:
	var cfg = movement_config
	floor_max_angle = deg_to_rad(cfg.floor_max_angle_deg)
	_launch_grace_remaining = maxf(_launch_grace_remaining - delta, 0.0)
	var on_floor_now: bool = _was_on_floor and is_on_floor() and _launch_grace_remaining <= 0.0
	var jump_pressed: bool = not _controls_paused and allow_jump_input and Input.is_action_just_pressed("jump")
	if not allow_jump_input:
		_jump_buffer_remaining = 0.0
	else:
		_jump_buffer_remaining = cfg.jump_buffer_time if jump_pressed else maxf(_jump_buffer_remaining - delta, 0.0)
	_slide_kick_cooldown = maxf(_slide_kick_cooldown - delta, 0.0)
	_just_jumped = false

	var input_dir: Vector2 = Vector2.ZERO if (_controls_paused or not allow_steer_input) else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if not allow_brake_input:
		input_dir.y = minf(input_dir.y, 0.0)
	var move_dir: Vector3 = (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	_last_move_dir = move_dir
	_boost_control_remaining = maxf(_boost_control_remaining - delta, 0.0)
	var shift_held: bool = not _controls_paused and Input.is_key_pressed(KEY_SHIFT)
	var slide_key_held: bool = Input.is_action_pressed("slide_hold") if not legacy_controls else Input.is_key_pressed(KEY_CTRL)
	var slide_held: bool = not _controls_paused and allow_slide_input and (auto_slide or _slide_toggled or slide_key_held)
	var run_speed_override: float = -1.0
	if legacy_controls:
		run_speed_override = sprint_speed if shift_held else move_speed

	var surface_probe_pos: Vector3 = _surface_contact_pos if _on_mag_curve else global_position
	if _on_mag_curve and (_sand_terrain == null or not MovementSolverScript.can_adhere_magnetic_curve(
		_surface_contact_normal, velocity.length(), slide_held, _sand_terrain.is_magnetized_at_world_pos(surface_probe_pos), cfg
	)):
		_on_mag_curve = false
	var on_surface_now: bool = on_floor_now or (_on_mag_curve and _launch_grace_remaining <= 0.0)
	var contact_normal: Vector3 = get_floor_normal() if on_floor_now else _surface_contact_normal
	var sand_floor: bool = on_surface_now and (_surface_kind == "magnetized" or _surface_kind == "loose")
	var on_magnetized: bool = sand_floor and _sand_terrain.is_magnetized_at_world_pos(surface_probe_pos)
	if on_surface_now:
		var sampled: Vector3 = _sample_ground_normal(contact_normal, sand_floor, surface_probe_pos)
		_smoothed_normal = _smoothed_normal.slerp(sampled, 1.0 - exp(-cfg.normal_smooth_rate * delta)).normalized()

	var n: Vector3 = _smoothed_normal
	var solver_basis: Quaternion = Quaternion.IDENTITY
	var solver_velocity: Vector3 = velocity
	if on_surface_now:
		# Evaluate forces on the smoothed slope and travel along the physical contact plane.
		solver_basis = Quaternion(contact_normal, n)
		solver_velocity = solver_basis * MovementSolverScript.project_onto_plane(velocity, contact_normal)
	var tangent: Vector3 = MovementSolverScript.project_onto_plane(solver_velocity, n)
	var tangent_speed: float = tangent.length()
	_slope_deg = MovementSolverScript.slope_angle_deg(n) if on_surface_now else 0.0
	var mu: float = cfg.slide_friction_magnetized if on_magnetized else cfg.slide_friction_loose
	_is_sliding = _on_mag_curve or (on_floor_now and cfg.enable_gravity_slide and slide_held and (tangent_speed > cfg.slide_min_speed or _slope_deg > rad_to_deg(atan(mu))))
	_is_crouching = on_surface_now and slide_held
	_carve_roll = 0.0

	var control_mult := 1.0
	if _boost_control_remaining > 0.0 and ArenaPhysicsConfig.explosion_boost_control_enabled:
		control_mult = maxf(ArenaPhysicsConfig.explosion_boost_control_mult, 1.0)

	if _is_sliding:
		var steer: Vector3 = MovementSolverScript.project_onto_plane(move_dir, n)
		if not _was_sliding and _slide_kick_cooldown <= 0.0:
			var forward: Vector3 = steer.normalized() if not steer.is_zero_approx() else tangent.normalized()
			if not forward.is_zero_approx():
				var entry_cap: float = (run_speed_override if run_speed_override >= 0.0 else cfg.run_speed) + cfg.slide_entry_boost
				var add_speed: float = clampf(entry_cap - tangent.dot(forward), 0.0, cfg.slide_entry_boost)
				if add_speed > 0.001:
					solver_velocity = tangent + forward * add_speed
					_slide_kick_cooldown = cfg.slide_entry_cooldown
		var original_carve_rate: float = cfg.slide_carve_rate
		cfg.slide_carve_rate *= control_mult
		var slide: Dictionary = MovementSolverScript.step_gravity_slide(solver_velocity, n, move_dir, on_magnetized, cfg, delta, _on_mag_curve)
		cfg.slide_carve_rate = original_carve_rate
		velocity = slide.velocity
		_accel_signed = slide.accel_signed
		var right: Vector3 = velocity.normalized().cross(n)
		_carve_roll = -deg_to_rad(4.5) * clampf(steer.dot(right), -1.0, 1.0)
		if _on_mag_curve or _slope_deg > 22.0:
			_carve_roll += clampf(-n.dot(global_basis.x), -1.0, 1.0) * deg_to_rad(cfg.mag_curve_camera_roll_deg)
	elif on_floor_now:
		velocity = MovementSolverScript.step_ground_run(solver_velocity, n, move_dir, slide_held, cfg, delta, run_speed_override)
		_accel_signed = (velocity.length() - tangent_speed) / maxf(delta, 0.0001)
	else:
		var original_air_accel: float = cfg.air_accel
		cfg.air_accel *= control_mult
		velocity = MovementSolverScript.step_air(velocity, move_dir, cfg, delta, run_speed_override)
		cfg.air_accel = original_air_accel
		_accel_signed = 0.0

	if on_surface_now:
		velocity = solver_basis.inverse() * velocity

	var launched: bool = false
	var wants_jump: bool = jump_pressed or _jump_buffer_remaining > 0.0
	# An explicit jump keeps priority when the player reaches a crest on the same tick.
	if on_surface_now and not wants_jump and cfg.enable_natural_launch and velocity.length_squared() >= cfg.launch_min_speed * cfg.launch_min_speed:
		var probe: Dictionary = _probe_ahead_surface(velocity, contact_normal, sand_floor, cfg)
		# Use the smoothed sand normal across terrain facets and the contact normal on static ramps.
		var launch_normal: Vector3 = n if sand_floor else contact_normal
		var launch: Dictionary = MovementSolverScript.evaluate_natural_launch(
			velocity, launch_normal, probe.normal_ahead, probe.y_now, probe.y_ahead, probe.has_surface, probe.dt_look, cfg,
			cfg.mag_curve_adhesion if _on_mag_curve else 0.0
		)
		if launch.should_launch:
			launched = true
			_on_mag_curve = false
			velocity = launch.launch_velocity
			_is_sliding = false
			_was_sliding = false
			_coyote_remaining = 0.0
			_launch_grace_remaining = cfg.launch_grace_time
			floor_snap_length = 0.0
			_air_origin_kind = "launch"
			_air_start_pos = global_position
			_air_elapsed = 0.0
			_last_launch_speed = velocity.length()
			_last_launch_angle_deg = launch.launch_angle_deg
			natural_launched.emit(global_position, velocity, _last_launch_angle_deg)
			if _sound_manager != null:
				_sound_manager.play_launch(_last_launch_speed)

	if wants_jump and (on_surface_now or _coyote_remaining > 0.0):
		if _on_mag_curve and not on_floor_now:
			var jump_dir: Vector3 = Vector3.UP.lerp(n, 0.55).normalized()
			velocity = MovementSolverScript.project_onto_plane(velocity, jump_dir) + jump_dir * (maxf(velocity.dot(jump_dir), 0.0) + cfg.jump_velocity)
			_on_mag_curve = false
			_launch_grace_remaining = cfg.launch_grace_time
		else:
			velocity.y = maxf(velocity.y, 0.0) + cfg.jump_velocity
		_is_sliding = false
		_coyote_remaining = 0.0
		_jump_buffer_remaining = 0.0
		_just_jumped = true
		_air_origin_kind = "jump"
		_air_start_pos = global_position
		_air_elapsed = 0.0
		jumped.emit(global_position, Vector2(velocity.x, velocity.z).length())
		if _sound_manager != null:
			_sound_manager.play_jump()

	var ground_gravity: Vector3 = MovementSolverScript.project_onto_plane(Vector3.DOWN * cfg.gravity, n)
	floor_snap_length = 0.25
	if _just_jumped or launched or _launch_grace_remaining > 0.0:
		floor_snap_length = 0.0
	elif _is_sliding and ground_gravity.dot(velocity) > 0.0:
		tangent_speed = velocity.length()
		var tan_slope: float = tan(deg_to_rad(_slope_deg))
		floor_snap_length = clampf(tangent_speed * delta * tan_slope * 1.65 + 0.18, 0.25, 1.05)

	_handle_sand_safety_and_surface_momentum(delta)
	var pre_move_velocity: Vector3 = velocity
	if _on_mag_curve and not _just_jumped and not launched:
		floor_snap_length = 0.0
		velocity -= n * (cfg.mag_curve_adhesion * delta)
	move_and_slide()
	var mag_contact: Dictionary = {"active": false}
	if not launched and not _just_jumped and _launch_grace_remaining <= 0.0:
		mag_contact = _find_mag_curve_contact(slide_held, cfg, pre_move_velocity)
	if on_surface_now and not _just_jumped and not launched and _launch_grace_remaining <= 0.0 and not is_on_floor() and not mag_contact.active:
		floor_snap_length = maxf(floor_snap_length, 0.25)
		apply_floor_snap()

	var grounded: bool = is_on_floor() and _launch_grace_remaining <= 0.0 and not launched
	var take_mag_curve: bool = mag_contact.active and (not grounded or pre_move_velocity.dot(mag_contact.normal) <= 0.5)
	_on_mag_curve = take_mag_curve
	if take_mag_curve:
		grounded = false
	if grounded:
		var new_floor_normal: Vector3 = get_floor_normal()
		var new_sand_floor: bool = _has_sand_floor()
		var new_on_magnetized: bool = new_sand_floor and _sand_terrain.is_magnetized_at_world_pos(global_position)
		if not on_surface_now:
			_resolve_surface_landing(pre_move_velocity, new_floor_normal, new_sand_floor, slide_held, new_on_magnetized, cfg)
		elif not is_on_wall() and not _just_jumped:
			var pre_tangent_speed: float = pre_move_velocity.length()
			# CharacterBody3D can zero Y after a floor collision. Reconstruct the
			# tangent from the remaining XZ motion before measuring seam losses.
			if is_zero_approx(velocity.y):
				velocity.y = -velocity.dot(new_floor_normal) / new_floor_normal.y
				velocity = velocity.limit_length(pre_tangent_speed)
			if _is_sliding:
				velocity = MovementSolverScript.preserve_seam_momentum(pre_tangent_speed, velocity, new_floor_normal, contact_normal)
		_surface_kind = "ground"
		if new_sand_floor:
			_surface_kind = "magnetized" if new_on_magnetized else "loose"
		_coyote_remaining = cfg.coyote_time
	elif _on_mag_curve:
		_surface_contact_normal = mag_contact.normal
		_surface_contact_pos = mag_contact.pos
		if not on_surface_now:
			_resolve_surface_landing(pre_move_velocity, _surface_contact_normal, true, true, true, cfg, _surface_contact_pos)
		else:
			var projected: Vector3 = MovementSolverScript.project_onto_plane(pre_move_velocity, _surface_contact_normal)
			velocity = MovementSolverScript.preserve_seam_momentum(pre_move_velocity.length(), projected, _surface_contact_normal, contact_normal, 0.88)
		_slope_deg = MovementSolverScript.slope_angle_deg(_surface_contact_normal)
		_surface_kind = "magnetized"
		_is_sliding = true
		_coyote_remaining = cfg.coyote_time
	else:
		if (on_surface_now or _surface_kind != "air") and not _just_jumped and not launched:
			_air_origin_kind = "fall"
			_air_start_pos = global_position
			_air_elapsed = 0.0
		_air_elapsed += delta
		_surface_kind = "air"
		_slope_deg = 0.0
		_is_sliding = false
		if on_surface_now and not _just_jumped and not launched:
			_coyote_remaining = cfg.coyote_time
		else:
			_coyote_remaining = maxf(_coyote_remaining - delta, 0.0)

	_was_sliding = _is_sliding
	_was_on_floor = grounded


func _resolve_surface_landing(incoming: Vector3, contact_normal: Vector3, sand_surface: bool, slide_held: bool, magnetized: bool, cfg, sample_pos: Vector3 = Vector3(INF, INF, INF)) -> void:
	_last_air_time = _air_elapsed
	_last_air_distance = Vector2(global_position.x - _air_start_pos.x, global_position.z - _air_start_pos.z).length()
	_last_air_kind = _air_origin_kind
	_air_elapsed = 0.0
	_smoothed_normal = _sample_ground_normal(contact_normal, sand_surface, sample_pos)
	_slope_deg = MovementSolverScript.slope_angle_deg(_smoothed_normal)
	var result: Dictionary = MovementSolverScript.resolve_landing(incoming, _smoothed_normal, slide_held, magnetized, cfg)
	if cfg.enable_landing_conversion:
		var basis := Quaternion(contact_normal, _smoothed_normal)
		velocity = basis.inverse() * result.velocity
		if result.converted_slide:
			_is_sliding = true
	_last_landing_retention = result.retention
	_last_landing_speed_in = result.speed_in
	_last_landing_speed_out = result.speed_out
	_last_landing_impact = result.impact_speed
	landed_with_momentum.emit(global_position, incoming, velocity, _last_landing_retention)
	if _last_landing_impact > 3.0 and _sound_manager != null:
		_sound_manager.play_land(_last_landing_impact)


func _find_mag_curve_contact(slide_held: bool, cfg, incoming_velocity: Vector3 = Vector3.ZERO) -> Dictionary:
	if not cfg.enable_magnetic_curve or not slide_held or _sand_terrain == null or _launch_grace_remaining > 0.0 or _just_jumped:
		return {"active": false}

	var best_normal: Vector3 = Vector3.ZERO
	var best_pos: Vector3 = global_position
	var best_alignment: float = -INF
	var speed: float = velocity.length()
	for i: int in range(get_slide_collision_count()):
		var contact: KinematicCollision3D = get_slide_collision(i)
		for j: int in range(contact.get_collision_count()):
			if contact.get_collider(j) != _sand_terrain:
				continue
			var normal: Vector3 = contact.get_normal(j)
			var pos: Vector3 = contact.get_position(j)
			var alignment: float = normal.dot(_smoothed_normal)
			var tangent_speed: float = MovementSolverScript.project_onto_plane(incoming_velocity, normal).length()
			if alignment > best_alignment and MovementSolverScript.can_adhere_magnetic_curve(
				normal, maxf(speed, tangent_speed), slide_held, _sand_terrain.is_magnetized_at_world_pos(pos), cfg
			):
				best_normal = normal
				best_pos = pos
				best_alignment = alignment
	if best_normal != Vector3.ZERO:
		return {"active": true, "normal": best_normal, "pos": best_pos}

	if _on_mag_curve:
		var origin: Vector3 = global_position + Vector3.UP * 0.5
		var query := PhysicsRayQueryParameters3D.create(origin, origin - _smoothed_normal * 1.1, collision_mask, [get_rid()])
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
		if hit.get("collider") == _sand_terrain:
			var normal: Vector3 = hit.normal
			var tangent_speed: float = MovementSolverScript.project_onto_plane(incoming_velocity, normal).length()
			if MovementSolverScript.can_adhere_magnetic_curve(
				normal, maxf(speed, tangent_speed), slide_held, _sand_terrain.is_magnetized_at_world_pos(hit.position), cfg
			):
				return {"active": true, "normal": normal, "pos": hit.position}
	return {"active": false}


func _probe_ahead_surface(travel_vel: Vector3, floor_normal: Vector3, sand_floor: bool, cfg) -> Dictionary:
	var horiz := Vector3(travel_vel.x, 0.0, travel_vel.z)
	var speed_3d: float = maxf(travel_vel.length(), 0.1)
	if horiz.length() < 0.1:
		return {"has_surface": true, "y_now": global_position.y, "y_ahead": global_position.y, "normal_ahead": floor_normal, "dt_look": cfg.launch_lookahead_time}

	var dt_look: float = clampf(cfg.launch_lookahead_time, minf(0.55 / speed_3d, cfg.launch_lookahead_time * 1.5), 1.8 / speed_3d)
	var sample_origin: Vector3 = _surface_contact_pos if _on_mag_curve else global_position
	var ahead_xz: Vector3 = sample_origin + horiz * dt_look
	var y_now: float = sample_origin.y
	if sand_floor and _sand_terrain != null and _sand_terrain.is_within_bounds(sample_origin):
		y_now = _sand_terrain.get_height_at_world_pos(sample_origin)
	else:
		# The capsule stands above the surface directly below it on a slope.
		# Measure clearance from that surface, in the same frame as the ahead hit.
		var current_query := PhysicsRayQueryParameters3D.create(
			sample_origin + Vector3.UP * 0.25, sample_origin + Vector3.DOWN * 0.75, collision_mask, [get_rid()]
		)
		var current_hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(current_query)
		if not current_hit.is_empty():
			y_now = current_hit.position.y
	var ray_start := Vector3(ahead_xz.x, y_now + maxf(travel_vel.y * dt_look, 0.0) + 2.5, ahead_xz.z)
	var query := PhysicsRayQueryParameters3D.create(ray_start, ray_start + Vector3.DOWN * 8.0, collision_mask, [get_rid()])
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)

	var has_surface: bool = not hit.is_empty()
	var y_ahead: float = hit.position.y if has_surface else y_now
	var normal_ahead: Vector3 = hit.normal if has_surface else floor_normal
	if _sand_terrain != null and _sand_terrain.is_within_bounds(ahead_xz):
		var terrain_y: float = _sand_terrain.get_height_at_world_pos(ahead_xz)
		if not has_surface or hit.collider == _sand_terrain or y_ahead < terrain_y - 0.1:
			has_surface = true
			y_ahead = terrain_y
			normal_ahead = _sand_terrain.get_smooth_normal_at_world_pos(ahead_xz, 0.50)
	return {"has_surface": has_surface, "y_now": y_now, "y_ahead": y_ahead, "normal_ahead": normal_ahead, "dt_look": dt_look}


func _has_sand_floor() -> bool:
	if _sand_terrain == null or not _sand_terrain.is_within_bounds(global_position):
		return false
	for i: int in range(get_slide_collision_count()):
		var contact: KinematicCollision3D = get_slide_collision(i)
		for j: int in range(contact.get_collision_count()):
			if contact.get_normal(j).dot(Vector3.UP) >= cos(floor_max_angle):
				return contact.get_collider(j) == _sand_terrain
	# Snap contacts may be absent from the slide collision list.
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		global_position + Vector3.UP * 0.25, global_position + Vector3.DOWN * 0.45, collision_mask, [get_rid()]
	)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	return hit.get("collider") == _sand_terrain


func _sample_ground_normal(floor_normal: Vector3, sand_floor: bool, sample_pos: Vector3 = Vector3(INF, INF, INF)) -> Vector3:
	if not sand_floor:
		return floor_normal
	var probe_pos: Vector3 = sample_pos if is_finite(sample_pos.x) else global_position
	var radius: float = maxf(_sand_terrain.cell_size * 1.1, 0.55) if _on_mag_curve else 0.55
	var blend: float = 0.78 if _on_mag_curve else 0.55
	var terrain_normal: Vector3 = _sand_terrain.get_smooth_normal_at_world_pos(probe_pos, radius)
	return floor_normal.slerp(terrain_normal, blend).normalized()


func _handle_sand_safety_and_surface_momentum(delta: float) -> bool:
	if _sand_terrain == null or not _sand_terrain.is_within_bounds(global_position):
		return false

	var terrain_y: float = _sand_terrain.get_height_at_world_pos(global_position)
	var surf_vel: Vector3 = _sand_terrain.get_surface_velocity_at_world_pos(global_position)

	if global_position.y < terrain_y - 0.01 or (surf_vel.y > 0.05 and global_position.y < terrain_y + 0.04):
		global_position.y = maxf(global_position.y, terrain_y + 0.02)
		velocity.y = maxf(velocity.y, 0.0)

	# Collapsing loose sand pushes standing entities downslope
	if (surf_vel.x != 0.0 or surf_vel.z != 0.0) and global_position.y <= terrain_y + 0.45:
		velocity.x += surf_vel.x * 3.5 * delta
		velocity.z += surf_vel.z * 3.5 * delta
	return false


func _handle_interaction_and_sculpting(delta: float) -> void:
	_boost_ready_aim = false
	if _sand_terrain == null:
		return
	var primary_pressed: bool = _vector_press_pending
	_vector_press_pending = false
	var primary: bool = Input.is_action_pressed("sculpt_raise")
	var secondary: bool = Input.is_action_pressed("sculpt_demagnetize")
	if not primary:
		_primary_lockout = false
	if not secondary:
		_vacuum_lockout = false
		_cannon_rmb_lockout = false

	if _controls_paused or (require_mouse_capture_for_tools and DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED):
		_end_magnetic_lift()
		_clear_highlight()
		_set_prompt("")
		return

	var origin: Vector3 = camera.global_position
	var forward: Vector3 = -camera.global_basis.z
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		origin, origin + forward * ray_length, collision_mask, [get_rid()]
	)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	var collider: Object = hit.get("collider")
	var hit_pos: Vector3 = hit.get("position", Vector3.ZERO)
	var on_sand: bool = collider == _sand_terrain

	if _sculpt_dragging and (secondary or Input.is_action_just_pressed("sculpt_demagnetize")):
		_cancel_vector_drag()
		_primary_lockout = primary
		_vacuum_lockout = true
		if kinetic_cannon_enabled:
			_reset_cannon()
			_cannon_rmb_lockout = true
		return

	if _sculpt_dragging:
		if not heading_aligned_sculpt and (on_sand or (sculpt_shape == SculptShape.RAMP and _is_sculpt_ledge(collider))):
			_update_sculpt_tip(hit_pos)
		_update_vector_preview()
		if not primary:
			_commit_vector_drag()
		return

	if on_sand and not primary and kinetic_cannon_enabled and ArenaPhysicsConfig.explosion_boost_enabled:
		_boost_ready_aim = _sand_terrain.is_magnet_within_boost_radius(hit_pos, global_position, ArenaPhysicsConfig.explosion_boost_radius)

	if kinetic_cannon_enabled and not _cannon_rmb_lockout:
		if _push_pull == null:
			_push_pull = ArenaPushPull.new()
		var cannon := _push_pull.step(self, _sand_terrain, _sound_manager, delta, secondary, Input.is_action_just_pressed("sculpt_demagnetize"))
		if cannon.consuming_tool:
			_end_magnetic_lift()
			_stop_brush_effects()
			_clear_highlight()
			_set_prompt(cannon.prompt)
			return

	if _handle_magnetic_lift(on_sand, hit_pos, delta):
		_stop_brush_effects()
		return

	if collider is RustyBlock and origin.distance_to(hit_pos) <= interact_length:
		var block: RustyBlock = collider as RustyBlock
		_set_highlighted_block(block)
		if Input.is_action_just_pressed("interact"):
			block.pulverize(_sand_terrain)
			_clear_highlight()
			if _sound_manager != null:
				_sound_manager.play_pulverize()
	else:
		_clear_highlight()
		_set_prompt(LIFT_PROMPT if on_sand and lift_enabled and _sand_terrain.get_height_at_world_pos(hit_pos) > 0.12 else "")

	if not on_sand or not brush_enabled:
		_stop_brush_effects()
		return

	var brush_mode: int = 0
	var indicator_radius: float = brush_radius if legacy_controls else fine_brush_radius
	var shape_allowed: bool = is_sculpt_shape_allowed(sculpt_shape)
	var vacuum_active: bool = not kinetic_cannon_enabled and not legacy_controls and allow_vacuum_input and secondary and not _vacuum_lockout
	if not shape_allowed and not vacuum_active:
		_stop_brush_effects()
		return
	var raising: bool = primary and not _primary_lockout and shape_allowed and (legacy_controls or sculpt_shape == SculptShape.FINE_BRUSH)
	if vacuum_active:
		var vacuum_radius: float = clampf(brush_radius * 0.85, 2.0, 3.8)
		var result: Dictionary = _sand_terrain.apply_vacuum_suction(hit_pos, vacuum_radius, delta, 4.8)
		var nozzle: Vector3 = origin + camera.global_basis * Vector3(0.25, -0.24, -0.45)
		_sand_terrain.update_vacuum_visual(true, hit_pos, nozzle, vacuum_radius)
		indicator_radius = vacuum_radius
		brush_mode = 2
		_emit_demagnetized(hit_pos, result.demagnetized_count)
	else:
		_sand_terrain.update_vacuum_visual(false, Vector3.ZERO, Vector3.ZERO, 0.0)
		if raising:
			brush_mode = 1
			var raise_rate: float = 5.4 if legacy_controls else 4.6
			_sand_terrain.apply_brush_raise(hit_pos, indicator_radius, delta, raise_rate)
			sand_raised.emit(hit_pos)
		elif not kinetic_cannon_enabled and legacy_controls and allow_vacuum_input and secondary:
			brush_mode = 2
			_emit_demagnetized(hit_pos, _sand_terrain.apply_brush_demagnetize(hit_pos, brush_radius))
		elif primary_pressed and shape_allowed and sculpt_shape != SculptShape.FINE_BRUSH and not secondary:
			_begin_vector_drag(hit_pos)
			if not primary:
				_commit_vector_drag()
			return

	_sand_terrain.update_brush_indicator(true, hit_pos, indicator_radius, brush_mode)
	if _sound_manager != null:
		var height_factor: float = clampf(_sand_terrain.get_height_at_world_pos(hit_pos) / 6.0, 0.0, 1.0)
		_sound_manager.set_magnetize_loop(brush_mode == 1, 1.0, height_factor)
		_sound_manager.set_vacuum_loop(vacuum_active)


func _handle_magnetic_lift(on_sand: bool, hit_pos: Vector3, delta: float) -> bool:
	if not lift_enabled or not Input.is_action_pressed("interact"):
		if _is_magnetic_lifting:
			_end_magnetic_lift()
		return false
	if not _is_magnetic_lifting:
		if not on_sand or not Input.is_action_just_pressed("interact") or _sand_terrain.get_height_at_world_pos(hit_pos) <= 0.12:
			return false
		var result: Dictionary = _sand_terrain.begin_magnetic_lift(hit_pos)
		if not result.get("ok", false):
			return false
		_is_magnetic_lifting = true
		_lift_anchor_world = result.get("anchor", hit_pos)
		_lift_last_pitch = _pitch
		_lift_last_y = _lift_anchor_world.y + 0.6

	var drag_dy: float = (_pitch - _lift_last_pitch) * lift_drag_sensitivity
	_lift_last_pitch = _pitch
	_lift_last_y = clampf(_lift_last_y + drag_dy, _lift_anchor_world.y - 2.5, _lift_anchor_world.y + 7.0)
	var moving: bool = absf(drag_dy) > 0.002
	var peak: float = _sand_terrain.get_height_at_world_pos(_lift_anchor_world)
	if moving:
		peak = _sand_terrain.apply_magnetic_lift_step(drag_dy, delta)
		if drag_dy > 0.0:
			sand_lifted.emit(_lift_anchor_world, peak)
	if _sound_manager != null:
		_sound_manager.set_magnetize_loop(moving, clampf(absf(drag_dy) * 12.0, 0.35, 1.0), clampf(peak / 6.0, 0.0, 1.0))
	_sand_terrain.update_lift_visual(true, _lift_anchor_world, _lift_last_y)
	_clear_highlight()
	_set_prompt(LIFT_PROMPT)
	return true


func _begin_vector_drag(hit_pos: Vector3) -> void:
	_stop_brush_effects()
	_sculpt_dragging = true
	_sculpt_anchor = _sand_terrain.clamp_world_pos_to_bounds(hit_pos)
	_sculpt_tip = _sculpt_anchor
	_sculpt_points = PackedVector3Array([_sculpt_tip])
	_sculpt_ledge_y = -INF

	var horiz_vel := Vector3(velocity.x, 0.0, velocity.z)
	if horiz_vel.length_squared() >= 16.0:
		_sculpt_forward = horiz_vel.normalized()
	else:
		var cam_fwd := Vector3(-camera.global_basis.z.x, 0.0, -camera.global_basis.z.z)
		_sculpt_forward = cam_fwd.normalized() if cam_fwd.length_squared() > 0.001 else Vector3.FORWARD
	_sculpt_right = _sculpt_forward.cross(Vector3.UP).normalized()

	# Reset curve factor cleanly so turn direction alone drives outer-side placement.
	_sculpt_wall_curve = 0.0
	_sculpt_ramp_height = RAMP_HEIGHT_DEFAULT
	_sculpt_snapped = false

	# If a tutorial snap guide is active for this tool and the player aimed near it, snap anchor & heading!
	if not _sculpt_snap_guide.is_empty() and int(_sculpt_snap_guide.get("shape", -1)) == sculpt_shape:
		var g_anchor: Vector3 = _sculpt_snap_guide.get("anchor", _sculpt_anchor)
		var snap_r: float = float(_sculpt_snap_guide.get("snap_radius", 12.0))
		if Vector2(_sculpt_anchor.x - g_anchor.x, _sculpt_anchor.z - g_anchor.z).length() <= snap_r:
			_sculpt_anchor = _sand_terrain.clamp_world_pos_to_bounds(g_anchor)
			_sculpt_forward = (_sculpt_snap_guide.get("forward", _sculpt_forward) as Vector3).normalized()
			_sculpt_right = _sculpt_forward.cross(Vector3.UP).normalized()

	_preview_dirty = true
	_sand_terrain.begin_sculpt_preview()
	sculpt_preview_changed.emit(true)
	_update_vector_preview()


func _update_sculpt_tip(target: Vector3) -> void:
	var next: Vector3 = _sand_terrain.clamp_world_pos_to_bounds(target)
	if _sculpt_tip.distance_squared_to(next) <= 0.0064 and not _preview_dirty:
		return
	_sculpt_tip = next
	_sculpt_ledge_y = -INF
	if sculpt_shape == SculptShape.RAMP:
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			next + Vector3.UP * 4.0, next + Vector3.DOWN * 0.15,
			collision_mask, [get_rid(), _sand_terrain.get_rid()]
		)
		var ledge: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
		if not ledge.is_empty() and _is_sculpt_ledge(ledge.collider) and ledge.normal.y >= 0.65:
			_sculpt_ledge_y = ledge.position.y
	else:
		var last: Vector3 = _sculpt_points[-1]
		var step: Vector2 = Vector2(next.x - last.x, next.z - last.z)
		if step.length_squared() >= 0.81 and _sculpt_points.size() < 48:
			_sculpt_points.append(next)
	_preview_dirty = true


func _is_sculpt_ledge(collider: Object) -> bool:
	return collider != _sand_terrain and (collider is StaticBody3D or collider is CSGShape3D)


func _update_vector_preview() -> void:
	if not _preview_dirty:
		return
	_preview_dirty = false
	if heading_aligned_sculpt:
		var now_snapped: bool = false
		var use_curve: float = _sculpt_wall_curve
		var use_height: float = _sculpt_ramp_height
		if not _sculpt_snap_guide.is_empty() and int(_sculpt_snap_guide.get("shape", -1)) == sculpt_shape:
			var g_anchor: Vector3 = _sculpt_snap_guide.get("anchor", Vector3.ZERO)
			var anchor_close: bool = Vector2(_sculpt_anchor.x - g_anchor.x, _sculpt_anchor.z - g_anchor.z).length() <= 2.5
			if anchor_close:
				if sculpt_shape == SculptShape.WALL:
					var target_c: float = float(_sculpt_snap_guide.get("target_curve", 0.0))
					var tol_c: float = float(_sculpt_snap_guide.get("curve_tol", 0.25))
					if absf(_sculpt_wall_curve - target_c) <= tol_c:
						use_curve = target_c
						now_snapped = true
				elif sculpt_shape == SculptShape.RAMP:
					var target_h: float = float(_sculpt_snap_guide.get("target_height", RAMP_HEIGHT_DEFAULT))
					var tol_h: float = float(_sculpt_snap_guide.get("height_tol", 1.8))
					if absf(_sculpt_ramp_height - target_h) <= tol_h:
						use_height = target_h
						now_snapped = true
		if now_snapped != _sculpt_snapped:
			_sculpt_snapped = now_snapped
			sculpt_snap_state_changed.emit(now_snapped)

		if sculpt_shape == SculptShape.WALL:
			var prev_curve: float = _sculpt_wall_curve
			_sculpt_wall_curve = use_curve
			var pts: PackedVector3Array = _build_heading_wall_points()
			_sculpt_wall_curve = prev_curve
			_sculpt_points = pts
			_sculpt_tip = pts[-1] if not pts.is_empty() else _sculpt_anchor
			_sand_terrain.preview_sculpt_wall(pts, sculpt_wall_height, 1.05)
		else:
			use_height = clampf(use_height, RAMP_HEIGHT_MIN, RAMP_HEIGHT_MAX)
			var span: float = compute_heading_ramp_span(use_height)
			var tip: Vector3 = _sand_terrain.clamp_world_pos_to_bounds(_sculpt_anchor + _sculpt_forward * span)
			tip.y = _sand_terrain.get_height_at_world_pos(tip)
			_sculpt_tip = tip
			var base_y: float = _sand_terrain.get_height_at_world_pos(_sculpt_anchor)
			_sand_terrain.preview_sculpt_ramp(_sculpt_anchor, tip, base_y + use_height, sculpt_ramp_half_width)
		return

	if sculpt_shape == SculptShape.WALL:
		var points: PackedVector3Array = _sculpt_points.duplicate()
		if not points[-1].is_equal_approx(_sculpt_tip):
			points.append(_sculpt_tip)
		_sand_terrain.preview_sculpt_wall(points, sculpt_wall_height, 1.0)
	else:
		var anchor: Vector3 = _sculpt_points[0]
		var span: float = Vector2(_sculpt_tip.x - anchor.x, _sculpt_tip.z - anchor.z).length()
		var top: float = _sculpt_ledge_y
		if not is_finite(top):
			top = maxf(_sculpt_tip.y + 0.85, anchor.y + clampf(span * 0.62, 2.0, 8.0))
		_sand_terrain.preview_sculpt_ramp(anchor, _sculpt_tip, top, sculpt_ramp_half_width)


static func compute_heading_ramp_span(rise: float) -> float:
	return lerpf(11.5, 18.0, clampf((rise - RAMP_HEIGHT_MIN) / (RAMP_HEIGHT_MAX - RAMP_HEIGHT_MIN), 0.0, 1.0))


static func compute_heading_wall_lateral_offset(curve: float, wall_height: float, half_thickness: float = 1.05, player_radius: float = 0.38) -> float:
	var clamped_rise: float = clampf(wall_height, 0.8, 15.0)
	var crest_hw: float = maxf(half_thickness * 0.65, 0.55)
	var slope_run: float = maxf(clamped_rise * 0.58, half_thickness * 2.1)
	var outer_hw: float = crest_hw + slope_run
	var tip_outer_hw: float = outer_hw * 0.62
	var full_offset: float = tip_outer_hw + player_radius + 0.12
	var blend: float = clampf(-curve / 0.10, -1.0, 1.0)
	return full_offset * blend


static func build_heading_wall_arc(anchor: Vector3, forward: Vector3, curve: float, total_len: float, wall_height: float, sand_terrain: SandTerrain = null, half_thickness: float = 1.05) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var steps: int = 18
	var safe_len: float = maxf(total_len, 8.0)
	var step_len: float = safe_len / float(steps)
	var total_turn: float = curve * deg_to_rad(110.0)
	var fwd_flat := Vector3(forward.x, 0.0, forward.z).normalized()
	if fwd_flat.length_squared() < 0.0001:
		fwd_flat = Vector3.FORWARD
	var right: Vector3 = fwd_flat.cross(Vector3.UP).normalized()
	var lateral_offset: float = compute_heading_wall_lateral_offset(curve, wall_height, half_thickness)

	var cursor: Vector3 = anchor + right * lateral_offset
	if sand_terrain != null:
		cursor = sand_terrain.clamp_world_pos_to_bounds(cursor)
		cursor.y = sand_terrain.get_height_at_world_pos(cursor)
	pts.append(cursor)

	for i: int in range(1, steps + 1):
		var t: float = (float(i) - 0.5) / float(steps)
		var heading: Vector3 = fwd_flat.rotated(Vector3.UP, -total_turn * t)
		cursor = cursor + heading * step_len
		if sand_terrain != null:
			cursor = sand_terrain.clamp_world_pos_to_bounds(cursor)
			cursor.y = sand_terrain.get_height_at_world_pos(cursor)
		pts.append(cursor)
	return pts


func _build_heading_wall_points() -> PackedVector3Array:
	return build_heading_wall_arc(_sculpt_anchor, _sculpt_forward, _sculpt_wall_curve, sculpt_wall_length, sculpt_wall_height, _sand_terrain, 1.05)


func _commit_vector_drag() -> void:
	var committed_shape: int = sculpt_shape
	var was_snapped: bool = _sculpt_snapped
	if bool(_sculpt_snap_guide.get("require_snap", false)) and not was_snapped:
		_cancel_vector_drag()
		sculpt_committed.emit(committed_shape, false)
		return
	var result: Dictionary = _sand_terrain.commit_sculpt_preview(false)
	_cancel_vector_drag()
	if result.ok:
		sand_raised.emit(_sculpt_tip)
		sculpt_committed.emit(committed_shape, was_snapped)
		if _sound_manager != null:
			_sound_manager.play_deploy()


func cancel_sculpting() -> void:
	_reset_cannon()
	_vector_press_pending = false
	_cancel_vector_drag()
	_stop_brush_effects()
	_primary_lockout = Input.is_action_pressed("sculpt_raise")
	_vacuum_lockout = Input.is_action_pressed("sculpt_demagnetize")


func _cancel_vector_drag() -> void:
	var was_dragging: bool = _sculpt_dragging
	var was_snapped: bool = _sculpt_snapped
	_sculpt_dragging = false
	_sculpt_snapped = false
	_sculpt_points.clear()
	_preview_dirty = false
	if _sand_terrain != null:
		_sand_terrain.clear_sculpt_preview()
	if was_snapped:
		sculpt_snap_state_changed.emit(false)
	if was_dragging:
		sculpt_preview_changed.emit(false)


func _stop_brush_effects() -> void:
	if _sand_terrain != null:
		_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
		_sand_terrain.update_vacuum_visual(false, Vector3.ZERO, Vector3.ZERO, 0.0)
	if _sound_manager != null:
		_sound_manager.set_vacuum_loop(false)
		if not _is_magnetic_lifting:
			_sound_manager.set_magnetize_loop(false)


func _emit_demagnetized(hit_pos: Vector3, count: int) -> void:
	if count <= 0:
		return
	sand_demagnetized.emit(hit_pos)
	if _sound_manager != null and _demag_sfx_cooldown <= 0.0:
		_demag_sfx_cooldown = 0.14
		_sound_manager.play_demagnetize()


func _update_camera_feel(delta: float) -> void:
	var target_eye_y: float = _crouch_head_y if _is_crouching else _base_head_y
	head.position.y = lerpf(head.position.y, target_eye_y, 1.0 - exp(-12.0 * delta))
	var target_fov: float = lerpf(75.0, 94.0, clampf((velocity.length() - 10.0) / 22.0, 0.0, 1.0))
	var launch_fov_bonus: float = 5.5 if not _was_on_floor and _air_origin_kind == "launch" else 0.0
	target_fov += launch_fov_bonus + _cam_kick_fov
	if kinetic_cannon_enabled:
		head.rotation.x = lerpf(head.rotation.x, _pitch + _cam_kick_pitch, 1.0 - exp(-18.0 * delta))
		var recoil_decay := exp(-15.0 * delta)
		_cam_kick_fov *= recoil_decay
		_cam_kick_pitch *= recoil_decay
		_cam_kick_roll *= recoil_decay
	var camera_weight: float = 1.0 - exp(-8.0 * delta)
	camera.fov = lerpf(camera.fov, target_fov, camera_weight)
	camera.rotation.z = lerpf(camera.rotation.z, _carve_roll + _cam_kick_roll, camera_weight)


func _end_magnetic_lift() -> void:
	if _is_magnetic_lifting:
		_is_magnetic_lifting = false
		if _sand_terrain != null:
			_sand_terrain.end_magnetic_lift()


func _set_prompt(prompt_text: String) -> void:
	if _current_prompt == prompt_text:
		return
	_current_prompt = prompt_text
	target_prompt_changed.emit(prompt_text)


func _set_highlighted_block(block: RustyBlock) -> void:
	if _highlighted_block == block:
		return
	_clear_highlight()
	_highlighted_block = block
	_highlighted_block.set_highlighted(true)
	_set_prompt("[E] 纯能粉化：生锈铁箱")


func _clear_highlight() -> void:
	if _highlighted_block != null and is_instance_valid(_highlighted_block):
		_highlighted_block.set_highlighted(false)
	if _highlighted_block != null:
		_highlighted_block = null
		_set_prompt("")


func _setup_slide_sparks() -> void:
	_slide_sparks = CPUParticles3D.new()
	_slide_sparks.name = "SlideSparks"
	_slide_sparks.emitting = false
	_slide_sparks.amount = 24
	_slide_sparks.lifetime = 0.34
	_slide_sparks.position = Vector3(0.0, 0.16, 0.35)
	_slide_sparks.direction = Vector3(0.0, 0.55, 1.0)
	_slide_sparks.spread = 36.0
	_slide_sparks.initial_velocity_min = 3.0
	_slide_sparks.initial_velocity_max = 7.5
	_slide_sparks.gravity = Vector3(0.0, -9.0, 0.0)
	_slide_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var spark_mesh := BoxMesh.new()
	spark_mesh.size = Vector3(0.07, 0.07, 0.24)
	_slide_spark_mat = StandardMaterial3D.new()
	_slide_spark_mat.albedo_color = Color(0.32, 0.94, 1.0)
	_slide_spark_mat.emission_enabled = true
	_slide_spark_mat.emission = Color(0.28, 0.92, 1.0)
	_slide_spark_mat.emission_energy_multiplier = 3.0
	spark_mesh.material = _slide_spark_mat
	_slide_sparks.mesh = spark_mesh
	add_child(_slide_sparks)


func _update_slide_sparks() -> void:
	if _slide_sparks == null:
		return
	var speed: float = velocity.length()
	var active: bool = not _movement_frozen and (_was_on_floor or _on_mag_curve) and (_is_sliding or speed > 13.0) and speed > 7.0
	_slide_sparks.emitting = active
	if not active:
		return
	var is_mag: bool = _on_mag_curve or _surface_kind == "magnetized"
	if is_mag:
		_slide_spark_mat.albedo_color = Color(0.35, 0.96, 1.0)
		_slide_spark_mat.emission = Color(0.25, 0.92, 1.0) if not _on_mag_curve else Color(1.0, 0.85, 0.32)
		_slide_spark_mat.emission_energy_multiplier = 3.6 if _on_mag_curve else 2.6
	else:
		_slide_spark_mat.albedo_color = Color(0.76, 0.36, 0.24)
		_slide_spark_mat.emission = Color(0.55, 0.24, 0.14)
		_slide_spark_mat.emission_energy_multiplier = 0.6


func _shoulder_part(mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, parent: Node3D = null) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if parent == null:
		_shoulder_rig.add_child(mi)
	else:
		parent.add_child(mi)
	return mi


func _build_shoulder_cannon() -> void:
	if not kinetic_cannon_enabled or _shoulder_rig != null:
		return
	_shoulder_rig = Node3D.new()
	_shoulder_rig.name = "ShoulderCannonRig"
	_shoulder_rig.position = Vector3(0.20, 0.66, 0.50)
	_shoulder_rig.rotation = Vector3(-1.30, 0.85, 0.55)
	_shoulder_rig.scale = Vector3.ONE * 0.62
	_shoulder_rig.visible = false
	camera.add_child(_shoulder_rig)

	var dark: StandardMaterial3D = StandardMaterial3D.new()
	dark.albedo_color = Color(0.075, 0.088, 0.11)
	dark.metallic = 0.88
	dark.roughness = 0.28

	var steel: StandardMaterial3D = StandardMaterial3D.new()
	steel.albedo_color = Color(0.215, 0.245, 0.285)
	steel.metallic = 0.94
	steel.roughness = 0.22

	var rubber: StandardMaterial3D = StandardMaterial3D.new()
	rubber.albedo_color = Color(0.035, 0.04, 0.05)
	rubber.roughness = 0.78

	_shoulder_core_mat = StandardMaterial3D.new()
	_shoulder_core_mat.albedo_color = Color(0.30, 0.88, 1.0)
	_shoulder_core_mat.emission_enabled = true
	_shoulder_core_mat.emission = Color(0.30, 0.88, 1.0)
	_shoulder_core_mat.emission_energy_multiplier = 2.2

	# Hydraulic folding mount, anchored off the left edge of the frame.
	var hub_mesh: CylinderMesh = CylinderMesh.new()
	hub_mesh.top_radius = 0.042
	hub_mesh.bottom_radius = 0.042
	hub_mesh.height = 0.06
	hub_mesh.radial_segments = 18
	_shoulder_part(hub_mesh, steel, Vector3(-0.058, -0.052, 0.09), Vector3(0.0, 0.0, 90.0))

	var arm_mesh: BoxMesh = BoxMesh.new()
	arm_mesh.size = Vector3(0.05, 0.048, 0.22)
	_shoulder_part(arm_mesh, dark, Vector3(-0.048, -0.018, 0.015), Vector3(0.0, 14.0, 0.0))

	var brace_mesh: BoxMesh = BoxMesh.new()
	brace_mesh.size = Vector3(0.02, 0.11, 0.05)
	_shoulder_part(brace_mesh, steel, Vector3(-0.082, -0.062, 0.105), Vector3(0.0, 0.0, -20.0))

	var cable_mesh: CylinderMesh = CylinderMesh.new()
	cable_mesh.top_radius = 0.011
	cable_mesh.bottom_radius = 0.011
	cable_mesh.height = 0.14
	cable_mesh.radial_segments = 10
	_shoulder_part(cable_mesh, rubber, Vector3(-0.072, -0.058, 0.135), Vector3(0.0, 0.0, 68.0))

	# Receivers: two stacked plates read as a heavy breech.
	var receiver_mesh: BoxMesh = BoxMesh.new()
	receiver_mesh.size = Vector3(0.155, 0.125, 0.30)
	_shoulder_part(receiver_mesh, dark, Vector3.ZERO)

	var breech_mesh: BoxMesh = BoxMesh.new()
	breech_mesh.size = Vector3(0.125, 0.098, 0.035)
	_shoulder_part(breech_mesh, steel, Vector3(0.0, 0.0, 0.158))

	var rail_mesh: BoxMesh = BoxMesh.new()
	rail_mesh.size = Vector3(0.05, 0.018, 0.33)
	_shoulder_part(rail_mesh, steel, Vector3(0.0, 0.073, -0.012))

	var sight_mesh: BoxMesh = BoxMesh.new()
	sight_mesh.size = Vector3(0.028, 0.026, 0.05)
	_shoulder_part(sight_mesh, dark, Vector3(0.0, 0.094, -0.12))

	for side: float in [-1.0, 1.0]:
		var plate_mesh: BoxMesh = BoxMesh.new()
		plate_mesh.size = Vector3(0.012, 0.085, 0.235)
		_shoulder_part(plate_mesh, steel, Vector3(0.083 * side, 0.0, -0.012))

	var canister_mesh: CylinderMesh = CylinderMesh.new()
	canister_mesh.top_radius = 0.028
	canister_mesh.bottom_radius = 0.028
	canister_mesh.height = 0.13
	canister_mesh.radial_segments = 14
	_shoulder_part(canister_mesh, rubber, Vector3(0.0, -0.079, -0.145), Vector3(90.0, 0.0, 0.0))

	# Barrel shroud with ribs, then the sliding inner barrel that compresses on charge.
	var shroud_mesh: CylinderMesh = CylinderMesh.new()
	shroud_mesh.top_radius = 0.05
	shroud_mesh.bottom_radius = 0.054
	shroud_mesh.height = 0.29
	shroud_mesh.radial_segments = 20
	_shoulder_part(shroud_mesh, dark, Vector3(0.0, 0.006, -0.31), Vector3(90.0, 0.0, 0.0))

	for i: int in range(3):
		var rib_mesh: BoxMesh = BoxMesh.new()
		rib_mesh.size = Vector3(0.112, 0.014, 0.018)
		_shoulder_part(rib_mesh, steel, Vector3(0.0, 0.006, -0.235 - 0.075 * float(i)))

	_shoulder_barrel = Node3D.new()
	_shoulder_barrel.name = "Barrel"
	_shoulder_barrel.position = Vector3(0.0, 0.006, -0.44)
	_shoulder_rig.add_child(_shoulder_barrel)

	var tube_mesh: CylinderMesh = CylinderMesh.new()
	tube_mesh.top_radius = 0.030
	tube_mesh.bottom_radius = 0.032
	tube_mesh.height = 0.22
	tube_mesh.radial_segments = 18
	_shoulder_part(tube_mesh, steel, Vector3.ZERO, Vector3(90.0, 0.0, 0.0), _shoulder_barrel)

	var brake_mesh: CylinderMesh = CylinderMesh.new()
	brake_mesh.top_radius = 0.058
	brake_mesh.bottom_radius = 0.05
	brake_mesh.height = 0.055
	brake_mesh.radial_segments = 18
	_shoulder_part(brake_mesh, dark, Vector3(0.0, 0.0, -0.115), Vector3(90.0, 0.0, 0.0), _shoulder_barrel)

	for vent: float in [-1.0, 1.0]:
		var vent_mesh: BoxMesh = BoxMesh.new()
		vent_mesh.size = Vector3(0.09, 0.012, 0.03)
		_shoulder_part(vent_mesh, steel, Vector3(0.0, 0.032 * vent, -0.118), Vector3.ZERO, _shoulder_barrel)

	# Segmented accelerator coils: low ring count so the spin actually reads.
	for i: int in range(3):
		var pivot: Node3D = Node3D.new()
		pivot.name = "Coil%d" % i
		pivot.position = Vector3(0.0, 0.006, -0.275 - 0.062 * float(i))
		_shoulder_rig.add_child(pivot)
		var torus: TorusMesh = TorusMesh.new()
		torus.inner_radius = 0.052
		torus.outer_radius = 0.063
		torus.rings = 6
		torus.ring_segments = 10
		_shoulder_part(torus, _shoulder_core_mat, Vector3.ZERO, Vector3(90.0, 0.0, 0.0), pivot)
		_shoulder_ring_pivots.append(pivot)

	# Heat fins: open outward as the capacitors fill.
	for side: float in [-1.0, 1.0]:
		for i: int in range(3):
			var fin_mesh: BoxMesh = BoxMesh.new()
			fin_mesh.size = Vector3(0.011, 0.058, 0.095)
			var fin: MeshInstance3D = _shoulder_part(fin_mesh, steel, Vector3(0.09 * side, -0.004, -0.09 - 0.078 * float(i)))
			fin.set_meta("side", side)
			_shoulder_fins.append(fin)

	# Exposed capacitor core behind the side plate.
	var core_mesh: BoxMesh = BoxMesh.new()
	core_mesh.size = Vector3(0.018, 0.052, 0.12)
	_shoulder_part(core_mesh, _shoulder_core_mat, Vector3(0.086, 0.014, -0.03))

	var core_glow_mesh: BoxMesh = BoxMesh.new()
	core_glow_mesh.size = Vector3(0.006, 0.016, 0.09)
	_shoulder_part(core_glow_mesh, _shoulder_core_mat, Vector3(0.095, 0.014, -0.03))


func get_kinetic_meter() -> float:
	return _kinetic_meter


func get_charge_ratio() -> float:
	return _charge_ratio


func is_charging_cannon() -> bool:
	return _is_charging_cannon


func get_effective_charge_duration() -> float:
	var k: float = clampf(_kinetic_meter, 0.0, 1.0)
	return lerpf(ArenaPhysicsConfig.charge_time_max, ArenaPhysicsConfig.charge_time_min, pow(k, 0.85))


func notify_hitmarker(strength: float = 1.0, armored: bool = false, killed: bool = false) -> void:
	hitmarker_triggered.emit(strength, armored, killed)


func get_sound_manager() -> SoundManager:
	return _sound_manager


func get_shoulder_muzzle_world_pos() -> Vector3:
	if _shoulder_barrel != null and is_instance_valid(_shoulder_barrel) and _shoulder_deploy > 0.25:
		return _shoulder_barrel.to_global(Vector3(0.0, 0.0, -0.14))
	return camera.to_global(Vector3(-0.64, -0.13, -0.82))


func is_explosion_boost_aim_ready() -> bool:
	return _boost_ready_aim


func apply_explosion_boost(surface_normal: Vector3, distance: float, _closest_surface_pos: Vector3 = Vector3.INF) -> Dictionary:
	if (not ArenaPhysicsConfig.explosion_boost_enabled
			or distance > maxf(ArenaPhysicsConfig.explosion_boost_radius, 0.01)
			or surface_normal.length_squared() < 0.0001):
		return {"applied": false}

	var n := surface_normal.normalized()
	if _on_mag_curve:
		var contact_h := Vector3(_surface_contact_normal.x, 0.0, _surface_contact_normal.z)
		var n_h := Vector3(n.x, 0.0, n.z)
		if contact_h.length_squared() > 0.01 and n_h.length_squared() > 0.01 and n_h.dot(contact_h) < 0.0:
			n = Vector3(-n.x, n.y, -n.z).normalized()
	var boost_dir := n
	if (ArenaPhysicsConfig.explosion_boost_steer_enabled
			and ArenaPhysicsConfig.explosion_boost_steer_blend > 0.001
			and _last_move_dir.length_squared() > 0.001):
		var steer := _last_move_dir - minf(_last_move_dir.dot(n), 0.0) * n
		if steer.length_squared() > 0.001:
			var blend := clampf(ArenaPhysicsConfig.explosion_boost_steer_blend, 0.0, 0.65)
			boost_dir = n.lerp(steer.normalized(), blend).normalized()

	var effective_boost := maxf(ArenaPhysicsConfig.explosion_boost_strength, 0.0)
	var v_old := velocity
	var v_dot_n := v_old.dot(n)
	var v_new := v_old - 2.0 * minf(v_dot_n, 0.0) * n + effective_boost * boost_dir
	v_new = v_new.limit_length(movement_config.slide_max_speed_safety)
	velocity = v_new

	if ArenaPhysicsConfig.explosion_boost_control_enabled:
		_boost_control_remaining = maxf(_boost_control_remaining, maxf(ArenaPhysicsConfig.explosion_boost_control_duration, 0.0))

	var was_on_mag := _on_mag_curve
	var leaving_surface := was_on_mag or v_new.y > 2.2 or (_was_on_floor and v_new.dot(_smoothed_normal) > 2.2)
	_on_mag_curve = false
	if leaving_surface:
		_was_on_floor = false
		_is_sliding = false
		_was_sliding = false
		_coyote_remaining = 0.0
		_launch_grace_remaining = maxf(_launch_grace_remaining, movement_config.launch_grace_time)
		floor_snap_length = 0.0
		_air_origin_kind = "launch"
		_air_start_pos = global_position
		_air_elapsed = 0.0
		_surface_kind = "air"
	_cam_kick_fov = maxf(_cam_kick_fov, 5.5)

	return {
		"applied": true,
		"normal": n,
		"boost_dir": boost_dir,
		"distance": distance,
		"effective_boost": effective_boost,
		"reflect_weight": 1.0,
		"v_old": v_old,
		"v_new": v_new,
		"leaving_surface": leaving_surface,
		"control_window": _boost_control_remaining,
	}


func trigger_shoulder_recoil(power: float, camera_kick: bool = true) -> void:
	var p: float = clampf(power, 0.0, 1.0)
	_shoulder_recoil = clampf(0.65 + p * 0.65, 0.65, 1.30)
	_shoulder_idle = 0.62
	if not camera_kick:
		return
	_cam_kick_fov = 2.5 + p * 2.5
	_cam_kick_pitch = 0.012 + p * 0.022
	_cam_kick_roll = randf_range(-0.012, 0.012)


func _update_kinetic_meter(delta: float) -> void:
	if not kinetic_cannon_enabled or _controls_paused:
		return
	var horiz: float = Vector2(velocity.x, velocity.z).length()
	var span: float = maxf(ArenaPhysicsConfig.kinetic_max_speed - ArenaPhysicsConfig.kinetic_min_speed, 0.1)
	var raw: float = clampf((horiz - ArenaPhysicsConfig.kinetic_min_speed) / span, 0.0, 1.0)
	if _is_sliding:
		raw = clampf(raw * 1.15 + 0.12, 0.0, 1.0)
	if raw >= _kinetic_meter:
		_kinetic_meter = lerpf(_kinetic_meter, raw, minf(1.0, 10.0 * delta))
	else:
		_kinetic_meter = move_toward(_kinetic_meter, raw, ArenaPhysicsConfig.kinetic_decay_rate * delta)


func _sync_cannon_state() -> void:
	if not kinetic_cannon_enabled or _controls_paused:
		return
	if _push_pull == null:
		_push_pull = ArenaPushPull.new()
	_charge_ratio = _push_pull.charge_ratio
	_is_charging_cannon = _push_pull.is_charging
	_wave_ready = _is_charging_cannon and _charge_ratio >= ArenaPhysicsConfig.shatter_charge_threshold
	_cannon_cooldown_ratio = _push_pull.cooldown_ratio()
	_emit_kinetic_state()


func _emit_kinetic_state() -> void:
	kinetic_state_changed.emit(
		_kinetic_meter, _charge_ratio, _is_charging_cannon, _wave_ready,
		_cannon_cooldown_ratio, get_effective_charge_duration()
	)


func _update_shoulder_cannon(delta: float) -> void:
	if kinetic_cannon_enabled and _shoulder_rig == null:
		_build_shoulder_cannon()
	if _shoulder_rig == null:
		return
	_shoulder_idle = maxf(0.0, _shoulder_idle - delta)
	var armed: bool = kinetic_cannon_enabled
	var wants_deploy: bool = armed and (
		_is_charging_cannon or _charge_ratio > 0.001 or _shoulder_recoil > 0.02 or _shoulder_idle > 0.0
	)
	# Snaps forward fast, folds back to the mount a little slower.
	var deploy_rate: float = 7.5 if wants_deploy else 3.6
	_shoulder_deploy = move_toward(_shoulder_deploy, 1.0 if wants_deploy else 0.0, deploy_rate * delta)
	_shoulder_rig.visible = _shoulder_deploy > 0.004
	if not _shoulder_rig.visible:
		_shoulder_charge_visual = 0.0
		return

	var d: float = _shoulder_deploy
	var e: float = d * d * (3.0 - 2.0 * d)

	_shoulder_charge_visual = lerpf(_shoulder_charge_visual, _charge_ratio, minf(1.0, 14.0 * delta))
	var c: float = _shoulder_charge_visual
	_shoulder_recoil = move_toward(_shoulder_recoil, 0.0, 6.0 * delta)

	var jitter_amp: float = 0.014 * pow(c, 1.5) * e
	var jitter: Vector3 = Vector3(
		randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)
	) * jitter_amp

	# Stowed it parks behind the right shoulder, completely out of frame. Firing
	# swings it around the head in a wide arc and drops it in front of the chest.
	var p_stow: Vector3 = Vector3(0.20, 0.66, 0.50)
	var p_ctrl: Vector3 = Vector3(-0.74, 0.30, 0.16)
	var p_front: Vector3 = Vector3(-0.64, -0.13, -0.50)
	var q0: Vector3 = p_stow.lerp(p_ctrl, e)
	var q1: Vector3 = p_ctrl.lerp(p_front, e)
	var target_pos: Vector3 = q0.lerp(q1, e) + jitter
	target_pos.z += 0.16 * _shoulder_recoil * e
	_shoulder_rig.position = target_pos

	var slide_roll: float = deg_to_rad(-8.0) if _is_sliding else 0.0
	var rot_stow := Vector3(-1.30, 0.85, 0.55)
	var rot_front := Vector3(-0.02, -0.20, 0.05)
	var target_rot: Vector3 = rot_stow.lerp(rot_front, e)
	target_rot.x -= 0.18 * _shoulder_recoil * e
	target_rot.z += slide_roll
	_shoulder_rig.rotation = target_rot

	if _shoulder_barrel != null:
		_shoulder_barrel.position.z = lerpf(_shoulder_barrel.position.z, -0.44 + 0.06 * c, minf(1.0, 16.0 * delta))

	var coil_spin: float = (2.0 + 22.0 * c) * delta
	for pivot: Node3D in _shoulder_ring_pivots:
		if is_instance_valid(pivot):
			pivot.rotate_z(coil_spin)

	for fin: MeshInstance3D in _shoulder_fins:
		if not is_instance_valid(fin):
			continue
		var side: float = float(fin.get_meta("side", 1.0))
		fin.rotation.z = lerpf(fin.rotation.z, side * deg_to_rad(30.0) * c, minf(1.0, 12.0 * delta))

	if _shoulder_core_mat != null:
		var cold: Color = Color(0.30, 0.88, 1.0)
		var hot: Color = Color(1.0, 0.42, 0.10)
		var over: Color = Color(1.0, 0.94, 0.76)
		var col: Color = cold.lerp(hot, clampf(c * 1.35, 0.0, 1.0))
		if c > 0.75:
			col = col.lerp(over, clampf((c - 0.75) / 0.25, 0.0, 1.0))
		_shoulder_core_mat.albedo_color = col
		_shoulder_core_mat.emission = col
		_shoulder_core_mat.emission_energy_multiplier = lerpf(1.7, 7.5, c) + 1.4 * _shoulder_recoil


func _reset_cannon() -> void:
	if not kinetic_cannon_enabled and _push_pull == null:
		return
	if _push_pull != null:
		_push_pull.reset(_sand_terrain, _sound_manager)
	_kinetic_meter = 0.0
	_charge_ratio = 0.0
	_is_charging_cannon = false
	_wave_ready = false
	_cannon_cooldown_ratio = 0.0
	_cannon_rmb_lockout = false
	_shoulder_recoil = 0.0
	_shoulder_idle = 0.0
	_shoulder_deploy = 0.0
	_shoulder_charge_visual = 0.0
	_cam_kick_pitch = 0.0
	_cam_kick_roll = 0.0
	_cam_kick_fov = 0.0
	if _shoulder_rig != null:
		_shoulder_rig.hide()
	_emit_kinetic_state()
