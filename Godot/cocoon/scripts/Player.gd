class_name Player
extends CharacterBody3D

signal brush_radius_changed(new_radius: float)
signal mouse_capture_changed(is_captured: bool)
signal target_prompt_changed(prompt_text: String)
signal speed_changed(speed: float, is_sliding: bool)
signal reset_requested
signal jumped(from_position: Vector3, horizontal_speed: float)
signal sand_raised(at_position: Vector3)
signal sand_demagnetized(at_position: Vector3)
signal sand_lifted(anchor: Vector3, peak_height: float)

@export var move_speed: float = 6.8
@export var sprint_speed: float = 10.5
@export var max_slide_speed: float = 21.0
@export var jump_velocity: float = 7.4
@export_range(0.0, 0.25, 0.01) var coyote_time: float = 0.10
@export_range(0.0, 0.25, 0.01) var jump_buffer_time: float = 0.12
@export var gravity: float = 18.0
@export var mouse_sensitivity: float = 0.0022

@export var ground_accel: float = 38.0
@export var ground_friction: float = 26.0
@export var overspeed_friction: float = 14.0
@export var slide_friction_coeff: float = 0.22
@export var air_accel: float = 11.0
@export var air_drag: float = 0.35

@export var min_brush_radius: float = 1.5
@export var max_brush_radius: float = 6.0
@export var brush_radius_step: float = 0.25
@export var ray_length: float = 28.0
@export var interact_length: float = 16.0

@export var sand_terrain_path: NodePath
@export var brush_enabled: bool = true
@export var lift_enabled: bool = true
@export var lift_drag_sensitivity: float = 6.2

var brush_radius: float = 3.0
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

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D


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

	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_CAPTURED)
	mouse_capture_changed.emit(true)
	brush_radius_changed.emit(brush_radius)


func set_sand_terrain(terrain: SandTerrain) -> void:
	_sand_terrain = terrain


func set_sound_manager(sound_mgr: SoundManager) -> void:
	_sound_manager = sound_mgr


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_toggle_mouse_capture()
		return

	if event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED:
			DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_CAPTURED)
			mouse_capture_changed.emit(true)
			return

	if event is InputEventMouseMotion and DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		rotate_y(-motion.relative.x * mouse_sensitivity)
		_pitch = clampf(_pitch - motion.relative.y * mouse_sensitivity, deg_to_rad(-85.0), deg_to_rad(85.0))
		head.rotation.x = _pitch
		return

	if brush_enabled and event.is_action_pressed("brush_increase"):
		_adjust_brush_radius(brush_radius_step)
	elif brush_enabled and event.is_action_pressed("brush_decrease"):
		_adjust_brush_radius(-brush_radius_step)
	elif event.is_action_pressed("reset_terrain"):
		reset_requested.emit()


func _physics_process(delta: float) -> void:
	if _demag_sfx_cooldown > 0.0:
		_demag_sfx_cooldown = maxf(_demag_sfx_cooldown - delta, 0.0)

	_handle_sand_safety_and_surface_momentum(delta)
	_handle_movement(delta)
	_handle_interaction_and_sculpting(delta)
	_update_camera_feel(delta)

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	speed_changed.emit(horiz_speed, _is_sliding)

	if _sound_manager != null:
		var slide_intensity: float = 0.0
		if is_on_floor() and (_is_sliding or horiz_speed > 11.0):
			slide_intensity = clampf((horiz_speed - 3.5) / 14.0, 0.0, 1.0)
		_sound_manager.set_slide_loop(slide_intensity, horiz_speed / max_slide_speed)

	if global_position.y < -8.0:
		respawn()


func respawn() -> void:
	global_position = _spawn_position
	rotation.y = _spawn_yaw
	velocity = Vector3.ZERO
	_is_sliding = false
	_is_crouching = false
	_was_on_floor = false
	_coyote_remaining = 0.0
	_jump_buffer_remaining = 0.0
	_last_uphill_vy = 0.0
	_end_magnetic_lift()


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
	var on_floor_now: bool = _was_on_floor
	var jump_pressed: bool = Input.is_action_just_pressed("jump")
	_jump_buffer_remaining = jump_buffer_time if jump_pressed else maxf(_jump_buffer_remaining - delta, 0.0)
	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var move_dir: Vector3 = (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	var crouch_held: bool = Input.is_key_pressed(KEY_C) or Input.is_key_pressed(KEY_CTRL)
	var current_speed: float = sprint_speed if Input.is_key_pressed(KEY_SHIFT) else move_speed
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

	if not on_floor_now:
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
			# True inclined-plane Newtonian mechanics with floor_constant_speed=true:
			# dv/dt = g*sin(theta) along slope dir - mu*g*cos(theta) kinetic friction
			var g_sin: float = slope_gravity.length()
			if g_sin > 0.001:
				var slope_xz: Vector3 = Vector3(slope_gravity.x, 0.0, slope_gravity.z)
				if slope_xz.length_squared() > 0.0001:
					horiz_vel += slope_xz.normalized() * (g_sin * delta)

			var friction_decel: float = slide_friction_coeff * gravity * floor_normal.y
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
				var target_vel: Vector3 = move_dir * run_speed_cap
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


func _handle_sand_safety_and_surface_momentum(delta: float) -> void:
	if _sand_terrain == null or not _sand_terrain.is_within_bounds(global_position):
		return

	var terrain_y: float = _sand_terrain.get_height_at_world_pos(global_position)
	var surf_vel: Vector3 = _sand_terrain.get_surface_velocity_at_world_pos(global_position)

	if global_position.y < terrain_y - 0.04:
		global_position.y = terrain_y + 0.02
		velocity.y = maxf(velocity.y, 0.0)

	# Rising magnetized sand imparts capped Newtonian upward momentum
	if surf_vel.y > 0.6 and global_position.y <= terrain_y + 0.35:
		velocity.y = maxf(velocity.y, minf(surf_vel.y, 14.5))

	# Collapsing loose sand pushes standing entities downslope
	if (surf_vel.x != 0.0 or surf_vel.z != 0.0) and global_position.y <= terrain_y + 0.45:
		velocity.x += surf_vel.x * 3.5 * delta
		velocity.z += surf_vel.z * 3.5 * delta


func _handle_interaction_and_sculpting(delta: float) -> void:
	if _sand_terrain == null:
		return

	if DisplayServer.mouse_get_mode() != DisplayServer.MOUSE_MODE_CAPTURED:
		_end_magnetic_lift()
		_clear_highlight()
		_set_prompt("")
		_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
		if _sound_manager != null:
			_sound_manager.set_magnetize_loop(false)
		return

	if _is_magnetic_lifting:
		if Input.is_action_pressed("interact"):
			var d_pitch: float = _pitch - _lift_last_pitch
			_lift_last_pitch = _pitch
			var drag_dy: float = d_pitch * lift_drag_sensitivity
			_lift_last_y = clampf(_lift_last_y + drag_dy, _lift_anchor_world.y - 2.5, _lift_anchor_world.y + 7.0)

			if absf(drag_dy) > 0.002:
				var peak_h: float = _sand_terrain.apply_magnetic_lift_step(drag_dy, delta)
				if drag_dy > 0.0:
					sand_lifted.emit(_lift_anchor_world, peak_h)
				if _sound_manager != null:
					_sound_manager.set_magnetize_loop(true, clampf(absf(drag_dy) * 12.0, 0.35, 1.0), clampf(peak_h / 6.0, 0.0, 1.0))
			else:
				if _sound_manager != null:
					_sound_manager.set_magnetize_loop(false)

			_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
			_sand_terrain.update_lift_visual(true, _lift_anchor_world, _lift_last_y)
			_set_prompt("[按住 E 上下拖动] 磁力拔高 / 压扁摊宽（质量守恒）")
			return
		else:
			_end_magnetic_lift()
			if _sound_manager != null:
				_sound_manager.set_magnetize_loop(false)

	var origin: Vector3 = camera.global_position
	var forward: Vector3 = -camera.global_transform.basis.z
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + forward * ray_length)
	query.exclude = [get_rid()]
	query.collision_mask = 3

	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		_clear_highlight()
		_set_prompt("")
		_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
		if _sound_manager != null:
			_sound_manager.set_magnetize_loop(false)
		return

	var collider: Object = hit.get("collider")
	var hit_pos: Vector3 = hit.get("position", Vector3.ZERO)
	var hit_dist: float = origin.distance_to(hit_pos)

	if collider is RustyBlock and hit_dist <= interact_length:
		var block: RustyBlock = collider as RustyBlock
		_set_highlighted_block(block)
		_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
		if _sound_manager != null:
			_sound_manager.set_magnetize_loop(false)
		if Input.is_action_just_pressed("interact"):
			block.pulverize(_sand_terrain)
			_clear_highlight()
			_set_prompt("")
			if _sound_manager != null:
				_sound_manager.play_pulverize()
		return

	_clear_highlight()

	if collider == _sand_terrain:
		var mound_h: float = _sand_terrain.get_height_at_world_pos(hit_pos)
		if lift_enabled and mound_h > 0.12:
			_set_prompt("[按住 E 上下拖动] 磁力拔高 / 压扁摊宽（质量守恒）")
			if Input.is_action_just_pressed("interact"):
				var res: Dictionary = _sand_terrain.begin_magnetic_lift(hit_pos)
				if res.get("ok", false):
					_is_magnetic_lifting = true
					_lift_anchor_world = res.get("anchor", hit_pos)
					_lift_last_pitch = _pitch
					_lift_last_y = _lift_anchor_world.y + 0.6
					_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
					_sand_terrain.update_lift_visual(true, _lift_anchor_world, _lift_last_y)
					_set_prompt("[按住 E 上下拖动] 磁力拔高 / 压扁摊宽（质量守恒）")
					return
		else:
			_set_prompt("")

		if not brush_enabled:
			_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
			return

		var raising: bool = Input.is_action_pressed("sculpt_raise")
		var demagnetizing: bool = Input.is_action_pressed("sculpt_demagnetize")
		var mode: int = 0

		if raising:
			mode = 1
			_sand_terrain.apply_brush_raise(hit_pos, brush_radius, delta)
			sand_raised.emit(hit_pos)
			if _sound_manager != null:
				var h_norm: float = clampf(_sand_terrain.get_height_at_world_pos(hit_pos) / 6.0, 0.0, 1.0)
				_sound_manager.set_magnetize_loop(true, 1.0, h_norm)
		elif demagnetizing:
			mode = 2
			if _sound_manager != null:
				_sound_manager.set_magnetize_loop(false)
			var count: int = _sand_terrain.apply_brush_demagnetize(hit_pos, brush_radius)
			if count > 0:
				sand_demagnetized.emit(hit_pos)
			if count > 0 and _demag_sfx_cooldown <= 0.0:
				_demag_sfx_cooldown = 0.14
				if _sound_manager != null:
					_sound_manager.play_demagnetize()
		else:
			if _sound_manager != null:
				_sound_manager.set_magnetize_loop(false)

		_sand_terrain.update_brush_indicator(true, hit_pos, brush_radius, mode)
	else:
		_set_prompt("")
		_sand_terrain.update_brush_indicator(false, Vector3.ZERO, brush_radius, 0)
		if _sound_manager != null:
			_sound_manager.set_magnetize_loop(false)


func _update_camera_feel(delta: float) -> void:
	var target_eye_y: float = _crouch_head_y if (_is_sliding or _is_crouching) else _base_head_y
	head.position.y = lerpf(head.position.y, target_eye_y, clampf(12.0 * delta, 0.0, 1.0))

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	var fov_t: float = clampf((horiz_speed - 9.0) / 11.0, 0.0, 1.0)
	var target_fov: float = lerpf(75.0, 88.0, fov_t)
	camera.fov = lerpf(camera.fov, target_fov, clampf(8.0 * delta, 0.0, 1.0))
	camera.position = Vector3.ZERO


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
