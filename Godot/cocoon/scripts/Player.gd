class_name Player
extends CharacterBody3D

signal brush_radius_changed(new_radius: float)
signal mouse_capture_changed(is_captured: bool)
signal target_prompt_changed(prompt_text: String)
signal speed_changed(speed: float, is_sliding: bool)
signal reset_requested
signal hitmarker_triggered(strength: float, armored: bool, killed: bool)
signal jumped(from_position: Vector3, horizontal_speed: float)
signal sand_raised(at_position: Vector3)
signal sand_demagnetized(at_position: Vector3)
signal sand_lifted(anchor: Vector3, peak_height: float)
signal sand_sliced(at_position: Vector3, chunk: Node3D)
signal held_item_primary_pressed
signal held_item_secondary_pressed
signal kinetic_state_changed(kinetic_ratio: float, charge_ratio: float, is_charging: bool, wave_ready: bool, cooldown_ratio: float, charge_time: float)

@export var move_speed: float = 9.5
@export var sprint_speed: float = 9.5
@export var max_slide_speed: float = 24.5
@export var jump_velocity: float = 7.4
@export_range(0.0, 0.25, 0.01) var coyote_time: float = 0.10
@export_range(0.0, 0.25, 0.01) var jump_buffer_time: float = 0.12
@export var gravity: float = 18.0
@export var mouse_sensitivity: float = 0.0022

@export var ground_accel: float = 38.0
@export var ground_friction: float = 26.0
@export var overspeed_friction: float = 6.5
@export var slide_friction_coeff: float = 0.22
@export var air_accel: float = 11.0
@export var air_drag: float = 0.14

@export var min_brush_radius: float = 1.5
@export var max_brush_radius: float = 6.0
@export var brush_radius_step: float = 0.25
@export var fine_brush_radius: float = 1.6
@export var ray_length: float = 28.0
@export var interact_length: float = 16.0

@export var sand_terrain_path: NodePath
@export var brush_enabled: bool = true
@export var lift_enabled: bool = true
@export var lift_drag_sensitivity: float = 6.2
@export var throw_speed_multiplier: float = 1.0
@export var chunk_damage_multiplier: float = 1.0
@export var raise_speed_multiplier: float = 1.0

var brush_radius: float = 3.0
var last_chunk_launch_info: Dictionary = {}
var _pitch: float = -0.18
var _spawn_position: Vector3 = Vector3(0.0, 1.2, 11.0)
var _spawn_yaw: float = 0.0
var _sand_terrain: SandTerrain
var _sound_manager: SoundManager
var _highlighted_block: RustyBlock = null
var _highlighted_chunk: MagnetSandChunk = null
var _highlighted_construct: MagnetConstruct = null
var _held_chunk: MagnetSandChunk = null
var _hold_distance: float = 5.0
var _is_slicing: bool = false
var _slice_cancelled: bool = false
var _slice_hit_pos: Vector3 = Vector3.ZERO
var _slice_cut_y: float = 0.0
var _slice_valid: bool = false

var _is_sliding: bool = false
var _was_sliding: bool = false
var _slide_kick_cooldown: float = 0.0
var _is_crouching: bool = false
var _was_on_floor: bool = false
var _coyote_remaining: float = 0.0
var _jump_buffer_remaining: float = 0.0
var _pre_move_vy: float = 0.0
var _last_uphill_vy: float = 0.0
var _demag_sfx_cooldown: float = 0.0
var _base_head_y: float = 1.6
var _crouch_head_y: float = 1.12
var _is_magnetic_lifting: bool = false
var _lift_anchor_world: Vector3 = Vector3.ZERO
var _lift_last_y: float = 0.0
var _lift_last_pitch: float = 0.0
var _current_prompt: String = ""

var _emitter_rig: Node3D
var _vm_core_mat: StandardMaterial3D
var _vm_ring: MeshInstance3D
var _vm_state: int = 0
var _vm_bob_time: float = 0.0
var _vm_lift_tilt: float = 0.0
var _vm_demag_timer: float = 0.0
var custom_item_equipped: bool = false
var _custom_item_prompt: String = ""
var _held_item_mount: Node3D
var _held_equip_anim: float = 0.0
var _held_use_recoil: float = 0.0
var _primary_lockout: float = 0.0
var _secondary_lockout: float = 0.0

# Left shoulder kinetic cannon (push-pull arenas)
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

const VEC_DRAG_NONE: int = 0
const VEC_DRAG_SCULPT: int = 1
const VEC_DRAG_TRENCH: int = 2

var _vec_drag_kind: int = VEC_DRAG_NONE
var _vec_start_world: Vector3 = Vector3.ZERO
var _vec_end_world: Vector3 = Vector3.ZERO
var _vec_ground_b: Vector3 = Vector3.ZERO
var _vec_ledge_snapped: bool = false
var _vec_target_top_y: float = 0.0
var _vec_last_is_pillar: bool = false
var _vec_cam_fwd_xz: Vector2 = Vector2(0.0, -1.0)
var _vec_points: PackedVector3Array = PackedVector3Array()
var _stroke_total_time: float = 0.0
var _stroke_peak_height: float = 0.0
var _rmb_demag_stroke: bool = false
var _last_seen_sculpt_mode: int = -1

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D


@export var push_pull_enabled: bool = false
var _push_pull: ArenaPushPull = null


func _ready() -> void:
	_spawn_position = global_position
	_spawn_yaw = rotation.y
	head.rotation.x = _pitch
	_base_head_y = head.position.y

	if not sand_terrain_path.is_empty():
		_sand_terrain = get_node_or_null(sand_terrain_path) as SandTerrain

	floor_max_angle = deg_to_rad(55.0)
	floor_snap_length = 0.25
	floor_stop_on_slope = false
	floor_constant_speed = true

	_setup_viewmodel()

	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_CAPTURED)
	mouse_capture_changed.emit(true)
	brush_radius_changed.emit(brush_radius)


func set_sand_terrain(terrain: SandTerrain) -> void:
	_sand_terrain = terrain


func set_sound_manager(sound_mgr: SoundManager) -> void:
	_sound_manager = sound_mgr
	if sound_mgr != null and sound_mgr.preferred_tool_source == 0:
		sound_mgr.preferred_tool_source = get_instance_id()


func _set_magnetize_audio(active: bool, intensity: float = 1.0, height_factor: float = 0.0) -> void:
	_sound_manager.set_magnetize_loop(active, intensity, height_factor, get_instance_id())


func _set_vacuum_audio(active: bool, intensity: float = 1.0) -> void:
	_sound_manager.set_vacuum_loop(active, intensity, get_instance_id())


func _get_mouse_sensitivity() -> float:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		return float(gs.get("mouse_sensitivity"))
	return mouse_sensitivity


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return

	if event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED:
			DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_CAPTURED)
			mouse_capture_changed.emit(true)
			set_primary_lockout(0.16)
			return

	if event is InputEventMouseMotion and DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		var sens: float = _get_mouse_sensitivity()
		_apply_look(motion.relative * sens)
		return

	if event.is_action_pressed("brush_increase") or event.is_action_pressed("brush_decrease"):
		_adjust_brush(event.is_action_pressed("brush_decrease"))
	elif event.is_action_pressed("reset_terrain"):
		reset_requested.emit()


func _adjust_brush(decreasing: bool) -> void:
	if _held_chunk != null:
		_hold_distance = clampf(_hold_distance + (-0.6 if decreasing else 0.6), 2.8, 10.5)
	elif brush_enabled and _get_sculpt_mode() == 0:
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null:
			gs.cycle_sculpt_shape(1 if decreasing else -1)
		if _vec_drag_kind == VEC_DRAG_SCULPT:
			_step_sculpt_drag(camera.global_position, -camera.global_transform.basis.z, 0.016)
	elif brush_enabled:
		_adjust_brush_radius(-brush_radius_step if decreasing else brush_radius_step)


func _apply_look(offset: Vector2) -> void:
	rotate_y(-offset.x)
	var vertical := -offset.y if GameState.options.values.invert_y else offset.y
	_pitch = clampf(_pitch - vertical, deg_to_rad(-85.0), deg_to_rad(85.0))
	head.rotation.x = _pitch


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		_stop_vacuum_fx()


func _physics_process(delta: float) -> void:
	_secondary_lockout = maxf(_secondary_lockout - delta, 0.0)
	if _demag_sfx_cooldown > 0.0:
		_demag_sfx_cooldown = maxf(_demag_sfx_cooldown - delta, 0.0)
	if _vm_demag_timer > 0.0:
		_vm_demag_timer = maxf(_vm_demag_timer - delta, 0.0)
	if _primary_lockout > 0.0:
		_primary_lockout = maxf(_primary_lockout - delta, 0.0)

	var look := Input.get_vector("look_left", "look_right", "look_up", "look_down", GameState.options.values.deadzone)
	if look != Vector2.ZERO:
		var speed := Vector2(3.2, 2.4) * float(GameState.options.values.stick)
		_apply_look(look * look.length() * speed * delta)

	_handle_sand_contact(delta)
	_handle_movement(delta)
	_handle_interaction_and_sculpting(delta)
	_update_camera_feel(delta)
	_update_viewmodel(delta)

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	speed_changed.emit(horiz_speed, _is_sliding)
	_update_kinetic_meter(delta)

	if _sound_manager != null:
		var slide_intensity: float = 0.0
		if is_on_floor() and (_is_sliding or horiz_speed > 11.0):
			slide_intensity = clampf((horiz_speed - 3.5) / 14.0, 0.0, 1.0)
		_sound_manager.set_slide_loop(slide_intensity, horiz_speed / max_slide_speed)

	if global_position.y < -8.0:
		respawn()


func respawn() -> void:
	if _push_pull != null:
		_push_pull.reset(_sand_terrain, _sound_manager)
	_stop_vacuum_fx()
	global_position = _spawn_position
	rotation.y = _spawn_yaw
	velocity = Vector3.ZERO
	_is_sliding = false
	_was_sliding = false
	_slide_kick_cooldown = 0.0
	_is_crouching = false
	_was_on_floor = false
	_coyote_remaining = 0.0
	_jump_buffer_remaining = 0.0
	_last_uphill_vy = 0.0
	_kinetic_meter = 0.0
	_charge_ratio = 0.0
	_is_charging_cannon = false
	_wave_ready = false
	_shoulder_recoil = 0.0
	_shoulder_deploy = 0.0
	_shoulder_idle = 0.0
	_cam_kick_fov = 0.0
	_cam_kick_pitch = 0.0
	_cam_kick_roll = 0.0
	_end_magnetic_lift()
	_release_held_chunk(false)
	_is_slicing = false
	_slice_valid = false
	_cancel_vector_drag()
	_rmb_demag_stroke = false
	if _sand_terrain != null:
		_sand_terrain.update_slice_preview(false, Vector3.ZERO, 0.0, 1.0)


func set_checkpoint(checkpoint_position: Vector3) -> void:
	_spawn_position = checkpoint_position


func _toggle_mouse_capture() -> void:
	if DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED:
		DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_VISIBLE)
		mouse_capture_changed.emit(false)
	else:
		DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_CAPTURED)
		mouse_capture_changed.emit(true)


func _adjust_brush_radius(delta_r: float) -> void:
	var updated: float = clampf(brush_radius + delta_r, min_brush_radius, max_brush_radius)
	if not is_equal_approx(updated, brush_radius):
		brush_radius = updated
		brush_radius_changed.emit(brush_radius)


func _handle_movement(delta: float) -> void:
	_slide_kick_cooldown = maxf(_slide_kick_cooldown - delta, 0.0)
	var on_floor_now: bool = _was_on_floor
	var jump_pressed: bool = Input.is_action_just_pressed("jump")
	_jump_buffer_remaining = jump_buffer_time if jump_pressed else maxf(_jump_buffer_remaining - delta, 0.0)
	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var move_dir: Vector3 = (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	var crouch_held: bool = Input.is_action_pressed("slide")
	var current_speed: float = move_speed
	_is_crouching = crouch_held

	var horiz_vel: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var horiz_speed: float = horiz_vel.length()

	var floor_normal: Vector3 = Vector3.UP
	var slope_gravity: Vector3 = Vector3.ZERO
	var slope_angle_deg: float = 0.0
	if on_floor_now:
		floor_normal = get_floor_normal()
		slope_angle_deg = rad_to_deg(acos(clampf(floor_normal.y, -1.0, 1.0)))
		var g_vec: Vector3 = Vector3(0.0, -gravity, 0.0)
		slope_gravity = g_vec - floor_normal * g_vec.dot(floor_normal)

	var critical_slide_deg: float = rad_to_deg(atan(slide_friction_coeff))
	var full_speed: float = velocity.length() if on_floor_now else horiz_speed
	_is_sliding = on_floor_now and crouch_held and (full_speed > 2.2 or slope_angle_deg > critical_slide_deg)

	var input_strength := input_dir.length()
	if not on_floor_now:
		current_speed *= input_strength
		_was_sliding = false
		velocity.y -= gravity * delta
		if move_dir != Vector3.ZERO:
			var desired: Vector3 = move_dir * current_speed
			var delta_v: Vector3 = desired - horiz_vel
			var proj: float = horiz_vel.dot(move_dir)
			# Allow air steering without stripping existing overspeed momentum
			if proj < current_speed:
				var max_add: float = minf(air_accel * delta, current_speed - proj)
				horiz_vel += move_dir * maxf(max_add, 0.0)
			var side: Vector3 = delta_v - move_dir * delta_v.dot(move_dir)
			horiz_vel += side.limit_length(air_accel * 0.55 * delta)
		else:
			horiz_vel = horiz_vel.move_toward(Vector3.ZERO, air_drag * delta)
		velocity.x = horiz_vel.x
		velocity.z = horiz_vel.z
	else:
		if _is_sliding:
			var on_mag_sand: bool = false
			var on_powered_sand: bool = false
			if _sand_terrain != null and _sand_terrain.is_within_bounds(global_position):
				on_mag_sand = _sand_terrain.is_magnetized_at_world_pos(global_position)
				on_powered_sand = _sand_terrain.is_powered_at_world_pos(global_position)

			var slope_xz: Vector3 = Vector3(slope_gravity.x, 0.0, slope_gravity.z)
			if not _was_sliding and slope_angle_deg >= 10.0 and _slide_kick_cooldown <= 0.0 and slope_xz.length_squared() > 0.0001:
				if horiz_vel.dot(slope_xz) >= -0.5 or move_dir.dot(slope_xz) > 0.0:
					horiz_vel += slope_xz.normalized() * 1.9
					_slide_kick_cooldown = 0.45

			# True inclined-plane Newtonian mechanics with floor_constant_speed=true:
			# dv/dt = g*sin(theta) along slope dir - mu*g*cos(theta) kinetic friction
			var g_sin: float = slope_gravity.length()
			var g_slide_mult: float = 1.48 if on_mag_sand else 1.15
			if g_sin > 0.001 and slope_xz.length_squared() > 0.0001:
				horiz_vel += slope_xz.normalized() * (g_sin * g_slide_mult * delta)

			if on_powered_sand:
				var boost_dir: Vector3 = Vector3.ZERO
				if horiz_vel.length_squared() > 1.0:
					boost_dir = horiz_vel.normalized()
				elif slope_xz.length_squared() > 0.0001:
					boost_dir = slope_xz.normalized()
				elif move_dir != Vector3.ZERO:
					boost_dir = move_dir
				if boost_dir != Vector3.ZERO:
					horiz_vel += boost_dir * (9.0 * delta)

			var eff_mu: float
			if on_mag_sand:
				eff_mu = 0.045 if slope_angle_deg >= 7.0 else 0.075
			else:
				eff_mu = 0.18 if slope_angle_deg >= 7.0 else slide_friction_coeff
			var friction_decel: float = eff_mu * gravity * floor_normal.y
			horiz_vel = horiz_vel.move_toward(Vector3.ZERO, friction_decel * delta)

			# Energy-conserving lateral carving only (cannot add forward speed)
			var speed_before_steer: float = horiz_vel.length()
			if move_dir != Vector3.ZERO and speed_before_steer > 0.5:
				var fwd: Vector3 = horiz_vel / speed_before_steer
				var lateral: Vector3 = move_dir - fwd * move_dir.dot(fwd)
				horiz_vel = (horiz_vel + lateral * (3.2 * delta)).normalized() * speed_before_steer

			if horiz_vel.length() > max_slide_speed:
				horiz_vel = horiz_vel.normalized() * max_slide_speed

			velocity.x = horiz_vel.x
			velocity.z = horiz_vel.z
			if velocity.y < 0.0:
				velocity.y = 0.0
		else:
			var run_speed_cap: float = current_speed * 0.5 if crouch_held else current_speed
			if slope_angle_deg > 15.0:
				var g_xz: Vector3 = Vector3(slope_gravity.x, 0.0, slope_gravity.z)
				if move_dir == Vector3.ZERO or move_dir.dot(g_xz) > 0.0:
					horiz_vel += g_xz * 0.65 * delta
				else:
					horiz_vel += g_xz * 0.45 * delta

			if move_dir != Vector3.ZERO:
				var target_vel: Vector3 = move_dir * run_speed_cap * input_strength
				if horiz_speed <= run_speed_cap:
					horiz_vel = horiz_vel.move_toward(target_vel, ground_accel * delta)
				else:
					var steer: Vector3 = move_dir * ground_accel * delta
					horiz_vel = (horiz_vel + steer).limit_length(maxf(horiz_speed - overspeed_friction * 0.35 * delta, run_speed_cap))
			else:
				var decel: float = overspeed_friction if horiz_speed > run_speed_cap else ground_friction
				horiz_vel = horiz_vel.move_toward(Vector3.ZERO, decel * delta)

			velocity.x = horiz_vel.x
			velocity.z = horiz_vel.z

		_was_sliding = _is_sliding

	if on_floor_now:
		if horiz_speed >= 2.0:
			var real_vy: float = maxf(get_real_velocity().y, 0.0)
			_last_uphill_vy = maxf(real_vy, _last_uphill_vy * maxf(1.0 - 12.0 * delta, 0.0))
		else:
			_last_uphill_vy = 0.0

	if (jump_pressed or _jump_buffer_remaining > 0.0) and (on_floor_now or _coyote_remaining > 0.0):
		var ramp_boost: float = minf(_last_uphill_vy * 0.72, 8.2) if _last_uphill_vy > 0.5 else 0.0
		velocity.y = jump_velocity + ramp_boost
		_last_uphill_vy = 0.0
		_coyote_remaining = 0.0
		_jump_buffer_remaining = 0.0
		_is_sliding = false
		jumped.emit(global_position, Vector2(velocity.x, velocity.z).length())
		if _sound_manager != null:
			_sound_manager.play_jump()

	if velocity.y > 0.0:
		floor_snap_length = 0.0
	elif on_floor_now and slope_angle_deg > 5.0 and Vector3(slope_gravity.x, 0.0, slope_gravity.z).dot(Vector3(velocity.x, 0.0, velocity.z)) > 0.0:
		var tan_slope: float = sqrt(maxf(1.0 - floor_normal.y * floor_normal.y, 0.0)) / maxf(floor_normal.y, 0.25)
		floor_snap_length = clampf(Vector2(velocity.x, velocity.z).length() * delta * tan_slope * 1.65 + 0.15, 0.30, 0.95)
	else:
		floor_snap_length = 0.25

	_pre_move_vy = velocity.y
	move_and_slide()

	# Arm coyote time when ground contact ends without an upward launch, or launch off uphill lips.
	if on_floor_now and not is_on_floor() and _pre_move_vy <= 0.0:
		if _last_uphill_vy > 2.0:
			velocity.y = maxf(velocity.y, minf(_last_uphill_vy * 0.88, 11.5))
			_last_uphill_vy = 0.0
			_coyote_remaining = 0.0
		else:
			_coyote_remaining = coyote_time
	else:
		_coyote_remaining = maxf(_coyote_remaining - delta, 0.0)

	if not _was_on_floor and is_on_floor() and _pre_move_vy < -3.0:
		var impact: float = absf(_pre_move_vy)
		if _sound_manager != null:
			_sound_manager.play_land(impact)
	_was_on_floor = is_on_floor()


func _handle_sand_contact(delta: float) -> void:
	if _sand_terrain == null or not _sand_terrain.is_within_bounds(global_position):
		return

	var terrain_y: float = _sand_terrain.get_height_at_world_pos(global_position)
	var surf_vel: Vector3 = _sand_terrain.get_surface_velocity_at_world_pos(global_position)

	if global_position.y < terrain_y - 0.04:
		global_position.y = terrain_y + 0.02
		velocity.y = maxf(velocity.y, 0.0)

	# Collapsing loose sand pushes standing entities downslope
	if (surf_vel.x != 0.0 or surf_vel.z != 0.0) and global_position.y <= terrain_y + 0.45:
		velocity.x += surf_vel.x * 3.5 * delta
		velocity.z += surf_vel.z * 3.5 * delta


func _tool_action_pressed(action: StringName) -> bool:
	return Input.is_action_pressed(action)


func _tool_action_just_pressed(action: StringName) -> bool:
	return Input.is_action_just_pressed(action)


func _tool_action_just_released(action: StringName) -> bool:
	return Input.is_action_just_released(action)


func _tool_enabled() -> bool:
	return GameState.using_controller or DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED


func cancel_tool_action() -> void:
	if _push_pull != null:
		_push_pull.reset(_sand_terrain, _sound_manager)
	_stop_vacuum_fx()
	if _sound_manager != null:
		_sound_manager.clear_tool_mix(get_instance_id())
	_end_magnetic_lift()
	_release_held_chunk(false)
	_cancel_vector_drag()
	_clear_highlight()
	_rmb_demag_stroke = false
	_is_slicing = false
	_slice_valid = false


func _handle_interaction_and_sculpting(delta: float) -> void:
	_vm_state = 2 if _vm_demag_timer > 0.0 else 0
	if _sand_terrain == null:
		_stop_vacuum_fx()
		return

	var cur_sculpt_mode: int = _get_sculpt_mode()
	var shape: int = _get_sculpt_shape() if cur_sculpt_mode == 0 else 0
	if cur_sculpt_mode != _last_seen_sculpt_mode:
		_cancel_vector_drag()
		_rmb_demag_stroke = false
		_last_seen_sculpt_mode = cur_sculpt_mode

	if not _tool_enabled():
		if _push_pull != null:
			_push_pull.reset(_sand_terrain, _sound_manager)
		_stop_vacuum_fx()
		_end_magnetic_lift()
		_release_held_chunk(false)
		_cancel_vector_drag()
		_rmb_demag_stroke = false
		_is_slicing = false
		_slice_valid = false
		_clear_highlight()
		_set_prompt("")
		_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
		_sand_terrain.update_slice_preview(false, Vector3.ZERO, 0.0, 1.0)
		if _sound_manager != null:
			_set_magnetize_audio(false)
		return

	if custom_item_equipped:
		_stop_vacuum_fx()
		_end_magnetic_lift()
		_release_held_chunk(false)
		_cancel_vector_drag()
		_rmb_demag_stroke = false
		_is_slicing = false
		_slice_valid = false
		_clear_highlight()
		_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
		_sand_terrain.update_slice_preview(false, Vector3.ZERO, 0.0, 1.0)
		if _sound_manager != null:
			_set_magnetize_audio(false)
		_set_prompt(_custom_item_prompt)
		if _primary_lockout <= 0.0 and _tool_action_just_pressed("sculpt_raise"):
			held_item_primary_pressed.emit()
		elif _tool_action_just_pressed("sculpt_demagnetize"):
			_secondary_lockout = 0.20
			held_item_secondary_pressed.emit()
		return

	var origin: Vector3 = camera.global_position
	var forward: Vector3 = -camera.global_transform.basis.z

	var wall_hint := ""
	if push_pull_enabled:
		if _push_pull == null:
			_push_pull = ArenaPushPull.new()
		var pp_res: Dictionary = _push_pull.step(self, _sand_terrain, _sound_manager, delta)
		if bool(pp_res.get("consuming_tool", false)):
			_vm_state = int(pp_res.get("vm_state", 0))
			_stop_vacuum_fx(false)
			_cancel_vector_drag()
			_rmb_demag_stroke = false
			_clear_highlight()
			_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
			_sand_terrain.update_slice_preview(false, Vector3.ZERO, 0.0, 1.0)
			var pp_prompt: String = str(pp_res.get("prompt", ""))
			if not pp_prompt.is_empty():
				_set_prompt(pp_prompt)
			return

		if int(pp_res.get("vm_state", 0)) > 0:
			_vm_state = int(pp_res.vm_state)
		if _vec_drag_kind == VEC_DRAG_NONE and not _rmb_demag_stroke and not _tool_action_pressed(&"sculpt_raise") and not _tool_action_pressed(&"sculpt_demagnetize"):
			wall_hint = str(pp_res.get("prompt", ""))

	# Priority 1: Holding a detached MagnetSandChunk telekinetically
	if not push_pull_enabled and _held_chunk != null:
		_stop_vacuum_fx()
		_cancel_vector_drag()
		_rmb_demag_stroke = false
		if not is_instance_valid(_held_chunk):
			_held_chunk = null
			_set_prompt("")
		elif _tool_action_just_pressed("sculpt_raise"):
			_release_held_chunk(true, forward)
			if _sound_manager != null:
				_set_magnetize_audio(false)
				_sound_manager.play_throw()
			_sand_terrain.update_lift_visual(false, Vector3.ZERO, 0.0)
			_set_prompt("")
			return
		elif _tool_action_just_pressed("sculpt_demagnetize"):
			_secondary_lockout = 0.20
			var dissolving: MagnetSandChunk = _held_chunk
			_held_chunk = null
			dissolving.dissolve_to_sand()
			if _sound_manager != null:
				_set_magnetize_audio(false)
				_sound_manager.play_demagnetize()
			_sand_terrain.update_lift_visual(false, Vector3.ZERO, 0.0)
			_set_prompt("")
			return
		elif _tool_action_pressed("interact"):
			var target_pos: Vector3 = origin + forward * _hold_distance
			if _sand_terrain.is_within_bounds(target_pos):
				var floor_y: float = _sand_terrain.get_height_at_world_pos(target_pos)
				target_pos.y = maxf(target_pos.y, floor_y + 0.65)
			_held_chunk.sleeping = false
			var follow_vel: Vector3 = velocity + (target_pos - _held_chunk.global_position) * 12.0
			_held_chunk.linear_velocity = follow_vel.limit_length(maxf(28.0, velocity.length() + 18.0))
			_held_chunk.angular_velocity = _held_chunk.angular_velocity.lerp(Vector3.ZERO, clampf(6.0 * delta, 0.0, 1.0))
			_vm_state = 4
			_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
			_sand_terrain.update_lift_visual(true, _held_chunk.global_position, _held_chunk.global_position.y + 0.8)
			if _sound_manager != null:
				_set_magnetize_audio(true, 0.65, 0.5)
			var horiz_spd: float = Vector2(velocity.x, velocity.z).length()
			var is_charged_chunk: bool = _held_chunk.absorbed_energy >= 0.25
			if is_charged_chunk and horiz_spd >= 11.5:
				_set_prompt("[🔥 吸能砖 × 音爆滑铲!] [左键] 毁灭反击 · [松开 E 放下] · [右键 消磁]")
			elif is_charged_chunk:
				_set_prompt("[🔥 吸能高爆砖!] [左键] 高爆反击投掷 · [松开 E 放下] · [右键 消磁]")
			elif horiz_spd >= 11.5:
				_set_prompt("[⚡ 高速滑铲动量就绪!] [左键] 音爆抛投 · [松开 E 放下] · [右键 消磁]")
			else:
				_set_prompt("[松开 E 放下] · [左键 磁力发射] · [右键 消磁还砂] · [滚轮 调距]")
			return
		else:
			_release_held_chunk(false)
			if _sound_manager != null:
				_set_magnetize_audio(false)
			_sand_terrain.update_lift_visual(false, Vector3.ZERO, 0.0)
			_set_prompt("")

	# Priority 2: Q Slice Preview / Execute
	if not push_pull_enabled and lift_enabled:
		if _tool_action_just_pressed("slice_sand"):
			_cancel_vector_drag()
			_rmb_demag_stroke = false
			_is_slicing = true
			_slice_cancelled = false
			_slice_valid = false
		if _is_slicing:
			_stop_vacuum_fx()
			if _tool_action_just_pressed("sculpt_demagnetize"):
				_secondary_lockout = 0.20
				_slice_cancelled = true
				_is_slicing = false
				_slice_valid = false
				_sand_terrain.update_slice_preview(false, Vector3.ZERO, 0.0, 1.0)
				_set_prompt("")
			elif _tool_action_pressed("slice_sand"):
				var q_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + forward * ray_length)
				q_query.exclude = [get_rid()]
				q_query.collision_mask = 1
				var q_hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q_query)
				_slice_valid = false
				if not q_hit.is_empty() and q_hit.get("collider") == _sand_terrain:
					var q_pos: Vector3 = q_hit.get("position", Vector3.ZERO)
					var prev_res: Dictionary = _sand_terrain.preview_sever_bounds(q_pos, q_pos.y)
					if prev_res.get("ok", false):
						_slice_valid = true
						_slice_hit_pos = q_pos
						_slice_cut_y = float(prev_res.get("cut_y", 0.0))
						var is_abs_slice: bool = bool(prev_res.get("has_absorbed_energy", false))
						_sand_terrain.update_slice_preview(true, prev_res.get("center", q_pos), _slice_cut_y, float(prev_res.get("radius", 1.5)), is_abs_slice)
						_vm_state = 4
						_set_prompt("[松开 Q 切下🔥吸能高爆砖!] · [右键 取消]" if is_abs_slice else "[松开 Q 磁切截断] 分离刚体 · [右键 取消]")
				if not _slice_valid:
					_sand_terrain.update_slice_preview(false, Vector3.ZERO, 0.0, 1.0)
					_set_prompt("[Q 磁切] 请瞄准较高的已磁化砂堆")
				_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
				return
			else:
				_is_slicing = false
				_sand_terrain.update_slice_preview(false, Vector3.ZERO, 0.0, 1.0)
				if not _slice_cancelled and _slice_valid:
					var sever_res: Dictionary = _sand_terrain.sever_magnetized_cluster(_slice_hit_pos, _slice_cut_y, forward)
					if sever_res.get("ok", false):
						sand_sliced.emit(_slice_hit_pos, sever_res.get("chunk"))
						if _sound_manager != null:
							_sound_manager.play_slice()
				_slice_valid = false
				_set_prompt("")

	if not push_pull_enabled and _is_magnetic_lifting:
		_stop_vacuum_fx()
		_cancel_vector_drag()
		_rmb_demag_stroke = false
		if _tool_action_pressed("interact"):
			var d_pitch: float = _pitch - _lift_last_pitch
			_lift_last_pitch = _pitch
			var drag_dy: float = d_pitch * lift_drag_sensitivity
			_lift_last_y = clampf(_lift_last_y + drag_dy, _lift_anchor_world.y - 2.5, _lift_anchor_world.y + 7.0)
			_vm_state = 4
			_vm_lift_tilt = clampf(_vm_lift_tilt * 0.75 + drag_dy * 0.35, -0.35, 0.35)

			if absf(drag_dy) > 0.002:
				var peak_h: float = _sand_terrain.apply_magnetic_lift_step(drag_dy, delta)
				if drag_dy > 0.0:
					sand_lifted.emit(_lift_anchor_world, peak_h)
				if _sound_manager != null:
					_set_magnetize_audio(true, clampf(absf(drag_dy) * 12.0, 0.35, 1.0), clampf(peak_h / 6.0, 0.0, 1.0))
			else:
				if _sound_manager != null:
					_set_magnetize_audio(false)

			_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
			_sand_terrain.update_lift_visual(true, _lift_anchor_world, _lift_last_y)
			_set_prompt("[按住 E 上下拖动] 磁力拔高 / 压扁摊宽（质量守恒）")
			return
		else:
			_end_magnetic_lift()
			if _sound_manager != null:
				_set_magnetize_audio(false)

	if _rmb_demag_stroke and not _tool_action_pressed("sculpt_demagnetize"):
		_rmb_demag_stroke = false

	# Priority 3: Active LMB Sculpt Preview or RMB Trench Drag
	if _vec_drag_kind != VEC_DRAG_NONE:
		_stop_vacuum_fx()
		var hold_action: StringName = &"sculpt_demagnetize" if _vec_drag_kind == VEC_DRAG_TRENCH else &"sculpt_raise"
		var cancel_action: StringName = &"sculpt_raise" if _vec_drag_kind == VEC_DRAG_TRENCH else &"sculpt_demagnetize"
		if _tool_action_just_pressed(cancel_action):
			if cancel_action == &"sculpt_demagnetize":
				_secondary_lockout = 0.20
			_cancel_vector_drag()
			set_primary_lockout(0.14)
			_set_prompt("")
			if _sound_manager != null:
				_set_magnetize_audio(false)
			return
		if _tool_action_pressed(hold_action):
			if _vec_drag_kind == VEC_DRAG_TRENCH:
				_step_trench_drag(origin, forward)
			else:
				_step_sculpt_drag(origin, forward, delta)
			return
		_commit_vector_drag()
		_set_prompt("")
		if _sound_manager != null:
			_set_magnetize_audio(false)
		return

	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + forward * ray_length)
	query.exclude = [get_rid()]
	query.collision_mask = 3

	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		_stop_vacuum_fx()
		_clear_highlight()
		_set_prompt("")
		_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
		if _sound_manager != null:
			_set_magnetize_audio(false)
		return

	var collider: Object = hit.get("collider")
	if collider != _sand_terrain:
		_stop_vacuum_fx()
	var hit_pos: Vector3 = hit.get("position", Vector3.ZERO)
	var hit_dist: float = origin.distance_to(hit_pos)

	if not push_pull_enabled and collider is RustyBlock and hit_dist <= interact_length:
		var block: RustyBlock = collider as RustyBlock
		_set_highlighted_block(block)
		_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
		if _sound_manager != null:
			_set_magnetize_audio(false)
		if _tool_action_just_pressed("interact"):
			block.pulverize(_sand_terrain)
			_clear_highlight()
			_set_prompt("")
			if _sound_manager != null:
				_sound_manager.play_pulverize()
		return

	if collider is MagnetSandChunk and hit_dist <= interact_length:
		var chunk: MagnetSandChunk = collider as MagnetSandChunk
		_set_highlighted_chunk(chunk)
		_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
		if _sound_manager != null:
			_set_magnetize_audio(false)
		if not push_pull_enabled and _tool_action_just_pressed("interact"):
			_grab_chunk(chunk, hit_dist)
		elif _tool_action_just_pressed("sculpt_demagnetize"):
			_secondary_lockout = 0.20
			_clear_highlight()
			chunk.dissolve_to_sand()
			_set_prompt("")
			if _sound_manager != null:
				_sound_manager.play_demagnetize()
		return

	if collider is MagnetConstruct and hit_dist <= ray_length:
		var construct: MagnetConstruct = collider as MagnetConstruct
		_set_highlighted_construct(construct)
		_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
		if _sound_manager != null:
			_set_magnetize_audio(false)
		if _tool_action_just_pressed("sculpt_demagnetize") or (_rmb_demag_stroke and _tool_action_pressed("sculpt_demagnetize")):
			_secondary_lockout = 0.20
			_rmb_demag_stroke = true
			_clear_highlight()
			if construct.dissolve_to_sand():
				sand_demagnetized.emit(hit_pos)
			_set_prompt("")
			if _sound_manager != null and _demag_sfx_cooldown <= 0.0:
				_demag_sfx_cooldown = 0.14
				_sound_manager.play_demagnetize()
			return
		elif cur_sculpt_mode == 0 and shape != 2 and brush_enabled and _primary_lockout <= 0.0 and _tool_action_just_pressed("sculpt_raise"):
			_clear_highlight()
			var ground_a: Vector3 = hit_pos
			ground_a.y = _sand_terrain.get_height_at_world_pos(hit_pos)
			_begin_sculpt_drag(ground_a, forward)
			_step_sculpt_drag(origin, forward, delta)
			return
		return

	_clear_highlight()

	if collider == _sand_terrain:
		var mound_h: float = _sand_terrain.get_height_at_world_pos(hit_pos)
		if not push_pull_enabled and lift_enabled and mound_h > 0.12 and _sand_terrain.is_magnetized_at_world_pos(hit_pos):
			_set_prompt("[按住 E 上下拖动] 磁力塑形 · [按 Q 磁切] · [按住右键] 吸砂/消磁")
			if _tool_action_just_pressed("interact"):
				var res: Dictionary = _sand_terrain.begin_magnetic_lift(hit_pos)
				if res.get("ok", false):
					_stop_vacuum_fx()
					_is_magnetic_lifting = true
					_lift_anchor_world = res.get("anchor", hit_pos)
					_lift_last_pitch = _pitch
					_lift_last_y = _lift_anchor_world.y + 0.6
					_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
					_sand_terrain.update_lift_visual(true, _lift_anchor_world, _lift_last_y)
					_set_prompt("[按住 E 上下拖动] 磁力拔高 / 压扁摊宽（质量守恒）")
					return
		else:
			_set_prompt(wall_hint)

		if not brush_enabled:
			_stop_vacuum_fx()
			_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
			return

		var raising: bool = _tool_action_pressed("sculpt_raise")
		var demagnetizing: bool = _tool_action_pressed("sculpt_demagnetize")
		var mode: int = 0
		var indicator_radius: float = brush_radius

		if demagnetizing and _secondary_lockout <= 0.0:
			_rmb_demag_stroke = true
			var vac_r: float = clampf(brush_radius * 0.85, 2.0, 3.8)
			var nozzle_world: Vector3 = camera.global_transform * Vector3(0.30, -0.22, -0.68)
			var vac_res: Dictionary = _sand_terrain.apply_vacuum_suction(hit_pos, vac_r, delta, 4.8 * raise_speed_multiplier)
			mode = 2
			indicator_radius = vac_r
			_vm_state = 2
			_vm_demag_timer = 0.16
			_sand_terrain.update_vacuum_visual(true, hit_pos, nozzle_world, vac_r)
			if int(vac_res.get("demagnetized_count", 0)) > 0:
				sand_demagnetized.emit(hit_pos)
				if _demag_sfx_cooldown <= 0.0:
					_demag_sfx_cooldown = 0.18
					if _sound_manager != null:
						_sound_manager.play_demagnetize()
			if _sound_manager != null:
				_set_magnetize_audio(false)
				_set_vacuum_audio(true, 1.0 if bool(vac_res.get("modified", false)) else 0.45)
		else:
			_stop_vacuum_fx()
			if cur_sculpt_mode == 0:
				indicator_radius = fine_brush_radius if shape == 2 else 1.2
				if shape != 2 and _primary_lockout <= 0.0 and _tool_action_just_pressed("sculpt_raise"):
					_begin_sculpt_drag(hit_pos, forward)
					_step_sculpt_drag(origin, forward, delta)
					return
				if shape == 2 and raising and _primary_lockout <= 0.0:
					_sand_terrain.apply_brush_raise(hit_pos, fine_brush_radius, delta, 4.6 * raise_speed_multiplier)
					mode = 1
					_vm_state = 1
					sand_raised.emit(hit_pos)
					if _sound_manager != null:
						var h_norm: float = clampf(_sand_terrain.get_height_at_world_pos(hit_pos) / 6.0, 0.0, 1.0)
						_set_magnetize_audio(true, 1.0, h_norm)
				elif _sound_manager != null:
					_set_magnetize_audio(false)
			elif raising:
				var raised_any: bool = _sand_terrain.apply_brush_raise(hit_pos, brush_radius, delta, 5.4 * raise_speed_multiplier)
				if raised_any:
					mode = 1
					_vm_state = 1
					sand_raised.emit(hit_pos)
					if _sound_manager != null:
						var h_norm: float = clampf(_sand_terrain.get_height_at_world_pos(hit_pos) / 6.0, 0.0, 1.0)
						_set_magnetize_audio(true, 1.0, h_norm)
				else:
					mode = 3
					_vm_state = 3
					if _sound_manager != null:
						_set_magnetize_audio(true, 0.2, 0.0)
			else:
				if _sound_manager != null:
					_set_magnetize_audio(false)

		_sand_terrain.update_brush_indicator(true, hit_pos, indicator_radius, mode)
	else:
		_set_prompt("")
		_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
		if _sound_manager != null:
			_set_magnetize_audio(false)


func _update_camera_feel(delta: float) -> void:
	var target_eye_y: float = _crouch_head_y if (_is_sliding or _is_crouching) else _base_head_y
	head.position.y = lerpf(head.position.y, target_eye_y, clampf(12.0 * delta, 0.0, 1.0))

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	var fov_t: float = clampf((horiz_speed - 9.0) / 11.0, 0.0, 1.0)
	var target_fov: float = lerpf(75.0, 88.0, fov_t) + _cam_kick_fov
	camera.fov = lerpf(camera.fov, target_fov, clampf(8.0 * delta, 0.0, 1.0))
	camera.position = Vector3.ZERO
	_cam_kick_fov = move_toward(_cam_kick_fov, 0.0, 26.0 * delta)
	_cam_kick_pitch = move_toward(_cam_kick_pitch, 0.0, 1.6 * delta)
	_cam_kick_roll = move_toward(_cam_kick_roll, 0.0, 2.4 * delta)
	camera.rotation.x = _cam_kick_pitch
	camera.rotation.z = _cam_kick_roll


func _setup_viewmodel() -> void:
	_emitter_rig = Node3D.new()
	_emitter_rig.name = "EmitterRig"
	_emitter_rig.position = Vector3(0.34, -0.26, -0.52)
	camera.add_child(_emitter_rig)

	var body_mat: StandardMaterial3D = StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.14, 0.17, 0.21)
	body_mat.metallic = 0.78
	body_mat.roughness = 0.36

	var chassis: MeshInstance3D = MeshInstance3D.new()
	var ch_mesh: BoxMesh = BoxMesh.new()
	ch_mesh.size = Vector3(0.09, 0.08, 0.28)
	ch_mesh.material = body_mat
	chassis.mesh = ch_mesh
	chassis.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_emitter_rig.add_child(chassis)

	for side_x: float in [-0.045, 0.045]:
		var prong: MeshInstance3D = MeshInstance3D.new()
		var p_mesh: BoxMesh = BoxMesh.new()
		p_mesh.size = Vector3(0.022, 0.028, 0.14)
		p_mesh.material = body_mat
		prong.mesh = p_mesh
		prong.position = Vector3(side_x, 0.015, -0.17)
		prong.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_emitter_rig.add_child(prong)

	_vm_core_mat = StandardMaterial3D.new()
	_vm_core_mat.albedo_color = Color(0.24, 0.88, 1.0)
	_vm_core_mat.emission_enabled = true
	_vm_core_mat.emission = Color(0.24, 0.88, 1.0)
	_vm_core_mat.emission_energy_multiplier = 1.6

	var core: MeshInstance3D = MeshInstance3D.new()
	var c_mesh: SphereMesh = SphereMesh.new()
	c_mesh.radius = 0.032
	c_mesh.height = 0.064
	c_mesh.material = _vm_core_mat
	core.mesh = c_mesh
	core.position = Vector3(0.0, 0.02, -0.15)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_emitter_rig.add_child(core)

	_vm_ring = MeshInstance3D.new()
	var r_mesh: TorusMesh = TorusMesh.new()
	r_mesh.inner_radius = 0.048
	r_mesh.outer_radius = 0.058
	r_mesh.material = _vm_core_mat
	_vm_ring.mesh = r_mesh
	_vm_ring.position = Vector3(0.0, 0.02, -0.17)
	_vm_ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	_vm_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_emitter_rig.add_child(_vm_ring)

	_held_item_mount = Node3D.new()
	_held_item_mount.name = "HeldItemMount"
	_held_item_mount.position = Vector3(0.32, -0.24, -0.48)
	_held_item_mount.visible = false
	camera.add_child(_held_item_mount)

	_build_shoulder_cannon()


func set_primary_lockout(sec: float = 0.15) -> void:
	_primary_lockout = maxf(_primary_lockout, sec)


func set_custom_held_item(active: bool, visual_node: Node3D = null, prompt_text: String = "") -> void:
	if _held_item_mount != null:
		for child: Node in _held_item_mount.get_children():
			child.queue_free()
	custom_item_equipped = active
	_custom_item_prompt = prompt_text if active else ""
	if active:
		if _push_pull != null:
			_push_pull.reset(_sand_terrain, _sound_manager)
		_stop_vacuum_fx()
		_end_magnetic_lift()
		_release_held_chunk(false)
		_cancel_vector_drag()
		_rmb_demag_stroke = false
		_is_slicing = false
		_slice_valid = false
		_clear_highlight()
		if _sand_terrain != null:
			_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
			_sand_terrain.update_slice_preview(false, Vector3.ZERO, 0.0, 1.0)
		_held_equip_anim = 1.0
		_held_use_recoil = 0.0
		if visual_node != null and _held_item_mount != null:
			_disable_shadows_recursive(visual_node)
			_held_item_mount.add_child(visual_node)
	else:
		_set_prompt("")


func play_held_item_use_anim() -> void:
	_held_use_recoil = 1.0


func _disable_shadows_recursive(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c: Node in node.get_children():
		_disable_shadows_recursive(c)


func _update_viewmodel(delta: float) -> void:
	if _emitter_rig == null:
		return
	var active_device: bool = brush_enabled or lift_enabled
	_emitter_rig.visible = active_device and not custom_item_equipped

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and not _is_sliding and horiz_speed > 0.5:
		_vm_bob_time += delta * (7.0 + horiz_speed * 0.45)

	var bob_x: float = sin(_vm_bob_time) * 0.008 if (is_on_floor() and not _is_sliding and horiz_speed > 0.5) else 0.0
	var bob_y: float = absf(cos(_vm_bob_time)) * 0.010 if (is_on_floor() and not _is_sliding and horiz_speed > 0.5) else 0.0

	if _held_item_mount != null:
		_held_item_mount.visible = custom_item_equipped
		if custom_item_equipped:
			_held_equip_anim = move_toward(_held_equip_anim, 0.0, 5.5 * delta)
			_held_use_recoil = move_toward(_held_use_recoil, 0.0, 6.5 * delta)
			var roll_t: float = deg_to_rad(10.0) if _is_sliding else 0.0
			_held_item_mount.position = Vector3(
				0.32 + bob_x,
				-0.24 + bob_y - 0.22 * _held_equip_anim,
				-0.48 - 0.12 * _held_use_recoil
			)
			_held_item_mount.rotation = Vector3(0.25 * _held_use_recoil, 0.0, roll_t)

	_update_shoulder_cannon(delta)

	if not _emitter_rig.visible:
		return

	var target_pos: Vector3 = Vector3(0.34 + bob_x, -0.26 + bob_y, -0.52)
	var target_pitch: float = 0.0
	var target_roll: float = deg_to_rad(12.0) if _is_sliding else 0.0
	var ring_spin: float = 1.6
	var col: Color = Color(0.24, 0.85, 0.96)
	var energy: float = 1.4

	match _vm_state:
		1:
			target_pos += Vector3(0.0, 0.015, -0.04)
			target_pitch = 0.12
			ring_spin = 9.0
			col = Color(0.28, 0.96, 1.0)
			energy = 3.2
		2:
			target_pos += Vector3(0.0, -0.01, 0.03)
			target_pitch = -0.14
			ring_spin = -7.5
			col = Color(1.0, 0.40, 0.20)
			energy = 3.0
		3:
			col = Color(0.95, 0.72, 0.25)
			energy = 1.2
			ring_spin = 0.8
		4:
			target_pos += Vector3(0.0, clampf(_vm_lift_tilt * 0.16, -0.06, 0.08), -0.03)
			target_pitch = _vm_lift_tilt
			ring_spin = 11.0
			col = Color(0.38, 0.92, 1.0)
			energy = 3.5

	var s: float = clampf(14.0 * delta, 0.0, 1.0)
	_emitter_rig.position = _emitter_rig.position.lerp(target_pos, s)
	_emitter_rig.rotation.x = lerpf(_emitter_rig.rotation.x, target_pitch, s)
	_emitter_rig.rotation.z = lerpf(_emitter_rig.rotation.z, target_roll, s)

	if _vm_ring != null:
		_vm_ring.rotate_z(ring_spin * delta)
	if _vm_core_mat != null:
		_vm_core_mat.albedo_color = col
		_vm_core_mat.emission = col
		_vm_core_mat.emission_energy_multiplier = lerpf(_vm_core_mat.emission_energy_multiplier, energy, s)


func _stop_vacuum_fx(keep_vacuum_audio: bool = false) -> void:
	if _sand_terrain != null:
		_sand_terrain.update_vacuum_visual(false, Vector3.ZERO, Vector3.ZERO, 1.0)
	if _sound_manager != null and not keep_vacuum_audio:
		_set_vacuum_audio(false)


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


func _set_highlighted_chunk(chunk: MagnetSandChunk) -> void:
	if _highlighted_chunk != chunk:
		_clear_highlight()
		_highlighted_chunk = chunk
		_highlighted_chunk.set_highlighted(true)
	if push_pull_enabled:
		_set_prompt("[Q] 推 · [E] 吸 · [右键] 消磁还砂")
	elif chunk.absorbed_energy >= 0.25:
		_set_prompt("[按住 E 抓起🔥吸能高爆砖] · [右键 消磁还砂]")
	else:
		_set_prompt("[按住 E 磁力抓举] · [右键 消磁还砂]")


func _grab_chunk(chunk: MagnetSandChunk, dist: float) -> void:
	_clear_highlight()
	_held_chunk = chunk
	_hold_distance = clampf(dist, 2.8, 10.5)
	_held_chunk.set_held(true, self)


func _release_held_chunk(launch: bool, forward: Vector3 = Vector3.FORWARD) -> void:
	if _held_chunk == null:
		return
	if is_instance_valid(_held_chunk):
		_held_chunk.set_held(false, self)
		if launch:
			var aim_dir: Vector3 = forward.normalized()
			if aim_dir.length_squared() < 0.001:
				aim_dir = Vector3.FORWARD
			var base_throw_speed: float = 25.0 * throw_speed_multiplier
			var p_vel: Vector3 = velocity
			var p_fwd: float = p_vel.dot(aim_dir)
			var p_lat: Vector3 = p_vel - aim_dir * p_fwd
			var eff_fwd: float = clampf(p_fwd, -3.5, 30.0)
			var launch_vel: Vector3 = aim_dir * maxf(base_throw_speed + eff_fwd, 14.0) + p_lat * 0.40 + Vector3(0.0, 1.8 + maxf(p_vel.y, 0.0) * 0.45, 0.0)
			var launch_spd: float = launch_vel.length()
			var speed_ratio: float = launch_spd / maxf(base_throw_speed, 1.0)
			var kinetic_mult: float = clampf(1.0 + maxf(speed_ratio * speed_ratio - 1.0, 0.0) * 0.72, 1.0, 3.2)
			var is_sonic: bool = launch_spd >= base_throw_speed + 11.5
			_held_chunk.linear_velocity = launch_vel
			last_chunk_launch_info = {
				"launch_speed": launch_spd,
				"base_throw_speed": base_throw_speed,
				"player_speed": p_vel.length(),
				"kinetic_mult": kinetic_mult,
				"is_sonic": is_sonic,
				"absorbed_energy": _held_chunk.absorbed_energy,
				"is_powered": _held_chunk.is_powered_chunk,
			}
			_held_chunk.mark_launched(chunk_damage_multiplier, kinetic_mult, is_sonic)
			if is_sonic:
				var fx_p: Node = get_tree().current_scene if get_tree() != null and get_tree().current_scene != null else get_parent()
				if fx_p != null:
					ArenaVFX.spawn_shockwave_ring(fx_p, _held_chunk.global_position, 2.4, Color(0.42, 0.96, 1.0), 0.24)
				if _sound_manager != null:
					_sound_manager.play_armor_break()
	_held_chunk = null


func get_aim_ray(max_dist: float = 28.0) -> Dictionary:
	var origin: Vector3 = camera.global_position
	var forward: Vector3 = -camera.global_transform.basis.z
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + forward * max_dist)
	query.exclude = [get_rid()]
	query.collision_mask = 3
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	return {
		"origin": origin,
		"forward": forward,
		"hit": hit,
	}


func apply_external_knockback(impulse: Vector3) -> void:
	velocity.x += impulse.x
	velocity.z += impulse.z
	velocity.y = maxf(velocity.y, impulse.y)


func _set_highlighted_construct(construct: MagnetConstruct) -> void:
	if _highlighted_construct == construct:
		return
	_clear_highlight()
	_highlighted_construct = construct
	_highlighted_construct.set_highlighted(true)
	_set_prompt("[右键] 消磁崩解：硬边磁墙/磁坡")


func _clear_highlight() -> void:
	var had_any: bool = false
	if _highlighted_block != null:
		had_any = true
		if is_instance_valid(_highlighted_block):
			_highlighted_block.set_highlighted(false)
		_highlighted_block = null
	if _highlighted_chunk != null:
		had_any = true
		if is_instance_valid(_highlighted_chunk):
			_highlighted_chunk.set_highlighted(false)
		_highlighted_chunk = null
	if _highlighted_construct != null:
		had_any = true
		if is_instance_valid(_highlighted_construct):
			_highlighted_construct.set_highlighted(false)
		_highlighted_construct = null
	if had_any:
		_set_prompt("")


func _get_sculpt_mode() -> int:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		return int(gs.get("sculpt_mode"))
	return 0


func _get_sculpt_shape() -> int:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		return int(gs.get("sculpt_shape"))
	return 0


func _cancel_vector_drag() -> void:
	var was_dragging := _vec_drag_kind != VEC_DRAG_NONE
	_vec_drag_kind = VEC_DRAG_NONE
	_vec_points.clear()
	_vec_ground_b = Vector3.ZERO
	_vec_ledge_snapped = false
	_vec_target_top_y = 0.0
	_vec_last_is_pillar = false
	_stroke_total_time = 0.0
	_stroke_peak_height = 0.0
	if was_dragging and _sand_terrain != null and is_instance_valid(_sand_terrain):
		_sand_terrain.clear_vector_preview()
		_sand_terrain.clear_sculpt_preview()


func _project_to_locked_plane(origin: Vector3, forward: Vector3, plane_y: float, fallback_dist: float = 8.0) -> Vector3:
	var raw_pos: Vector3
	if forward.y < -0.025:
		var t: float = clampf((plane_y - origin.y) / forward.y, 0.25, ray_length * 1.15)
		raw_pos = origin + forward * t
	else:
		var fwd_xz: Vector2 = Vector2(forward.x, forward.z)
		var dir_xz: Vector2 = fwd_xz.normalized() if fwd_xz.length_squared() > 0.0001 else _vec_cam_fwd_xz
		raw_pos = Vector3(origin.x + dir_xz.x * fallback_dist, plane_y, origin.z + dir_xz.y * fallback_dist)
	raw_pos.y = plane_y
	if _sand_terrain != null:
		raw_pos = _sand_terrain.clamp_world_pos_to_bounds(raw_pos, 0.25)
		raw_pos.y = _sand_terrain.get_height_at_world_pos(raw_pos)
	return raw_pos


func _clamp_vector_endpoint(target_pos: Vector3, max_span: float) -> Vector3:
	var out: Vector3 = target_pos
	var dx: float = out.x - _vec_start_world.x
	var dz: float = out.z - _vec_start_world.z
	var flat_len: float = sqrt(dx * dx + dz * dz)
	if flat_len > max_span and flat_len > 0.001:
		var s: float = max_span / flat_len
		out.x = _vec_start_world.x + dx * s
		out.z = _vec_start_world.z + dz * s
	if _sand_terrain != null:
		out = _sand_terrain.clamp_world_pos_to_bounds(out, 0.25)
		out.y = _sand_terrain.get_height_at_world_pos(out)
	return out


func _append_vector_point_if_far(pt: Vector3) -> void:
	if _vec_points.is_empty():
		_vec_points.append(pt)
		return
	var last_pt: Vector3 = _vec_points[_vec_points.size() - 1]
	var dist_xz: float = Vector2(pt.x - last_pt.x, pt.z - last_pt.z).length()
	if dist_xz >= 0.75 and _vec_points.size() < 28:
		_vec_points.append(pt)


func _begin_sculpt_drag(hit_pos: Vector3, forward: Vector3) -> void:
	_cancel_vector_drag()
	_vec_drag_kind = VEC_DRAG_SCULPT
	_vec_start_world = hit_pos
	_vec_end_world = hit_pos
	_vec_ground_b = hit_pos
	_vec_points = PackedVector3Array([hit_pos])
	_vec_ledge_snapped = false
	_vec_target_top_y = hit_pos.y + 2.4
	_vec_last_is_pillar = false
	var f2: Vector2 = Vector2(forward.x, forward.z)
	_vec_cam_fwd_xz = f2.normalized() if f2.length_squared() > 0.0001 else Vector2(0.0, -1.0)
	_stroke_total_time = 0.0
	_stroke_peak_height = 0.0
	if _sand_terrain != null:
		_sand_terrain.begin_sculpt_preview()


func _step_sculpt_drag(origin: Vector3, forward: Vector3, delta: float) -> void:
	if _vec_drag_kind != VEC_DRAG_SCULPT or _sand_terrain == null:
		return
	_stroke_total_time += clampf(delta, 0.001, 0.1)
	var shape: int = _get_sculpt_shape()
	if forward.y < -0.055:
		_vec_ground_b = _clamp_vector_endpoint(_project_to_locked_plane(origin, forward, _vec_start_world.y), 16.0)

	var d_hor: float = maxf(Vector2(_vec_ground_b.x - origin.x, _vec_ground_b.z - origin.z).length(), 1.5)
	var fwd_h: float = maxf(Vector2(forward.x, forward.z).length(), 0.001)
	var aim_y_at_b: float = origin.y + (forward.y / fwd_h) * d_hor

	_vec_ledge_snapped = false
	if shape == 1:
		var snap_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + forward * ray_length, 3, [get_rid()])
		var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		var snap_hit: Dictionary = space_state.intersect_ray(snap_query)
		var col: Object = snap_hit.get("collider")
		if not snap_hit.is_empty() and not (col is CharacterBody3D) and not (col is RigidBody3D):
			var rh: Vector3 = snap_hit.get("position", Vector3.ZERO)
			var ledge_offset: Vector2 = Vector2(rh.x - _vec_start_world.x, rh.z - _vec_start_world.z)
			var dist_xz: float = ledge_offset.length()
			if rh.y >= _vec_start_world.y + 0.65 and dist_xz >= 1.2 and dist_xz <= 16.0:
				_vec_ledge_snapped = true
				_vec_end_world = Vector3(rh.x, _vec_start_world.y, rh.z)
				var dir_xz: Vector2 = ledge_offset.normalized()
				var probe: Vector3 = rh + Vector3(dir_xz.x * 0.45, 0.0, dir_xz.y * 0.45)
				var top_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
					probe + Vector3.UP * 2.6, probe - Vector3.UP * 0.15, 3, [get_rid()]
				)
				var top_hit: Dictionary = space_state.intersect_ray(top_query)
				var top_pos: Vector3 = top_hit.get("position", Vector3.ZERO)
				var top_normal: Vector3 = top_hit.get("normal", Vector3.UP)
				if not top_hit.is_empty() and top_normal.y >= 0.72 and top_pos.y > rh.y and top_pos.y <= _vec_start_world.y + 5.8:
					_vec_target_top_y = top_pos.y
				else:
					_vec_target_top_y = clampf(rh.y, _vec_start_world.y + 0.65, _vec_start_world.y + 5.6)

	if not _vec_ledge_snapped:
		_vec_end_world = _vec_ground_b
		if forward.y < -0.055:
			_append_vector_point_if_far(_vec_ground_b)

	var stroke_pts: PackedVector3Array = _vec_points.duplicate()
	if stroke_pts.is_empty() or Vector2(_vec_end_world.x - stroke_pts[-1].x, _vec_end_world.z - stroke_pts[-1].z).length() > 0.25:
		stroke_pts.append(_vec_end_world)

	match shape:
		0:
			var wall_h: float = clampf(maxf(2.4, aim_y_at_b - _vec_start_world.y), 2.4, 5.2)
			var res: Dictionary = _sand_terrain.preview_sculpt_wall(stroke_pts, wall_h, 0.85, 1.45)
			_vec_last_is_pillar = bool(res.get("is_pillar", false))
			_vec_target_top_y = _vec_start_world.y + wall_h
			_stroke_peak_height = float(res.get("peak_add", wall_h))
			_set_prompt("[%s · 高 %.1fm] 松手生成 · 滚轮切 磁坡/细笔刷 · [右键 取消]" % ["磁柱" if _vec_last_is_pillar else "磁墙", wall_h])
		1:
			var top_y: float
			if _vec_ledge_snapped:
				top_y = _vec_target_top_y
			else:
				var span: float = Vector2(_vec_end_world.x - _vec_start_world.x, _vec_end_world.z - _vec_start_world.z).length()
				var default_rise: float = clampf(span * 0.62, 1.0, 4.4)
				top_y = clampf(maxf(_vec_start_world.y + default_rise, aim_y_at_b), _vec_start_world.y + 0.85, _vec_start_world.y + 5.5)
			_vec_target_top_y = top_y
			var res: Dictionary = _sand_terrain.preview_sculpt_ramp(_vec_start_world, _vec_end_world, top_y, 1.65)
			_vec_last_is_pillar = false
			_stroke_peak_height = float(res.get("peak_add", top_y - _vec_start_world.y))
			_set_prompt("[磁坡 · 高 %.1fm%s] 起点贴地 · 滚轮切 磁墙/细笔刷 · [右键 取消]" % [_stroke_peak_height, " · 已吸附高台" if _vec_ledge_snapped else ""])
		_:
			var res: Dictionary = _sand_terrain.preview_sculpt_wire(stroke_pts, 0.32, 0.62)
			_vec_last_is_pillar = false
			_vec_target_top_y = _vec_start_world.y + 0.32
			_stroke_peak_height = float(res.get("peak_add", 0.32))
			_set_prompt("[细砂线预览] 松手铺设导线 · 滚轮切 磁墙/磁坡 · [右键 取消]")

	_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)

	_vm_state = 1
	if _sound_manager != null:
		_set_magnetize_audio(true, 0.55, clampf(_stroke_peak_height / 5.5, 0.0, 1.0))


func _begin_trench_drag(hit_pos: Vector3) -> void:
	_cancel_vector_drag()
	_vec_drag_kind = VEC_DRAG_TRENCH
	_vec_start_world = hit_pos
	_vec_end_world = hit_pos
	_vec_points = PackedVector3Array([hit_pos])


func _step_trench_drag(origin: Vector3, forward: Vector3) -> void:
	if _sand_terrain == null:
		return
	var cursor: Vector3 = _clamp_vector_endpoint(_project_to_locked_plane(origin, forward, _vec_start_world.y), 14.0)
	_vec_end_world = cursor
	_append_vector_point_if_far(cursor)
	var trench_hw: float = clampf(brush_radius * 0.52, 0.9, 2.4)
	_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
	_sand_terrain.update_vector_trench_preview(_vec_points, 2.0, trench_hw)
	_vm_state = 2
	_set_prompt("[右键拖拽挖槽] 松手挖出战壕/陷坑 · [左键 取消]")


func _commit_vector_drag() -> void:
	var drag_kind: int = _vec_drag_kind
	if drag_kind == VEC_DRAG_NONE:
		return
	var start_pos: Vector3 = _vec_start_world
	var trench_pts: PackedVector3Array = _vec_points.duplicate()
	if drag_kind == VEC_DRAG_SCULPT:
		_vec_drag_kind = VEC_DRAG_NONE
		_vec_points.clear()
		_vec_ground_b = Vector3.ZERO
		_vec_ledge_snapped = false
		_vec_target_top_y = 0.0
		_vec_last_is_pillar = false
		_stroke_total_time = 0.0
		_stroke_peak_height = 0.0
		if _sand_terrain == null:
			return
		_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
		var commit_res: Dictionary = _sand_terrain.commit_sculpt_preview(false)
		if commit_res.get("ok", false):
			sand_raised.emit(start_pos)
			if _sound_manager != null:
				if _sound_manager.has_method("play_deploy"):
					_sound_manager.play_deploy()
				else:
					_sound_manager.play_pulverize()
		return

	_cancel_vector_drag()

	if _sand_terrain == null:
		return

	if drag_kind == VEC_DRAG_TRENCH:
		var trench_hw: float = clampf(brush_radius * 0.52, 0.9, 2.4)
		var res_t: Dictionary = _sand_terrain.rasterize_vector_trench(trench_pts, 2.0, trench_hw)
		if res_t.get("ok", false):
			sand_demagnetized.emit(start_pos)
			if _sound_manager != null:
				_sound_manager.play_demagnetize()


func _pop_entities_onto_construct(a: Vector3, b: Vector3, rad_pad: float, min_lift_y: float) -> void:
	var a2: Vector2 = Vector2(a.x, a.z)
	var b2: Vector2 = Vector2(b.x, b.z)
	var p2: Vector2 = Vector2(global_position.x, global_position.z)
	if _seg_dist_xz(p2, a2, b2) <= rad_pad:
		global_position.y = maxf(global_position.y, a.y + min_lift_y * 0.4)
		velocity.y = maxf(velocity.y, 2.4)
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for e: Node in tree.get_nodes_in_group("arena_enemies"):
		if e is Node3D and is_instance_valid(e) and not e.is_queued_for_deletion():
			var enemy: Node3D = e as Node3D
			var e2: Vector2 = Vector2(enemy.global_position.x, enemy.global_position.z)
			if _seg_dist_xz(e2, a2, b2) <= rad_pad:
				enemy.global_position.y = maxf(enemy.global_position.y, a.y + min_lift_y * 0.5)


func _seg_dist_xz(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var len_sq: float = ab.length_squared()
	if len_sq < 0.0001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func get_vector_drag_debug_state() -> Dictionary:
	return {
		"drag_kind": _vec_drag_kind,
		"peak_height": _stroke_peak_height,
		"hold_time": _stroke_total_time,
		"start": _vec_start_world,
		"end": _vec_end_world,
		"sculpt_mode": _get_sculpt_mode(),
		"sculpt_shape": _get_sculpt_shape(),
		"ledge_snapped": _vec_ledge_snapped,
		"target_top_y": _vec_target_top_y,
		"is_pillar": _vec_last_is_pillar,
		"fine_brush_radius": fine_brush_radius,
	}


# --- Left shoulder kinetic cannon -------------------------------------------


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


func trigger_shoulder_recoil(power: float) -> void:
	var p: float = clampf(power, 0.0, 1.0)
	_shoulder_recoil = clampf(0.65 + p * 0.65, 0.65, 1.30)
	_shoulder_idle = 0.62
	_cam_kick_fov = 2.5 + p * 2.5
	_cam_kick_pitch = 0.012 + p * 0.022
	_cam_kick_roll = randf_range(-0.012, 0.012)


func _update_kinetic_meter(delta: float) -> void:
	if not push_pull_enabled:
		return
	if _push_pull == null:
		# Created here so the HUD can read kinetic/cooldown state before the
		# first trigger pull instead of staying frozen at zero.
		_push_pull = ArenaPushPull.new()
	var horiz: float = Vector2(velocity.x, velocity.z).length()
	var span: float = maxf(ArenaPhysicsConfig.kinetic_max_speed - ArenaPhysicsConfig.kinetic_min_speed, 0.1)
	var raw: float = clampf((horiz - ArenaPhysicsConfig.kinetic_min_speed) / span, 0.0, 1.0)
	if _is_sliding:
		raw = clampf(raw * 1.15 + 0.12, 0.0, 1.0)
	if raw >= _kinetic_meter:
		_kinetic_meter = lerpf(_kinetic_meter, raw, minf(1.0, 10.0 * delta))
	else:
		_kinetic_meter = move_toward(_kinetic_meter, raw, ArenaPhysicsConfig.kinetic_decay_rate * delta)

	_charge_ratio = _push_pull.charge_ratio
	_is_charging_cannon = _push_pull.is_charging
	_wave_ready = _charge_ratio >= ArenaPhysicsConfig.sand_wave_charge_threshold
	_cannon_cooldown_ratio = _push_pull.cooldown_ratio()
	if _sound_manager != null:
		_sound_manager.set_cannon_charge_loop(_is_charging_cannon, _charge_ratio, _kinetic_meter)
	kinetic_state_changed.emit(
		_kinetic_meter, _charge_ratio, _is_charging_cannon, _wave_ready,
		_cannon_cooldown_ratio, get_effective_charge_duration()
	)


func _update_shoulder_cannon(delta: float) -> void:
	if _shoulder_rig == null:
		return
	_shoulder_idle = maxf(0.0, _shoulder_idle - delta)
	var armed: bool = push_pull_enabled and not custom_item_equipped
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
