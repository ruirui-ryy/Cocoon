class_name Player
extends CharacterBody3D

const MovementConfigScript = preload("res://scripts/movement/MovementConfig.gd")
const MovementSolverScript = preload("res://scripts/movement/MovementSolver.gd")
const SmartSculpt = preload("res://scripts/sculpt/SmartSculptSolver.gd")
const UserSettings = preload("res://scripts/ui/UserSettings.gd")

# A 14 m run gives roughly 0.6 s on the ramp at 23 m/s.
const SCULPT_RAMP_LENGTH: float = 14.0
const MAX_VERTICAL_WALL_CHARGES: int = 2
const VERTICAL_WALL_RECHARGE_TIME: float = 10.0
const WALL_REVERSAL_MIN_SPEED: float = 6.0
const WALL_REVERSAL_WINDOW: float = 0.42
const WALL_REVERSAL_CLICK_BUFFER: float = 0.12
const WALL_REVERSAL_LIFT: float = 7.5
const SMART_WALL_FALLBACK_DISTANCE: float = 5.0
const RAMP_HEIGHT_MIN: float = 1.6
const RAMP_HEIGHT_MAX: float = 8.5
const RAMP_HEIGHT_DEFAULT: float = 3.2
const RAMP_REVERSE_HEIGHT_MIN: float = 2.0
const RAMP_REVERSE_HEIGHT_MAX: float = 9.5
const RAMP_REVERSE_HALF_WIDTH_BONUS: float = 0.4
const RAMP_MOUSE_SENSITIVITY: float = 0.022

const LIFT_PROMPT := "[按住 E 上下拖动] 磁力拔高 / 压塌摊宽（质量守恒）"

enum SculptShape { WALL, RAMP, FINE_BRUSH, VERTICAL_WALL, SMART }
enum SmartState { IDLE, PENDING, DRAGGING }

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
signal hardened_wall_reflected(contact_pos: Vector3, normal: Vector3, impact_speed: float)
signal sculpt_snap_state_changed(snapped: bool)
signal smart_sculpt_committed(intent: int, adjusted: bool)
signal sculpt_committed(shape: int, snapped: bool)

@export var kinetic_cannon_enabled: bool = false
@export var allow_weapon_fire: bool = true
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
@export var smart_brush_enabled: bool = false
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
var _hardened_bounce_cooldown: float = 0.0
var _surface_contact_normal: Vector3 = Vector3.UP
var _surface_contact_pos: Vector3 = Vector3.ZERO
var _smoothed_normal: Vector3 = Vector3.UP
var _slide_kick_cooldown: float = 0.0
var _slope_deg: float = 0.0
var _surface_kind: String = "air"
var _diag_gravity_accel: float = 0.0
var _diag_mag_rail_accel: float = 0.0
var _diag_friction_decel: float = 0.0
var _diag_drag_decel: float = 0.0
var _last_hardened_bounce_speed: float = 0.0
var _last_hardened_bounce_time: float = 0.0
var _accel_signed: float = 0.0
var _mag_boost_kind: String = ""
var _mag_boost_active: bool = false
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
var _smart_state := SmartState.IDLE
var _smart_accum_px := Vector2.ZERO
var _smart_cross_px: float = 0.0
var _smart_axis_lock := SmartSculpt.SmartAxisLock.NONE
var _smart_switch_cooldown_msec: int = 0
var _smart_intent := SmartSculpt.SmartIntent.LAUNCH_RAMP
var _smart_default_intent := SmartSculpt.SmartIntent.LAUNCH_RAMP
var _smart_height_offset: float = 0.0
var _smart_base_height: float = 0.0
var _smart_wall_curve: float = 0.0
var _smart_last_solution: Dictionary = {}
var _smart_aim_ground := Vector3.INF
var _smart_preview_active := false
var _smart_preview_msec: int = 0

var _sculpt_dragging: bool = false
var _sculpt_points: PackedVector3Array = PackedVector3Array()
var _sculpt_tip: Vector3
var _vertical_wall_charges: int = MAX_VERTICAL_WALL_CHARGES
var _vertical_wall_recharge_remaining: float = 0.0
var _reversal_wall: VerticalMagneticWall
var _reversal_incoming_velocity: Vector3 = Vector3.ZERO
var _reversal_remaining: float = 0.0
var _reversal_fire_buffer: float = 0.0
var _sculpt_anchor: Vector3 = Vector3.ZERO
var _sculpt_forward: Vector3 = Vector3.FORWARD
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
const BuildEventBus = preload("res://scripts/equipment/BuildEventBus.gd")
const BuildEventContext = preload("res://scripts/equipment/BuildEventContext.gd")
var _build_event_bus := BuildEventBus.new()
var _build_speed_tier := ""

const EquipmentLoadout = preload("res://scripts/equipment/EquipmentLoadout.gd")
const WeaponViewmodelRig = preload("res://scripts/equipment/WeaponViewmodelRig.gd")
const EquipmentController = preload("res://scripts/equipment/EquipmentController.gd")

var equipment_loadout := EquipmentLoadout.new()
var _weapon_rig: WeaponViewmodelRig
var _hardening_display_time: float = 0.0
var _hardening_feedback: String = ""
const ResonancePike = preload("res://scripts/equipment/ResonancePike.gd")
var _resonance_pike := ResonancePike.new()
var _repulsor_cooldown := 0.0

var _equipment_controller := EquipmentController.new()
var _aim_hint := {"text": "", "crosshair": "+", "color": Color(0.9, 0.98, 1.0, 0.85)}
var _cam_kick_pitch: float = 0.0
var _cam_kick_roll: float = 0.0
var _cam_kick_fov: float = 0.0
var _boost_control_remaining: float = 0.0
var _boost_ready_aim: bool = false
var _last_move_dir: Vector3 = Vector3.ZERO
var cannon_effects_root: Node3D
var _push_pull: ArenaPushPull
var _weapon_fire_lockout := false


@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D


func _ready() -> void:
	UserSettings.ensure_loaded()
	_spawn_position = global_position
	_spawn_yaw = rotation.y
	head.rotation.x = _pitch
	_base_head_y = head.position.y

	if not sand_terrain_path.is_empty():
		set_sand_terrain(get_node_or_null(sand_terrain_path) as SandTerrain)

	floor_max_angle = deg_to_rad(movement_config.floor_max_angle_deg)
	floor_snap_length = 0.25
	floor_stop_on_slope = false
	floor_constant_speed = false

	set_mouse_captured(true)
	brush_radius_changed.emit(brush_radius)
	_setup_slide_sparks()
	equipment_loadout.loadout_changed.connect(_sync_equipment_brushes)
	equipment_loadout.loadout_changed.connect(_rebuild_build_listeners)
	_rebuild_build_listeners()
	equipment_loadout.active_weapon_changed.connect(_on_active_weapon_changed)
	_sync_equipment_brushes()
	_ensure_weapon_rig()


func set_sand_terrain(terrain: SandTerrain) -> void:
	_sand_terrain = terrain
	if is_instance_valid(terrain):
		terrain.build_player = self


func set_sound_manager(sound_mgr: SoundManager) -> void:
	_sound_manager = sound_mgr


func _input(event: InputEvent) -> void:
	if event.is_action(&"arena_magnetic"):
		_equipment_controller.record_orb_input(event, _can_use_magnetic_orb())


func _unhandled_input(event: InputEvent) -> void:
	if _controls_paused:
		return

	if event.is_action_pressed("ui_cancel"):
		_toggle_mouse_capture()
		return

	if kinetic_cannon_enabled and allow_weapon_fire and not _weapon_fire_lockout \
			and (sculpt_shape == SculptShape.VERTICAL_WALL or _smart_brush_selected()) \
			and (not require_mouse_capture_for_tools or DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED) \
			and event.is_action_pressed(get_weapon_fire_action()) and not event.is_echo():
		_reversal_fire_buffer = WALL_REVERSAL_CLICK_BUFFER

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed \
			and DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED:
		set_mouse_captured(true)
		return

	if event is InputEventMouseMotion and DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		if _handle_smart_mouse_motion(motion.relative) or _handle_sculpt_mouse_motion(motion.relative):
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
	if kinetic_cannon_enabled and event.is_action_released(get_weapon_fire_action()):
		_weapon_fire_lockout = false
	if event.is_action_released(get_sculpt_action()):
		_primary_lockout = false
	elif event.is_action_pressed(get_sculpt_action()) and brush_enabled and not legacy_controls and not _primary_lockout \
			and DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED:
		if _smart_brush_selected() and _sand_terrain != null and _smart_state == SmartState.IDLE:
			_begin_smart_brush()
		_vector_press_pending = true
	if not brush_enabled or DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED:
		return
	if event.is_action_pressed("brush_increase") or event.is_action_pressed("brush_decrease"):
		var step: int = 1 if event.is_action_pressed("brush_increase") else -1
		if legacy_controls:
			_adjust_brush_radius(step * brush_radius_step)
		elif not allowed_sculpt_shapes.is_empty():
			var idx := allowed_sculpt_shapes.find(sculpt_shape)
			for _i in range(allowed_sculpt_shapes.size()):
				idx = 0 if idx < 0 else posmod(idx - step, allowed_sculpt_shapes.size())
				var next_shape := allowed_sculpt_shapes[idx]
				if is_sculpt_shape_allowed(next_shape):
					set_sculpt_shape(next_shape)
					break
		else:
			set_sculpt_shape(posmod(sculpt_shape - step, SculptShape.VERTICAL_WALL))
	elif event is InputEventKey and event.pressed and not event.echo and not legacy_controls:
		var key: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		match key:
			KEY_QUOTELEFT, KEY_0:
				if is_sculpt_shape_allowed(SculptShape.SMART):
					set_sculpt_shape(SculptShape.SMART)
			KEY_1:
				_select_manual_sculpt_shape(SculptShape.WALL)
			KEY_2:
				_select_manual_sculpt_shape(SculptShape.RAMP)
			KEY_3:
				_select_manual_sculpt_shape(SculptShape.VERTICAL_WALL if kinetic_cannon_enabled else SculptShape.FINE_BRUSH)
			KEY_4:
				if kinetic_cannon_enabled:
					select_weapon_by_id(&"kinetic_cannon")


func _select_manual_sculpt_shape(shape: int) -> void:
	if not is_sculpt_shape_allowed(shape):
		return
	if shape == sculpt_shape and is_sculpt_shape_allowed(SculptShape.SMART):
		set_sculpt_shape(SculptShape.SMART)
	else:
		set_sculpt_shape(shape)


func _handle_sculpt_mouse_motion(relative: Vector2) -> bool:
	if not _sculpt_dragging or (sculpt_shape != SculptShape.RAMP and not heading_aligned_sculpt):
		return false
	if sculpt_shape == SculptShape.WALL:
		_sculpt_wall_curve = clampf(_sculpt_wall_curve + relative.x * 0.0052, -1.0, 1.0)
	elif sculpt_shape == SculptShape.RAMP:
		var delta_h := -relative.y * RAMP_MOUSE_SENSITIVITY
		var next_height := _sculpt_ramp_height + delta_h
		if _sculpt_ramp_height > 0.0:
			if next_height < RAMP_HEIGHT_MIN:
				var overflow := next_height - RAMP_HEIGHT_MIN
				_sculpt_ramp_height = clampf(-RAMP_REVERSE_HEIGHT_MIN + overflow, -RAMP_REVERSE_HEIGHT_MAX, -RAMP_REVERSE_HEIGHT_MIN)
			else:
				_sculpt_ramp_height = clampf(next_height, RAMP_HEIGHT_MIN, RAMP_HEIGHT_MAX)
		elif next_height > -RAMP_REVERSE_HEIGHT_MIN:
			var overflow := next_height + RAMP_REVERSE_HEIGHT_MIN
			_sculpt_ramp_height = clampf(RAMP_HEIGHT_MIN + overflow, RAMP_HEIGHT_MIN, RAMP_HEIGHT_MAX)
		else:
			_sculpt_ramp_height = clampf(next_height, -RAMP_REVERSE_HEIGHT_MAX, -RAMP_REVERSE_HEIGHT_MIN)
	_preview_dirty = true
	return true

func _physics_process(delta: float) -> void:
	_hardened_bounce_cooldown = maxf(_hardened_bounce_cooldown - delta, 0.0)
	_tick_vertical_wall_recharge(delta)
	_equipment_controller.tick(delta)
	_resonance_pike.tick(delta)
	_repulsor_cooldown = maxf(0.0, _repulsor_cooldown - delta)
	if _demag_sfx_cooldown > 0.0:
		_demag_sfx_cooldown = maxf(_demag_sfx_cooldown - delta, 0.0)

	_equipment_controller.step_orb_input(self, _sand_terrain, _sound_manager, _can_use_magnetic_orb())
	if not _movement_frozen:
		_handle_movement(delta)
	_update_kinetic_meter(delta)
	_handle_interaction_and_sculpting(delta)
	_equipment_controller.step_magnetic_field(self, _sound_manager, delta)
	_equipment_controller.step_anvil(self, _sand_terrain, _sound_manager, delta,
		kinetic_cannon_enabled and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		and equipment_loadout.throwable_id == &"iron_anvil" and Input.is_action_just_pressed(&"arena_magnetic"))
	_sync_cannon_state()
	_ensure_weapon_rig()
	if _weapon_rig != null:
		_weapon_rig.set_weapon_core(equipment_loadout.get_active_core_id())
		_weapon_rig.recoil_armed = is_instance_valid(_sand_terrain) and (
			_sand_terrain.get_magnet_body_at(global_position, 1.8) != null
			or _sand_terrain.is_magnetized_at_world_pos(global_position))
		var orb_state := _equipment_controller.orb_state
		var flying := orb_state == EquipmentController.OrbState.FLYING
		var show_tether := is_mag_tethering() or flying
		var tether_target := _equipment_controller.anchor_pos if is_mag_tethering() else _equipment_controller.field_center
		var tether_tension := _equipment_controller.tension if is_mag_tethering() else 0.65
		var storm_radius := 1.6 if flying else _equipment_controller.effective_field_radius
		_weapon_rig.update_storm(orb_state != EquipmentController.OrbState.INACTIVE, get_mag_field_center(),
			storm_radius, _equipment_controller.pulled_enemy_positions, delta)
		_weapon_rig.update_anvil(_equipment_controller.is_anvil_flying(),
			_equipment_controller.get_anvil_pos(), _equipment_controller.get_anvil_vel(), delta)
		var reflow_tint := Color(0.95, 0.24, 0.88) if equipment_loadout.transmuter_id == &"repulsor_gun" else Color(1.0, 0.62, 0.16)
		_weapon_rig.update_reflow_charges(_build_event_bus.get_reflow_charges(), reflow_tint)
		_weapon_rig.update_rig(delta, kinetic_cannon_enabled, _is_sliding, _charge_ratio,
			_is_charging_cannon, show_tether, tether_tension)
		_weapon_rig.update_tether(show_tether, tether_target, tether_tension)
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
	if _smart_aim_ground.is_finite():
		_smart_aim_ground += offset
	_smart_preview_msec = 0
	_smart_last_solution.clear()
	global_position += offset
	_air_start_pos += offset
	_surface_contact_pos += offset
	_spawn_position += offset
	if _sculpt_dragging:
		_sculpt_anchor += offset
		_sculpt_tip += offset
		for i: int in range(_sculpt_points.size()):
			_sculpt_points[i] = _sculpt_points[i] + offset
		_preview_dirty = true
	if _is_magnetic_lifting:
		_lift_anchor_world += offset
		_lift_last_y += offset.y


func add_speed_boost(delta_speed: float, fallback_dir: Vector3 = Vector3.ZERO) -> void:
	if delta_speed <= 0.0:
		return
	var max_speed: float = movement_config.slide_max_speed_safety
	if _on_mag_curve and velocity.length() >= 4.0:
		var speed_3d: float = velocity.length()
		velocity = (velocity / speed_3d) * minf(speed_3d + delta_speed, max_speed)
		return

	var horiz_vel := Vector3(velocity.x, 0.0, velocity.z)
	var horiz_speed: float = horiz_vel.length()
	var dir: Vector3
	if horiz_speed >= 4.0:
		dir = horiz_vel / horiz_speed
	elif _last_move_dir.length_squared() > 0.01:
		dir = Vector3(_last_move_dir.x, 0.0, _last_move_dir.z).normalized()
	elif fallback_dir.length_squared() > 0.0001:
		dir = fallback_dir.normalized()
	else:
		# Do not forcibly launch a stationary or lightly-drifting player.
		return

	var new_horiz: Vector3 = horiz_vel + dir * delta_speed
	var horiz_cap: float = sqrt(maxf(max_speed * max_speed - velocity.y * velocity.y, 1.0))
	if new_horiz.length() > horiz_cap:
		new_horiz = new_horiz.normalized() * horiz_cap
	velocity.x = new_horiz.x
	velocity.z = new_horiz.z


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
	_diag_gravity_accel = 0.0
	_diag_mag_rail_accel = 0.0
	_diag_friction_decel = 0.0
	_diag_drag_decel = 0.0
	_mag_boost_kind = ""
	_mag_boost_active = false
	_carve_roll = 0.0
	floor_snap_length = 0.25
	_end_magnetic_lift()
	cancel_sculpting()
	_equipment_controller.clear_all(_sound_manager)


func is_sculpt_shape_allowed(shape: int) -> bool:
	if shape == SculptShape.SMART and not smart_brush_enabled:
		return false
	if shape == SculptShape.VERTICAL_WALL and not kinetic_cannon_enabled:
		return false
	return allowed_sculpt_shapes.is_empty() or shape in allowed_sculpt_shapes


func is_slide_toggled() -> bool:
	return _slide_toggled


func set_slide_toggled(enabled: bool) -> void:
	_slide_toggled = enabled


func trigger_buffered_jump() -> void:
	if allow_jump_input:
		_jump_buffer_remaining = movement_config.jump_buffer_time


func get_movement_telemetry() -> Dictionary:
	var speed_3d := velocity.length()
	return {
		"speed_3d": speed_3d,
		"speed_tier": movement_config.get_speed_tier(speed_3d),
		"force_gravity_accel": _diag_gravity_accel,
		"force_mag_rail_accel": _diag_mag_rail_accel,
		"force_friction_decel": _diag_friction_decel,
		"force_drag_decel": _diag_drag_decel,
		"last_hardened_bounce_speed": _last_hardened_bounce_speed,
		"last_hardened_bounce_time": _last_hardened_bounce_time,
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
		"mag_boost_kind": _mag_boost_kind,
		"mag_boost_active": _mag_boost_active,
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
	if shape < 0 or shape >= SculptShape.size() or shape == sculpt_shape \
			or (shape == SculptShape.SMART and not is_sculpt_shape_allowed(shape)):
		return
	_cancel_smart_brush()
	sculpt_shape = shape
	if _sculpt_dragging:
		if shape in [SculptShape.FINE_BRUSH, SculptShape.VERTICAL_WALL, SculptShape.SMART]:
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
		_equipment_controller.detach(_sound_manager)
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
	if captured:
		_primary_lockout = Input.is_action_pressed(get_sculpt_action())
		if kinetic_cannon_enabled:
			_weapon_fire_lockout = is_weapon_fire_pressed()
	else:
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


func _movement_direction_input() -> Vector2:
	return Input.get_vector("move_left", "move_right", "move_forward", "move_back")


func _movement_jump_pressed() -> bool:
	return Input.is_action_just_pressed("jump")


func _movement_slide_held() -> bool:
	if legacy_controls:
		return Input.is_key_pressed(KEY_CTRL) or Input.is_action_pressed("slide_toggle")
	return Input.is_action_pressed("slide_hold")


func _movement_floor_normal() -> Vector3:
	return get_floor_normal() if is_on_floor() else Vector3.ZERO


func _handle_movement(delta: float) -> void:
	var cfg = movement_config
	floor_max_angle = deg_to_rad(cfg.floor_max_angle_deg)
	_launch_grace_remaining = maxf(_launch_grace_remaining - delta, 0.0)
	var previous_floor_normal := _movement_floor_normal()
	var on_floor_now: bool = _was_on_floor and not previous_floor_normal.is_zero_approx() and _launch_grace_remaining <= 0.0
	var jump_pressed: bool = not _controls_paused and allow_jump_input and _movement_jump_pressed()
	if not allow_jump_input:
		_jump_buffer_remaining = 0.0
	else:
		_jump_buffer_remaining = cfg.jump_buffer_time if jump_pressed else maxf(_jump_buffer_remaining - delta, 0.0)
	_slide_kick_cooldown = maxf(_slide_kick_cooldown - delta, 0.0)
	_just_jumped = false

	var input_dir: Vector2 = Vector2.ZERO if (_controls_paused or not allow_steer_input) else _movement_direction_input()
	if not allow_brake_input:
		input_dir.y = minf(input_dir.y, 0.0)
	var move_dir: Vector3 = (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	_last_move_dir = move_dir
	_boost_control_remaining = maxf(_boost_control_remaining - delta, 0.0)
	var shift_held: bool = not _controls_paused and Input.is_key_pressed(KEY_SHIFT)
	var slide_key_held := _movement_slide_held()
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
	var contact_normal: Vector3 = previous_floor_normal if on_floor_now else _surface_contact_normal
	var sand_floor: bool = on_surface_now and (_surface_kind == "magnetized" or _surface_kind == "loose")
	var on_magnetized: bool = sand_floor and _sand_terrain.is_magnetized_at_world_pos(surface_probe_pos)
	if on_surface_now:
		var sampled: Vector3 = _sample_ground_normal(contact_normal, sand_floor, surface_probe_pos)
		_smoothed_normal = _blend_surface_normals(_smoothed_normal, sampled, 1.0 - exp(-cfg.normal_smooth_rate * delta))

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

	_diag_gravity_accel = 0.0
	_diag_mag_rail_accel = 0.0
	_diag_friction_decel = 0.0
	_diag_drag_decel = 0.0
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
		_diag_gravity_accel = slide.force_gravity_accel
		_diag_mag_rail_accel = slide.force_mag_rail_accel
		_diag_friction_decel = slide.force_friction_decel
		_diag_drag_decel = slide.force_drag_decel
		_mag_boost_kind = str(slide.get("mag_boost_kind", ""))
		_mag_boost_active = bool(slide.get("mag_boost_active", false))
		var right: Vector3 = velocity.normalized().cross(n)
		_carve_roll = -deg_to_rad(4.5) * clampf(steer.dot(right), -1.0, 1.0)
		if _on_mag_curve or _slope_deg > 22.0:
			_carve_roll += clampf(-n.dot(global_basis.x), -1.0, 1.0) * deg_to_rad(cfg.mag_curve_camera_roll_deg)
	elif on_floor_now:
		velocity = MovementSolverScript.step_ground_run(solver_velocity, n, move_dir, slide_held, cfg, delta, run_speed_override)
		_accel_signed = (velocity.length() - tangent_speed) / maxf(delta, 0.0001)
		_mag_boost_kind = ""
		_mag_boost_active = false
	else:
		var original_air_accel: float = cfg.air_accel
		cfg.air_accel *= control_mult
		_diag_gravity_accel = (Vector3.DOWN * cfg.gravity * cfg.air_gravity_scale).dot(velocity.normalized())
		if Vector2(move_dir.x, move_dir.z).is_zero_approx():
			_diag_drag_decel = minf(cfg.air_drag, Vector2(velocity.x, velocity.z).length() / maxf(delta, 0.0001))
		velocity = MovementSolverScript.step_air(velocity, move_dir, cfg, delta, run_speed_override)
		cfg.air_accel = original_air_accel
		_accel_signed = 0.0
		_mag_boost_kind = ""
		_mag_boost_active = false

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
	_apply_magnetic_pull(delta, move_dir)
	var pre_move_velocity: Vector3 = velocity
	if _on_mag_curve and not _just_jumped and not launched:
		floor_snap_length = 0.0
		velocity -= n * (cfg.mag_curve_adhesion * delta)
	move_and_slide()
	_handle_build_contact(pre_move_velocity, slide_held)
	var speed_tier := movement_config.get_speed_tier(velocity.length())
	if speed_tier != _build_speed_tier:
		_build_speed_tier = speed_tier
		var ctx := BuildEventContext.new()
		ctx.player = self
		ctx.sand = _sand_terrain
		ctx.sound = _sound_manager
		ctx.pos = global_position
		ctx.velocity = velocity
		ctx.speed_tier = speed_tier
		_build_event_bus.dispatch(BuildEventBus.HOOK_ON_SPEED_TIER, ctx)
	var reflected := _try_hardened_wall_reflection(pre_move_velocity, cfg)
	var mag_contact: Dictionary = {"active": false}
	if not reflected and not launched and not _just_jumped and _launch_grace_remaining <= 0.0:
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
		if not reflected and not on_surface_now:
			_resolve_surface_landing(pre_move_velocity, new_floor_normal, new_sand_floor, slide_held, new_on_magnetized, cfg)
		elif not reflected and not is_on_wall() and not _just_jumped:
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


func _try_hardened_wall_reflection(pre_move_velocity: Vector3, cfg) -> bool:
	if _sand_terrain == null or _hardened_bounce_cooldown > 0.0:
		return false
	var incoming_direction := pre_move_velocity.normalized()
	var best_impact := 5.0
	var best_pos := Vector3.ZERO
	var best_normal := Vector3.ZERO
	for i in range(get_slide_collision_count()):
		var contact := get_slide_collision(i)
		for j in range(contact.get_collision_count()):
			if contact.get_collider(j) != _sand_terrain:
				continue
			var normal := contact.get_normal(j).normalized()
			var impact := -pre_move_velocity.dot(normal)
			if impact <= best_impact:
				continue
			var pos := contact.get_position(j)
			var wall := _sand_terrain.get_vertical_magnetic_wall(contact.get_collider_shape_index(j))
			if wall == null or not wall.hardened:
				var slope := MovementSolverScript.slope_angle_deg(normal)
				if slope <= cfg.floor_max_angle_deg or not _sand_terrain.is_hardened_at_world_pos(pos, 1.4):
					continue
				var direct_impact := not _on_mag_curve and -incoming_direction.dot(normal) >= 0.45 and impact >= 6.0
				if slope <= cfg.mag_curve_max_angle_deg and not direct_impact:
					continue
			best_impact = impact
			best_pos = pos
			best_normal = normal
	var result := MovementSolverScript.reflect_hardened_wall_velocity(pre_move_velocity, best_normal)
	if not result.reflected:
		return false
	velocity = result.velocity
	_last_hardened_bounce_speed = velocity.length()
	_last_hardened_bounce_time = Time.get_ticks_msec() / 1000.0
	_hardened_bounce_cooldown = 0.12
	_on_mag_curve = false
	if velocity.y > 1.0 or not is_on_floor():
		_launch_grace_remaining = maxf(_launch_grace_remaining, 0.10)
	if _sound_manager != null:
		_sound_manager.play_harden_ricochet()
	hardened_wall_reflected.emit(best_pos, result.normal, result.impact_speed)
	return true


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
	return _blend_surface_normals(floor_normal, terrain_normal, blend)


func _blend_surface_normals(from: Vector3, to: Vector3, weight: float) -> Vector3:
	# Slerp's rotation axis is ill-conditioned for almost parallel normals.
	if absf(from.dot(to)) > 0.9995:
		var normal := from.lerp(to, weight)
		return from if normal.length_squared() < 0.0001 else normal.normalized()
	return from.slerp(to, weight).normalized()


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
	var primary: bool = Input.is_action_pressed(get_sculpt_action())
	var secondary_action := get_weapon_fire_action() if kinetic_cannon_enabled else &"sculpt_demagnetize"
	var secondary := Input.is_action_pressed(secondary_action)
	if not primary:
		_primary_lockout = false
	if not secondary:
		_vacuum_lockout = false
		_weapon_fire_lockout = false

	if _controls_paused or (require_mouse_capture_for_tools and DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED):
		_cancel_smart_brush()
		_equipment_controller.detach(_sound_manager)
		_clear_weapon_aim()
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
	var fire_pressed := Input.is_action_just_pressed(secondary_action)
	if brush_enabled and sculpt_shape == SculptShape.VERTICAL_WALL and is_sculpt_shape_allowed(sculpt_shape) \
			and on_sand and not _sculpt_dragging and not primary and not primary_pressed \
			and not secondary and not fire_pressed and not _is_magnetic_lifting and not Input.is_action_pressed("interact"):
		_update_vertical_wall_preview(hit_pos)
	elif _smart_state != SmartState.PENDING:
		_sand_terrain.clear_vertical_wall_preview()
	if kinetic_cannon_enabled:
		_handle_quick_weapons(delta, secondary)
		_reversal_remaining = maxf(_reversal_remaining - delta, 0.0)
		_reversal_fire_buffer = maxf(_reversal_fire_buffer - delta, 0.0)
		if primary_pressed and brush_enabled and sculpt_shape == SculptShape.VERTICAL_WALL and is_sculpt_shape_allowed(sculpt_shape):
			_place_vertical_wall(hit_pos if on_sand else Vector3.INF)
		if equipment_loadout.primary_id == &"kinetic_cannon" and _reversal_fire_buffer > 0.0 and _can_reverse_off_wall():
			_cancel_smart_brush()
			_fire_wall_reversal(secondary)
			return

	if _smart_brush_selected() and brush_enabled:
		var smart_cancel_pressed: bool = fire_pressed if kinetic_cannon_enabled else Input.is_action_just_pressed("sculpt_demagnetize")
		if _smart_state == SmartState.IDLE and primary_pressed and not _primary_lockout and not secondary:
			_begin_smart_brush()
		if _smart_state != SmartState.IDLE:
			if smart_cancel_pressed:
				_cancel_smart_brush()
				_primary_lockout = primary
				_vacuum_lockout = true
				_weapon_fire_lockout = true
				return
			_smart_aim_ground = hit_pos if on_sand else Vector3.INF
			_step_smart_brush(primary)
			return
	elif _smart_state != SmartState.IDLE:
		_cancel_smart_brush()

	if _sculpt_dragging and (secondary or Input.is_action_just_pressed(secondary_action)):
		_cancel_vector_drag()
		_primary_lockout = primary
		_vacuum_lockout = true
		if kinetic_cannon_enabled:
			_weapon_fire_lockout = true
		return

	if _sculpt_dragging:
		if not heading_aligned_sculpt and sculpt_shape == SculptShape.WALL and on_sand:
			_update_sculpt_tip(hit_pos)
		_update_vector_preview()
		if not primary:
			_commit_vector_drag()
		return

	if kinetic_cannon_enabled:
		_update_weapon_aim(hit_pos if on_sand else Vector3.INF, primary)
		if allow_weapon_fire and not _weapon_fire_lockout and equipment_loadout.primary_id == &"resonance_pike":
			if fire_pressed:
				_resonance_pike.fire(self, _sand_terrain, _sound_manager)
				return
		elif allow_weapon_fire and not _weapon_fire_lockout:
			if _push_pull == null:
				_push_pull = ArenaPushPull.new()
			var shot := _push_pull.step(self, _sand_terrain, _sound_manager, delta, secondary, fire_pressed)
			if shot.consuming_tool:
				_sand_terrain.clear_vertical_wall_preview()
				_end_magnetic_lift()
				_stop_brush_effects()
				_clear_highlight()
				_set_prompt(shot.prompt)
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
		elif primary_pressed and shape_allowed and sculpt_shape in [SculptShape.WALL, SculptShape.RAMP] and not secondary:
			_begin_vector_drag(hit_pos)
			if not primary:
				_commit_vector_drag()
			return

	if sculpt_shape == SculptShape.VERTICAL_WALL:
		indicator_radius = VerticalMagneticWall.SIZE.x * 0.5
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


func get_vertical_wall_charges() -> int:
	return _vertical_wall_charges


func get_vertical_wall_recharge_remaining() -> float:
	return _vertical_wall_recharge_remaining


func reset_vertical_wall_charges() -> void:
	_vertical_wall_charges = MAX_VERTICAL_WALL_CHARGES
	_vertical_wall_recharge_remaining = 0.0
	_equipment_controller.clear_all(_sound_manager)


func _tick_vertical_wall_recharge(delta: float) -> void:
	if _controls_paused or _vertical_wall_charges >= MAX_VERTICAL_WALL_CHARGES:
		return
	_vertical_wall_recharge_remaining -= delta
	while _vertical_wall_recharge_remaining <= 0.0 and _vertical_wall_charges < MAX_VERTICAL_WALL_CHARGES:
		_vertical_wall_charges += 1
		_vertical_wall_recharge_remaining += VERTICAL_WALL_RECHARGE_TIME
	if _vertical_wall_charges == MAX_VERTICAL_WALL_CHARGES:
		_vertical_wall_recharge_remaining = 0.0


func _compute_vertical_wall_placement(aimed_ground: Vector3, smart_tap: bool = false) -> Dictionary:
	var incoming := Vector3(velocity.x, 0.0, velocity.z)
	var moving_fast := incoming.length_squared() >= WALL_REVERSAL_MIN_SPEED * WALL_REVERSAL_MIN_SPEED
	var forward := _sculpt_view_forward()
	var center := aimed_ground
	if moving_fast:
		forward = incoming.normalized()
	if moving_fast or (smart_tap and not center.is_finite()):
		var lead := clampf(incoming.length() * 0.20, 3.8, 7.2) if moving_fast else SMART_WALL_FALLBACK_DISTANCE
		center = _sand_terrain.clamp_world_pos_to_bounds(global_position + forward * lead, 3.2)
		center.y = _sand_terrain.get_height_at_world_pos(center)
	var offset := Vector2(center.x - global_position.x, center.z - global_position.z)
	var valid := center.is_finite() and offset.length_squared() >= 1.5 * 1.5 \
		and (not moving_fast or Vector3(offset.x, 0.0, offset.y).dot(forward) >= 1.5)
	return {"valid": valid, "center": center, "direction": forward.cross(Vector3.UP),
		"forward": forward, "incoming": incoming, "moving_fast": moving_fast}


func _place_vertical_wall(aimed_ground: Vector3, smart_tap: bool = false) -> bool:
	if _vertical_wall_charges == 0:
		_set_prompt("磁墙充能中")
		return false
	var placement := _compute_vertical_wall_placement(aimed_ground, smart_tap)
	if not placement.valid:
		return false
	var wall := _sand_terrain.place_vertical_magnetic_wall(placement.center, placement.direction)
	if wall == null:
		return false
	if _vertical_wall_charges == MAX_VERTICAL_WALL_CHARGES:
		_vertical_wall_recharge_remaining = VERTICAL_WALL_RECHARGE_TIME
	_vertical_wall_charges -= 1
	if placement.moving_fast and kinetic_cannon_enabled:
		_reversal_wall = wall
		_reversal_incoming_velocity = placement.incoming
		_reversal_remaining = WALL_REVERSAL_WINDOW
	sand_raised.emit(placement.center)
	sculpt_committed.emit(SculptShape.VERTICAL_WALL, false)
	if _sound_manager != null:
		_sound_manager.play_deploy()
	return true


func _update_vertical_wall_preview(aimed_ground: Vector3, smart_tap: bool = false) -> bool:
	var placement := _compute_vertical_wall_placement(aimed_ground, smart_tap)
	var direction: Vector3 = placement.direction
	var valid: bool = placement.valid and _sand_terrain.is_within_bounds(placement.center) and direction.length_squared() >= 0.001
	var tint := Color(0.32, 0.94, 1.0) if _vertical_wall_charges > 0 else Color(0.75, 0.40, 0.24)
	_sand_terrain.update_vertical_wall_preview(valid, placement.center, direction, tint)
	return valid and _sand_terrain.render_terrain


func _can_reverse_off_wall() -> bool:
	if not ArenaPhysicsConfig.explosion_boost_enabled or _reversal_remaining <= 0.0 \
			or not is_instance_valid(_reversal_wall) or _reversal_wall.is_queued_for_deletion() or _reversal_wall.hardened:
		return false
	var chest := global_position + Vector3.UP * 0.8
	var reach := _effective_boost_radius()
	return _reversal_wall.closest_point(chest).distance_squared_to(chest) <= reach * reach


func _fire_wall_reversal(trigger_held: bool) -> void:
	if _push_pull == null:
		_push_pull = ArenaPushPull.new()
	_push_pull.cancel_charge(_sound_manager)
	var shot := _push_pull.fire_blast(self, _sand_terrain, _sound_manager,
		ArenaPhysicsConfig.shatter_charge_threshold, _reversal_wall, _reversal_incoming_velocity)
	_reversal_wall = null
	_reversal_remaining = 0.0
	_reversal_fire_buffer = 0.0
	_weapon_fire_lockout = trigger_held
	_stop_brush_effects()
	_clear_highlight()
	_set_prompt(shot.prompt)


func _sculpt_view_forward() -> Vector3:
	var cam_fwd := Vector3(-camera.global_basis.z.x, 0.0, -camera.global_basis.z.z)
	return cam_fwd.normalized() if cam_fwd.length_squared() > 0.001 else -global_basis.z


func _smart_brush_selected() -> bool:
	return sculpt_shape == SculptShape.SMART and is_sculpt_shape_allowed(SculptShape.SMART)


func _get_smart_default_intent() -> SmartSculpt.SmartIntent:
	if _sand_terrain != null and not is_on_floor() and not _on_mag_curve:
		var clearance := global_position.y - _sand_terrain.get_height_at_world_pos(global_position)
		if SmartSculpt.should_use_catch_ramp(is_on_floor(), _on_mag_curve, is_mag_tethering(),
				_coyote_remaining, _air_elapsed, clearance, velocity.y):
			return SmartSculpt.SmartIntent.CATCH_RAMP
	return SmartSculpt.SmartIntent.LAUNCH_RAMP


func _begin_smart_brush() -> void:
	_sand_terrain.clear_vertical_wall_preview()
	_end_magnetic_lift()
	if _push_pull != null:
		_push_pull.cancel_charge(_sound_manager)
	_stop_brush_effects()
	_clear_weapon_aim()
	_smart_state = SmartState.PENDING
	_smart_default_intent = _get_smart_default_intent()
	_smart_intent = _smart_default_intent


func _step_smart_brush(held: bool) -> void:
	if _smart_state == SmartState.PENDING:
		if held:
			if _update_vertical_wall_preview(_smart_aim_ground, true) and not _smart_preview_active:
				_smart_preview_active = true
				sculpt_preview_changed.emit(true)
		else:
			var aim := _smart_aim_ground
			_cancel_smart_brush()
			if _place_vertical_wall(aim, true):
				smart_sculpt_committed.emit(SmartSculpt.SmartIntent.VERTICAL_WALL, false)
		return
	if held:
		_update_smart_preview()
	else:
		_commit_smart_brush()


func _handle_smart_mouse_motion(relative: Vector2) -> bool:
	if _smart_state == SmartState.IDLE or not _smart_brush_selected():
		return false
	if _smart_state == SmartState.PENDING:
		_smart_accum_px += relative
		if _smart_accum_px.length() < SmartSculpt.DEADZONE_PX:
			return true
		_sand_terrain.clear_vertical_wall_preview()
		_smart_state = SmartState.DRAGGING
		if not _smart_preview_active:
			_smart_preview_active = true
			sculpt_preview_changed.emit(true)
		relative = _smart_accum_px
		_smart_accum_px = Vector2.ZERO
	var now := Time.get_ticks_msec()
	if _smart_axis_lock == SmartSculpt.SmartAxisLock.NONE:
		_smart_accum_px += relative
		if _smart_accum_px.length() < SmartSculpt.DEADZONE_PX:
			return true
		relative = _smart_accum_px
		_smart_accum_px = Vector2.ZERO
		var horizontal := absf(relative.x) > absf(relative.y) * SmartSculpt.AXIS_RATIO
		_smart_axis_lock = SmartSculpt.SmartAxisLock.HORIZONTAL_ARC if horizontal else SmartSculpt.SmartAxisLock.VERTICAL_RAMP
		_smart_switch_cooldown_msec = now + SmartSculpt.SWITCH_COOLDOWN_MS

	var arc := _smart_axis_lock == SmartSculpt.SmartAxisLock.HORIZONTAL_ARC
	var cross_motion := relative.y if arc else relative.x
	var along_motion := relative.x if arc else relative.y
	if absf(cross_motion) > absf(along_motion) * SmartSculpt.SWITCH_RATIO:
		_smart_cross_px += cross_motion
	else:
		_smart_cross_px = move_toward(_smart_cross_px, 0.0, absf(along_motion))
	var steep_arc := arc and absf(_smart_wall_curve) >= 0.45
	var switch_px := SmartSculpt.SWITCH_FORCE_PX if steep_arc else SmartSculpt.SWITCH_PX
	if absf(_smart_cross_px) >= switch_px and now >= _smart_switch_cooldown_msec:
		_smart_axis_lock = SmartSculpt.SmartAxisLock.VERTICAL_RAMP if arc else SmartSculpt.SmartAxisLock.HORIZONTAL_ARC
		var crossing := _smart_cross_px
		_smart_cross_px = 0.0
		_smart_switch_cooldown_msec = now + SmartSculpt.SWITCH_COOLDOWN_MS
		arc = not arc
		along_motion = crossing

	if arc:
		var curve_max := float(_smart_last_solution.get("curve_max", 1.0))
		_smart_wall_curve = clampf(_smart_wall_curve + along_motion * SmartSculpt.WALL_DX_SENSITIVITY, -curve_max, curve_max)
	else:
		_smart_height_offset = clampf(_smart_height_offset - along_motion * RAMP_MOUSE_SENSITIVITY,
			-RAMP_REVERSE_HEIGHT_MAX - RAMP_HEIGHT_MAX, RAMP_HEIGHT_MAX + RAMP_REVERSE_HEIGHT_MAX)
	return true


func _solve_smart_brush(strafe: float) -> Dictionary:
	var p0 := global_position
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	var speed := horizontal.length()
	var view_fwd := _sculpt_view_forward()
	var fwd := horizontal / speed if speed >= SmartSculpt.CATCH_MIN_HORIZ_SPEED else view_fwd
	var gravity: float = movement_config.gravity * movement_config.air_gravity_scale
	if _smart_axis_lock == SmartSculpt.SmartAxisLock.HORIZONTAL_ARC:
		_smart_intent = SmartSculpt.SmartIntent.ARC_WALL
		var wall := SmartSculpt.compute_adaptive_wall_params(p0, speed, fwd, _smart_wall_curve,
			strafe, sculpt_wall_height, _sand_terrain, 1.05, _smart_aim_ground)
		_smart_wall_curve = clampf(_smart_wall_curve, -wall.curve_max, wall.curve_max)
		return wall

	var defaults_to_catch := _smart_default_intent == SmartSculpt.SmartIntent.CATCH_RAMP
	if is_zero_approx(_smart_base_height):
		if defaults_to_catch:
			var automatic := SmartSculpt.compute_catch_ramp(p0, velocity, gravity, view_fwd, _sand_terrain,
				sculpt_ramp_half_width, SCULPT_RAMP_LENGTH, RAMP_REVERSE_HEIGHT_MIN, RAMP_REVERSE_HEIGHT_MAX)
			_smart_base_height = -maxf(float(automatic.get("catch_height", RAMP_REVERSE_HEIGHT_MIN)), RAMP_REVERSE_HEIGHT_MIN)
			if is_zero_approx(_smart_height_offset):
				return automatic
		else:
			_smart_base_height = maxf(SmartSculpt.launch_auto_height(speed, _pitch, RAMP_HEIGHT_MIN), RAMP_HEIGHT_MIN)
	var requested_height := _smart_base_height + _smart_height_offset
	if requested_height < 0.0:
		_smart_intent = SmartSculpt.SmartIntent.CATCH_RAMP
		if defaults_to_catch:
			return SmartSculpt.compute_catch_ramp(p0, velocity, gravity, view_fwd, _sand_terrain,
				sculpt_ramp_half_width, SCULPT_RAMP_LENGTH, RAMP_REVERSE_HEIGHT_MIN, RAMP_REVERSE_HEIGHT_MAX,
				-_smart_height_offset)
		return SmartSculpt.compute_manual_reverse_ramp(p0, fwd, -requested_height, _sand_terrain,
			sculpt_ramp_half_width + RAMP_REVERSE_HALF_WIDTH_BONUS, SCULPT_RAMP_LENGTH,
			RAMP_REVERSE_HEIGHT_MIN, RAMP_REVERSE_HEIGHT_MAX, _smart_aim_ground)

	_smart_intent = SmartSculpt.SmartIntent.LAUNCH_RAMP
	var offset := _smart_height_offset
	if defaults_to_catch:
		offset = requested_height - SmartSculpt.launch_auto_height(speed, _pitch, RAMP_HEIGHT_MIN)
	return SmartSculpt.compute_launch_ramp(p0, speed, fwd, _pitch, offset, _sand_terrain,
		sculpt_ramp_half_width, SCULPT_RAMP_LENGTH, RAMP_HEIGHT_MIN, RAMP_HEIGHT_MAX, _smart_aim_ground)


func _update_smart_preview(releasing: bool = false) -> Dictionary:
	var now := Time.get_ticks_msec()
	if not releasing and not _smart_last_solution.is_empty() and now - _smart_preview_msec < 50:
		return _smart_last_solution
	var solution := _solve_smart_brush(Input.get_axis("move_left", "move_right"))
	solution["intent"] = _smart_intent
	_smart_preview_msec = now
	if not _smart_preview_moved(solution):
		if _smart_state == SmartState.DRAGGING and _smart_last_solution.cell_count > 0:
			_sand_terrain.update_sculpt_trajectory(solution.get("trajectory", PackedVector3Array()), _smart_intent_color(_smart_intent))
		solution["cell_count"] = _smart_last_solution.cell_count
		return solution

	var preview := _preview_smart_solution(solution)
	solution["cell_count"] = preview.get("cell_count", 0)
	_smart_last_solution = solution
	if _smart_state == SmartState.DRAGGING and solution.cell_count > 0:
		var color := _smart_intent_color(_smart_intent)
		_sand_terrain.set_sculpt_preview_tint(color)
		_sand_terrain.update_sculpt_trajectory(solution.trajectory, color)
	elif solution.cell_count == 0:
		_sand_terrain.clear_sculpt_trajectory()
	return solution


func _preview_smart_solution(solution: Dictionary) -> Dictionary:
	if not solution.get("valid", false) or solution.get("blocked_by_hardened", false):
		_sand_terrain.clear_sculpt_preview()
		return {}
	match _smart_intent:
		SmartSculpt.SmartIntent.ARC_WALL:
			return _sand_terrain.preview_sculpt_wall(solution.points, sculpt_wall_height, 1.05)
		SmartSculpt.SmartIntent.CATCH_RAMP:
			return _sand_terrain.preview_sculpt_ramp(solution.tip, solution.start, solution.target_top_y, solution.half_width)
	return _sand_terrain.preview_sculpt_ramp(solution.start, solution.tip, solution.target_top_y, solution.half_width)


func _smart_preview_moved(solution: Dictionary) -> bool:
	var last := _smart_last_solution
	if last.is_empty() or solution.intent != last.intent or solution.valid != last.valid \
			or solution.get("blocked_by_hardened", false) != last.get("blocked_by_hardened", false):
		return true
	if not solution.valid or solution.get("blocked_by_hardened", false):
		return false
	if solution.intent == SmartSculpt.SmartIntent.ARC_WALL:
		var points: PackedVector3Array = solution.points
		var previous: PackedVector3Array = last.points
		return points[0].distance_squared_to(previous[0]) > 0.09 \
			or points[-1].distance_squared_to(previous[-1]) > 0.09 or absf(solution.curve - last.curve) > 0.015
	return solution.start.distance_squared_to(last.start) > 0.09 or solution.tip.distance_squared_to(last.tip) > 0.09 \
		or absf(solution.target_top_y - last.target_top_y) > 0.08 or absf(solution.half_width - last.half_width) > 0.08


func _commit_smart_brush() -> void:
	var solution := _update_smart_preview(true)
	var intent: int = solution.intent
	var adjusted := _smart_axis_lock != SmartSculpt.SmartAxisLock.NONE
	var points: PackedVector3Array = solution.get("points", PackedVector3Array())
	var tip: Vector3 = solution.get("tip", points[-1] if not points.is_empty() else global_position)
	var result := _sand_terrain.commit_sculpt_preview(solution.get("immediate", false))
	_cancel_smart_brush()
	if result.cell_count == 0:
		target_prompt_changed.emit("钢化区域无法塑形")
		return
	sand_raised.emit(tip)
	sculpt_committed.emit(SculptShape.SMART, false)
	smart_sculpt_committed.emit(intent, adjusted)


func _cancel_smart_brush() -> void:
	if _sand_terrain != null:
		if _smart_state == SmartState.DRAGGING:
			_sand_terrain.clear_sculpt_preview()
		else:
			_sand_terrain.clear_vertical_wall_preview()
	_smart_state = SmartState.IDLE
	_smart_accum_px = Vector2.ZERO
	_smart_cross_px = 0.0
	_smart_axis_lock = SmartSculpt.SmartAxisLock.NONE
	_smart_switch_cooldown_msec = 0
	_smart_intent = SmartSculpt.SmartIntent.LAUNCH_RAMP
	_smart_default_intent = SmartSculpt.SmartIntent.LAUNCH_RAMP
	_smart_height_offset = 0.0
	_smart_base_height = 0.0
	_smart_wall_curve = 0.0
	_smart_last_solution.clear()
	_smart_aim_ground = Vector3.INF
	_smart_preview_msec = 0
	if _smart_preview_active:
		_smart_preview_active = false
		sculpt_preview_changed.emit(false)


func _smart_intent_color(intent: int) -> Color:
	match intent:
		SmartSculpt.SmartIntent.CATCH_RAMP:
			return Color(1.0, 0.70, 0.32)
		SmartSculpt.SmartIntent.ARC_WALL:
			return Color(0.65, 0.53, 1.0)
	return Color(0.32, 0.94, 1.0)


func get_smart_brush_hud_state() -> Dictionary:
	var active := _smart_brush_selected()
	var dragging := active and _smart_state == SmartState.DRAGGING
	var intent := _smart_intent if dragging else SmartSculpt.SmartIntent.VERTICAL_WALL
	var pending := active and _smart_state == SmartState.PENDING
	var ready_text := "点按放磁墙"
	if pending:
		ready_text = "垂直磁墙" if _vertical_wall_charges > 0 else "磁墙充能中"
	var label := ready_text
	var icon := "▥"
	var sol := _smart_last_solution
	match intent:
		SmartSculpt.SmartIntent.ARC_WALL:
			var right := float(sol.get("curve", _smart_wall_curve)) >= 0.0
			icon = "↷" if right else "↶"
			label = "右弯磁弧" if right else "左弯磁弧"
		SmartSculpt.SmartIntent.CATCH_RAMP:
			icon = "↘"
			label = "反坡接落"
			if dragging and sol.has("catch_height"):
				var height: float = sol.catch_height
				label += " · %.1fm (%.0f°)" % [height, rad_to_deg(atan(height * SmartSculpt.CATCH_S_SLOPE_COEFF))]
		SmartSculpt.SmartIntent.LAUNCH_RAMP:
			icon = "↗"
			label = "正坡起跳"
			if dragging and sol.has("height"):
				var height: float = sol.height
				label = "正坡起跳 · %.1fm (%.0f°)" % [height, rad_to_deg(atan2(height, SCULPT_RAMP_LENGTH))]
	return {"active": active, "dragging": dragging, "intent": intent, "label": label,
		"icon": icon, "color": _smart_intent_color(intent), "ready_text": ready_text}




func _begin_vector_drag(hit_pos: Vector3) -> void:
	_stop_brush_effects()
	_sculpt_dragging = true
	_sculpt_anchor = _sand_terrain.clamp_world_pos_to_bounds(hit_pos)
	_sculpt_tip = _sculpt_anchor
	_sculpt_points = PackedVector3Array([_sculpt_tip])

	var horiz_vel := Vector3(velocity.x, 0.0, velocity.z)
	if horiz_vel.length_squared() >= 16.0:
		_sculpt_forward = horiz_vel.normalized()
	else:
		_sculpt_forward = _sculpt_view_forward()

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

	_preview_dirty = true
	_sand_terrain.begin_sculpt_preview()
	sculpt_preview_changed.emit(true)
	_update_vector_preview()


func _update_sculpt_tip(target: Vector3) -> void:
	var next: Vector3 = _sand_terrain.clamp_world_pos_to_bounds(target)
	if _sculpt_tip.distance_squared_to(next) <= 0.0064 and not _preview_dirty:
		return
	_sculpt_tip = next

	var last: Vector3 = _sculpt_points[-1]
	var step := Vector2(next.x - last.x, next.z - last.z)
	if step.length_squared() >= 0.81 and _sculpt_points.size() < 48:
		_sculpt_points.append(next)
	_preview_dirty = true


func is_sculpting_ramp_preview() -> bool:
	return _sculpt_dragging and sculpt_shape == SculptShape.RAMP


func is_sculpting_reverse_ramp() -> bool:
	return is_sculpting_ramp_preview() and _sculpt_ramp_height < 0.0


func get_sculpt_ramp_height() -> float:
	return _sculpt_ramp_height


func get_sculpt_ramp_slope_deg() -> float:
	return rad_to_deg(atan2(absf(_sculpt_ramp_height), SCULPT_RAMP_LENGTH))


func _update_vector_preview() -> void:
	if not _preview_dirty:
		return
	_preview_dirty = false
	if heading_aligned_sculpt or sculpt_shape == SculptShape.RAMP:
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
					if _sculpt_ramp_height > 0.0 and target_h > 0.0 and absf(_sculpt_ramp_height - target_h) <= tol_h:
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
			var is_reverse := use_height < 0.0
			var half_w := sculpt_ramp_half_width + (RAMP_REVERSE_HALF_WIDTH_BONUS if is_reverse else 0.0)
			var margin := half_w + 1.1
			var start := _sand_terrain.clamp_world_pos_to_bounds(_sculpt_anchor, margin)
			var run := _sculpt_forward * SCULPT_RAMP_LENGTH
			var tip := _sand_terrain.clamp_world_pos_to_bounds(start + run, margin)
			# Shift the whole ramp at the boundary to keep its run and heading.
			start = tip - run
			tip.y = _sand_terrain.get_height_at_world_pos(tip)
			_sculpt_tip = tip
			if is_reverse:
				var catch_height := clampf(-use_height, RAMP_REVERSE_HEIGHT_MIN, RAMP_REVERSE_HEIGHT_MAX)
				var base_y := maxf(_sand_terrain.get_height_at_world_pos(start), tip.y)
				_sand_terrain.preview_sculpt_ramp(tip, start, base_y + catch_height, half_w)
			else:
				use_height = clampf(use_height, RAMP_HEIGHT_MIN, RAMP_HEIGHT_MAX)
				var base_y := _sand_terrain.get_height_at_world_pos(start)
				_sand_terrain.preview_sculpt_ramp(start, tip, base_y + use_height, half_w)
		return

	var points: PackedVector3Array = _sculpt_points.duplicate()
	if not points[-1].is_equal_approx(_sculpt_tip):
		points.append(_sculpt_tip)
	_sand_terrain.preview_sculpt_wall(points, sculpt_wall_height, 1.0)


static func compute_heading_wall_lateral_offset(curve: float, wall_height: float, half_thickness: float = 1.05, player_radius: float = 0.38) -> float:
	return SmartSculpt.compute_heading_wall_lateral_offset(curve, wall_height, half_thickness, player_radius)


static func build_heading_wall_arc(anchor: Vector3, forward: Vector3, curve: float, total_len: float, wall_height: float, sand_terrain: SandTerrain = null, half_thickness: float = 1.05) -> PackedVector3Array:
	return SmartSculpt.build_heading_wall_arc(anchor, forward, curve, total_len, wall_height, sand_terrain, half_thickness)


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
	_cancel_smart_brush()
	_hardening_display_time = 0.0
	_hardening_feedback = ""
	_reversal_wall = null
	_reversal_remaining = 0.0
	_reversal_fire_buffer = 0.0
	_reset_cannon()
	_vector_press_pending = false
	_cancel_vector_drag()
	_stop_brush_effects()
	_primary_lockout = Input.is_action_pressed(get_sculpt_action())
	_vacuum_lockout = Input.is_action_pressed(&"sculpt_demagnetize")
	if kinetic_cannon_enabled:
		_weapon_fire_lockout = is_weapon_fire_pressed()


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
	var mag_fov_bonus: float = 3.5 if _mag_boost_active else 0.0
	target_fov += launch_fov_bonus + mag_fov_bonus + _cam_kick_fov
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
	var min_spark_speed: float = 4.0 if _mag_boost_active else 7.0
	var active: bool = not _movement_frozen and (_was_on_floor or _on_mag_curve) and (_is_sliding or speed > 13.0) and speed > min_spark_speed
	_slide_sparks.emitting = active
	if not active:
		return
	var is_mag: bool = _on_mag_curve or _surface_kind == "magnetized"
	if _mag_boost_active:
		_slide_spark_mat.albedo_color = Color(0.70, 0.99, 1.0)
		_slide_spark_mat.emission = Color(0.32, 0.96, 1.0)
		_slide_spark_mat.emission_energy_multiplier = 4.5
	elif is_mag:
		_slide_spark_mat.albedo_color = Color(0.35, 0.96, 1.0)
		_slide_spark_mat.emission = Color(0.25, 0.92, 1.0) if not _on_mag_curve else Color(1.0, 0.85, 0.32)
		_slide_spark_mat.emission_energy_multiplier = 3.6 if _on_mag_curve else 2.6
	else:
		_slide_spark_mat.albedo_color = Color(0.76, 0.36, 0.24)
		_slide_spark_mat.emission = Color(0.55, 0.24, 0.14)
		_slide_spark_mat.emission_energy_multiplier = 0.6


func get_kinetic_meter() -> float:
	return _kinetic_meter


func get_charge_ratio() -> float:
	return _charge_ratio


func is_charging_cannon() -> bool:
	return _is_charging_cannon


func get_effective_charge_duration() -> float:
	var k: float = clampf(_kinetic_meter, 0.0, 1.0)
	return lerpf(ArenaPhysicsConfig.charge_time_max, ArenaPhysicsConfig.charge_time_min, pow(k, 0.85)) / equipment_loadout.get_stat_mult("charge_speed_mult")


func notify_hitmarker(strength: float = 1.0, armored: bool = false, killed: bool = false) -> void:
	hitmarker_triggered.emit(strength, armored, killed)


func get_sound_manager() -> SoundManager:
	return _sound_manager


func get_shoulder_muzzle_world_pos() -> Vector3:
	if _weapon_rig != null:
		return _weapon_rig.get_muzzle_world_pos()
	return camera.to_global(Vector3(-0.64, -0.13, -0.82))


func is_explosion_boost_aim_ready() -> bool:
	return _boost_ready_aim


func apply_explosion_boost(surface_normal: Vector3, distance: float, _closest_surface_pos: Vector3 = Vector3.INF) -> Dictionary:
	if (not ArenaPhysicsConfig.explosion_boost_enabled
			or distance > maxf(_effective_boost_radius(), 0.01)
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

	var leaving_surface := _on_mag_curve or v_new.y > 2.2 or (_was_on_floor and v_new.dot(_smoothed_normal) > 2.2)
	_finish_explosion_boost(leaving_surface)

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


func apply_wall_reversal(incoming: Vector3) -> Dictionary:
	var turn_speed := incoming.length() + clampf(ArenaPhysicsConfig.explosion_boost_strength * 0.25, 0.0, 5.0)
	var jump_speed := maxf(velocity.y, WALL_REVERSAL_LIFT)
	var reverse := -incoming.normalized() * turn_speed
	var old_velocity := velocity
	velocity = (reverse + Vector3.UP * jump_speed).limit_length(movement_config.slide_max_speed_safety)
	_jump_buffer_remaining = 0.0
	_finish_explosion_boost(true)
	return {"applied": true, "v_old": old_velocity, "v_new": velocity, "leaving_surface": true}


func _finish_explosion_boost(leaving_surface: bool) -> void:
	if ArenaPhysicsConfig.explosion_boost_control_enabled:
		_boost_control_remaining = maxf(_boost_control_remaining, maxf(ArenaPhysicsConfig.explosion_boost_control_duration * equipment_loadout.get_stat_mult("control_duration_mult"), 0.0))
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


func trigger_shoulder_recoil(power: float, camera_kick: bool = true) -> void:
	var p: float = clampf(power, 0.0, 1.0)
	if _weapon_rig != null:
		_weapon_rig.trigger_recoil(p)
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


func _reset_cannon() -> void:
	_equipment_controller.detach(_sound_manager)
	_clear_weapon_aim()
	if not kinetic_cannon_enabled and _push_pull == null:
		return
	if _push_pull != null:
		_push_pull.reset(_sand_terrain, _sound_manager)
	_kinetic_meter = 0.0
	_charge_ratio = 0.0
	_is_charging_cannon = false
	_wave_ready = false
	_cannon_cooldown_ratio = 0.0
	_weapon_fire_lockout = false
	_cam_kick_pitch = 0.0
	_cam_kick_roll = 0.0
	_cam_kick_fov = 0.0
	if _weapon_rig != null:
		_weapon_rig.update_tether(false, Vector3.ZERO, 0.0)
		_weapon_rig.hide_storm()
		_weapon_rig.sand_spraying = false
	_emit_kinetic_state()


func get_build_event_bus() -> BuildEventBus:
	return _build_event_bus


func _rebuild_build_listeners() -> void:
	_build_event_bus.rebuild_listeners(equipment_loadout)


func get_equipment_loadout() -> EquipmentLoadout:
	return equipment_loadout


func get_weapon_fire_action() -> StringName:
	return &"sculpt_raise"


func get_sculpt_action() -> StringName:
	return &"sculpt_demagnetize" if kinetic_cannon_enabled else &"sculpt_raise"


func is_weapon_fire_pressed() -> bool:
	return Input.is_action_pressed(get_weapon_fire_action())


func get_active_weapon_id() -> StringName:
	return equipment_loadout.get_active_weapon_id()


func select_weapon_by_id(id: StringName) -> bool:
	return equipment_loadout.select_weapon_by_id(id)


func is_mag_tethering() -> bool:
	return _equipment_controller.tethering


func is_mag_field_active() -> bool:
	return _equipment_controller.is_mag_field_active()


func get_mag_field_center() -> Vector3:
	return _equipment_controller.get_mag_field_center()


func get_weapon_aim_hint() -> Dictionary:
	if _smart_brush_selected() and _smart_state == SmartState.PENDING:
		var smart := get_smart_brush_hud_state()
		return {"text": smart.icon + " " + smart.label, "crosshair": "+", "color": smart.color}
	if _smart_brush_selected() and _smart_state == SmartState.DRAGGING and not _can_reverse_off_wall():
		var smart := get_smart_brush_hud_state()
		return {"text": smart.icon + " " + smart.label, "crosshair": "+", "color": smart.color}
	if _can_reverse_off_wall():
		return {"text": "左键 · 碎墙反跳", "crosshair": "◎", "color": EquipmentController.GOLD}
	if is_mag_tethering():
		var hint: String
		match ArenaPhysicsConfig.mag_gun_mode:
			0: hint = "磁力变轨 · 按 E 脱钩"
			1: hint = "探路者钩爪 · 按 E 脱钩"
			_: hint = "磁力牵引 · 按 E 脱钩"
		return {"text": hint, "crosshair": "◇", "color": EquipmentController.CYAN}
	if _equipment_controller.orb_state == EquipmentController.OrbState.FLYING:
		return {"text": "磁力球飞行中", "crosshair": "◇", "color": EquipmentController.CYAN}
	if _hardening_display_time > 0.0 and not _hardening_feedback.is_empty():
		return {"text": _hardening_feedback, "crosshair": "▣", "color": EquipmentController.GOLD}
	return _aim_hint


func get_weapon_viewmodel_rig() -> Node3D:
	return _weapon_rig


func _ensure_weapon_rig() -> void:
	if kinetic_cannon_enabled and _weapon_rig == null:
		_weapon_rig = WeaponViewmodelRig.new()
		_weapon_rig.name = "WeaponViewmodelRig"
		camera.add_child(_weapon_rig)
		_weapon_rig.set_weapon(get_active_weapon_id())
		_sync_equipment_brushes()


func _sync_equipment_brushes() -> void:
	if not kinetic_cannon_enabled:
		return
	allowed_sculpt_shapes = equipment_loadout.get_allowed_sculpt_shapes()
	if not is_sculpt_shape_allowed(sculpt_shape):
		_cancel_vector_drag()
		for shape in allowed_sculpt_shapes:
			if is_sculpt_shape_allowed(shape):
				set_sculpt_shape(shape)
				break


func _on_active_weapon_changed(id: StringName) -> void:
	_equipment_controller.detach(_sound_manager)
	if _push_pull != null:
		_push_pull.cancel_charge(_sound_manager)
	_weapon_fire_lockout = is_weapon_fire_pressed()
	_clear_weapon_aim()
	if _weapon_rig != null:
		_weapon_rig.set_weapon(id)
		_weapon_rig.update_tether(false, Vector3.ZERO, 0.0)
		_weapon_rig.hide_storm()
		_weapon_rig.sand_spraying = false


func _can_use_magnetic_orb() -> bool:
	return (kinetic_cannon_enabled and not _movement_frozen and not _controls_paused
		and (not require_mouse_capture_for_tools or DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED)
		and &"magnetic_gun" in equipment_loadout.equipped_weapons)


func _handle_build_contact(incident: Vector3, sliding: bool) -> void:
	if not is_instance_valid(_sand_terrain):
		return
	for i in get_slide_collision_count():
		var contact := get_slide_collision(i)
		var body := contact.get_collider()
		var at := contact.get_position()
		if not body is SandTerrain.SculptedMagnetBody and (body != _sand_terrain or not _sand_terrain.is_magnetized_at_world_pos(at)):
			continue
		var ctx := BuildEventContext.new()
		ctx.player = self
		ctx.sand = _sand_terrain
		ctx.sound = _sound_manager
		ctx.pos = at
		ctx.normal = contact.get_normal()
		ctx.velocity = incident
		var magnet: SandTerrain.SculptedMagnetBody = body as SandTerrain.SculptedMagnetBody if body is SandTerrain.SculptedMagnetBody else _sand_terrain.get_magnet_body_at(at, 1.8)
		ctx.magnet_body = magnet
		ctx.magnet_state = _sand_terrain.get_build_magnet_state(at, magnet)
		if ctx.magnet_state == 3 and _repulsor_cooldown <= 0.0 and (incident.length() > 1.2 or _just_jumped):
			_repulsor_cooldown = 0.28
			var n := ctx.normal.normalized()
			var reflected := incident - 2.0 * minf(incident.dot(n), 0.0) * n
			var forward := (-camera.global_basis.z).slide(n).normalized()
			velocity = (reflected + n * 16.0 + forward * 5.0).limit_length(movement_config.slide_max_speed_safety)
			floor_snap_length = 0.0
			var host: Node = cannon_effects_root if is_instance_valid(cannon_effects_root) else get_parent()
			ArenaVFX.spawn_repulsor_bounce(host, at, n, Color(0.96, 0.24, 0.90), 0.36)
			if _sound_manager != null and _sound_manager.has_method("play_harden_release"):
				_sound_manager.play_harden_release()
		var before_core := velocity
		_build_event_bus.dispatch_core_action(&"magnet_contact", ctx)
		if velocity != before_core or (ctx.magnet_state == 3 and is_equal_approx(_repulsor_cooldown, 0.28)):
			_launch_grace_remaining = maxf(_launch_grace_remaining, movement_config.launch_grace_time)
			floor_snap_length = 0.0
		if sliding:
			_build_event_bus.dispatch(&"magnet_slide", ctx)
		return


func _handle_quick_weapons(delta: float, firing_primary: bool) -> void:
	_hardening_display_time = maxf(_hardening_display_time - delta, 0.0)

	if equipment_loadout.transmuter_id != &"" and Input.is_action_just_pressed(&"arena_hardening"):
		if _weapon_rig != null:
			_weapon_rig.set_weapon(equipment_loadout.transmuter_id)
		var target := _equipment_controller.aim(self, _sand_terrain, equipment_loadout.transmuter_id)
		var feedback := _equipment_controller.fire_hardening(self, _sand_terrain, _sound_manager, target)
		if not feedback.is_empty():
			_hardening_feedback = feedback
			_hardening_display_time = 0.38
			_set_prompt(feedback)

	if _weapon_rig != null:
		var shown_weapon := get_active_weapon_id()
		if not firing_primary and not _is_charging_cannon:
			if _hardening_display_time > 0.0:
				shown_weapon = &"hardening_gun"
			elif is_mag_tethering() or _equipment_controller.orb_state == EquipmentController.OrbState.FLYING:
				shown_weapon = &"magnetic_gun"
		_weapon_rig.set_weapon(shown_weapon)


func _effective_boost_radius() -> float:
	return ArenaPhysicsConfig.explosion_boost_radius * equipment_loadout.get_stat_mult("boost_radius_mult")


func _apply_magnetic_pull(delta: float, move_dir: Vector3) -> void:
	if not kinetic_cannon_enabled or _controls_paused:
		_equipment_controller.detach(_sound_manager)
		return
	if _equipment_controller.pull(self, _sound_manager, delta, move_dir, _magnetic_pull_held()):
		_was_on_floor = false
		_on_mag_curve = false
		floor_snap_length = 0.0
		_launch_grace_remaining = maxf(_launch_grace_remaining, 0.08)


func _magnetic_pull_held() -> bool:
	return is_mag_tethering()


func _clear_weapon_aim() -> void:
	_aim_hint = {"text": "", "crosshair": "+", "color": Color(0.9, 0.98, 1.0, 0.85)}


func _update_weapon_aim(sand_hit: Vector3, primary: bool) -> void:
	_clear_weapon_aim()
	if primary or not sand_hit.is_finite():
		return
	if _sand_terrain.is_hardened_at_world_pos(sand_hit):
		_aim_hint = {"text": "钢化磁体 · 无法摧毁", "crosshair": "×", "color": EquipmentController.GOLD}
	elif ArenaPhysicsConfig.explosion_boost_enabled:
		_boost_ready_aim = _sand_terrain.is_magnet_within_boost_radius(sand_hit, global_position, _effective_boost_radius())
		if _boost_ready_aim:
			_aim_hint = {"text": "爆破推进", "crosshair": "◎", "color": EquipmentController.GOLD}
