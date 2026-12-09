extends Player

const NetInput = preload("res://scripts/pvp/PvPInput.gd")
const NetworkTerrain = preload("res://scripts/pvp/PvPTerrainSync.gd")
const TEAM_COLORS := [Color(0.20, 0.83, 1.0), Color(1.0, 0.43, 0.16)]
const MAX_HEALTH := 100
const MAX_SHIELD := 50
const SHIELD_RECHARGE_DELAY := 4.5
const SHIELD_RECHARGE_RATE := 20.0
const SHIELD_BREAK_SECONDS := 0.65
const SHIELD_BREAK_MOVEMENT := 0.75

var slot := 0
var team := 0
var health := MAX_HEALTH
var shield: float = MAX_SHIELD
var shield_break_remaining := 0.0
var _shield_recharge_delay := 0.0
var connected := false
var is_bot := false
var local_view := false
var cannon_charge := 0.0
var cannon_cooldown := 0.0
var cannon_held := false
var wall_charges := 2
var wall_recharge := 0.0
var sculpt_cooldown := 0.0
var harden_cooldown := 0.0
var demag_cooldown := 0.0
var reversal_wall: VerticalMagneticWall
var reversal_velocity := Vector3.ZERO
var reversal_time := 0.0
var reversal_fire_buffer := 0.0
var fire_locked := false

var _floor_normal := Vector3.ZERO
var _move_axis := Vector2.ZERO
var _buttons := 0
var _body_mesh: MeshInstance3D
var _tether_line: MeshInstance3D
var _target_pos := Vector3.ZERO
var _target_yaw := 0.0


func _ready() -> void:
	kinetic_cannon_enabled = true
	enable_fall_respawn = false
	camera.current = false
	set_process_unhandled_input(false)
	set_physics_process(false)
	_base_head_y = head.position.y
	floor_max_angle = deg_to_rad(movement_config.floor_max_angle_deg)
	floor_snap_length = 0.25
	floor_stop_on_slope = false
	floor_constant_speed = false
	if DisplayServer.get_name() == "headless":
		return
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.38
	mesh.height = 1.8
	var tint := StandardMaterial3D.new()
	tint.albedo_color = TEAM_COLORS[team]
	tint.emission_enabled = true
	tint.emission = tint.albedo_color
	tint.emission_energy_multiplier = 0.25
	_body_mesh = MeshInstance3D.new()
	_body_mesh.mesh = mesh
	_body_mesh.material_override = tint
	_body_mesh.position.y = 0.9
	add_child(_body_mesh)


func set_local_view(is_local: bool) -> void:
	local_view = is_local
	if is_local and _body_mesh != null:
		_ensure_weapon_rig()
	update_visibility()


func reset_round(point: Vector3, yaw: float) -> void:
	teleport_to(point, yaw)
	_floor_normal = Vector3.ZERO
	_target_pos = point
	_target_yaw = yaw
	_pitch = -0.14
	head.rotation.x = _pitch
	health = MAX_HEALTH
	shield = MAX_SHIELD
	shield_break_remaining = 0.0
	_shield_recharge_delay = 0.0
	cannon_charge = 0.0
	cannon_cooldown = 0.0
	cannon_held = false
	wall_charges = MAX_VERTICAL_WALL_CHARGES
	wall_recharge = 0.0
	sculpt_cooldown = 0.0
	harden_cooldown = 0.0
	demag_cooldown = 0.0
	reversal_wall = null
	reversal_time = 0.0
	reversal_fire_buffer = 0.0
	fire_locked = false
	_buttons = 0
	_equipment_controller.detach(null)
	_kinetic_meter = 0.0
	update_visibility()


func update_visibility() -> void:
	collision_layer = 4 if health > 0 else 0
	if _body_mesh == null:
		return
	_body_mesh.visible = health > 0 and not local_view
	if local_view and health > 0:
		camera.make_current()


func simulate(command: Array, delta: float) -> void:
	_move_axis = command[1]
	rotation.y = command[2]
	_pitch = command[3]
	_buttons = command[4]
	if shield_break_remaining > 0.0:
		shield_break_remaining = maxf(0.0, shield_break_remaining - delta)
		var run_speed: float = movement_config.run_speed
		var ground_accel: float = movement_config.ground_accel
		var air_accel: float = movement_config.air_accel
		movement_config.run_speed = run_speed * SHIELD_BREAK_MOVEMENT
		movement_config.ground_accel = ground_accel * SHIELD_BREAK_MOVEMENT
		movement_config.air_accel = air_accel * SHIELD_BREAK_MOVEMENT
		_handle_movement(delta)
		movement_config.run_speed = run_speed
		movement_config.ground_accel = ground_accel
		movement_config.air_accel = air_accel
	else:
		_handle_movement(delta)
	_floor_normal = get_floor_normal() if _was_on_floor else Vector3.ZERO
	_update_kinetic_meter(delta)


func _movement_direction_input() -> Vector2:
	return _move_axis


func _movement_jump_pressed() -> bool:
	return bool(_buttons & NetInput.JUMP)


func _movement_slide_held() -> bool:
	return bool(_buttons & NetInput.SLIDE)


func _movement_floor_normal() -> Vector3:
	return _floor_normal


func _magnetic_pull_held() -> bool:
	return bool(_buttons & NetInput.TETHER)


func has_preset_magnetic_anchor(point: Vector3) -> bool:
	return (_sand_terrain as NetworkTerrain).is_tether_surface(point) \
		and absf(_sand_terrain.get_height_at_world_pos(point) - point.y) < 1.25


func view_origin() -> Vector3:
	return global_position + Vector3.UP * (1.16 if _is_crouching else 1.6)


func view_pitch() -> float:
	return _pitch


func view_direction() -> Vector3:
	return Basis.from_euler(Vector3(_pitch, rotation.y, 0.0)) * Vector3.FORWARD


func trace_aim(reach: float, mask: int = 3) -> Dictionary:
	var origin := view_origin()
	var query := PhysicsRayQueryParameters3D.create(origin, origin + view_direction() * reach, mask, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query)


func update_tether(command: Array) -> void:
	if not (int(command[4]) & NetInput.TETHER):
		_equipment_controller.detach(null)
		return
	if _equipment_controller.tethering or (_buttons & NetInput.TETHER):
		return
	# Aim comes from the command, using the current simulated position.
	rotation.y = command[2]
	_pitch = command[3]
	var hit := trace_aim(ArenaPhysicsConfig.mag_gun_range)
	if hit.get("collider") != _sand_terrain:
		return
	var raised := _sand_terrain.find_raised_magnet_pos(hit.position)
	if not raised.is_finite() and not has_preset_magnetic_anchor(hit.position):
		return
	restore_tether(hit.position)


func tether_anchor() -> Vector3:
	return _equipment_controller.anchor_pos if _equipment_controller.tethering else Vector3.INF


func restore_tether(anchor: Vector3) -> void:
	_equipment_controller.detach(null)
	if not anchor.is_finite():
		return
	var wall := (_sand_terrain as NetworkTerrain).get_wall_at(anchor)
	_equipment_controller.anchor_pos = anchor
	_equipment_controller.field_center = anchor
	_equipment_controller.tethering = true
	_equipment_controller.field_active = true
	_equipment_controller._magnetic_wall = weakref(wall) if wall != null else null


func commit_smart_stroke(at: Vector3, drag: Vector2i, strafe: float) -> bool:
	_smart_aim_ground = at
	_smart_default_intent = _get_smart_default_intent()
	_smart_intent = _smart_default_intent
	if absf(drag.x) > absf(drag.y) * SmartSculpt.AXIS_RATIO:
		_smart_axis_lock = SmartSculpt.SmartAxisLock.HORIZONTAL_ARC
		_smart_wall_curve = clampf(drag.x * SmartSculpt.WALL_DX_SENSITIVITY, -1.0, 1.0)
	else:
		_smart_axis_lock = SmartSculpt.SmartAxisLock.VERTICAL_RAMP
		_smart_height_offset = clampf(-drag.y * RAMP_MOUSE_SENSITIVITY,
			-RAMP_REVERSE_HEIGHT_MAX - RAMP_HEIGHT_MAX, RAMP_HEIGHT_MAX + RAMP_REVERSE_HEIGHT_MAX)
	var solution := _solve_smart_brush(strafe)
	_preview_smart_solution(solution)
	var result := _sand_terrain.commit_sculpt_preview(solution.get("immediate", false))
	_cancel_smart_brush()
	return result.ok


func can_wall_reverse() -> bool:
	if not ArenaPhysicsConfig.explosion_boost_enabled or reversal_time <= 0.0 \
			or not is_instance_valid(reversal_wall) or reversal_wall.is_queued_for_deletion() or reversal_wall.hardened:
		return false
	var chest := global_position + Vector3.UP * 0.8
	var reach := ArenaPhysicsConfig.explosion_boost_radius
	return reversal_wall.closest_point(chest).distance_squared_to(chest) <= reach * reach


func advance_shield(delta: float) -> void:
	var recharge_time := maxf(0.0, delta - _shield_recharge_delay)
	_shield_recharge_delay = maxf(0.0, _shield_recharge_delay - delta)
	shield = minf(MAX_SHIELD, shield + recharge_time * SHIELD_RECHARGE_RATE)


func apply_shrapnel_damage(damage: int) -> bool:
	if damage <= 0 or health <= 0:
		return false
	_shield_recharge_delay = SHIELD_RECHARGE_DELAY
	var had_shield := shield > 0.0
	var absorbed := minf(shield, damage)
	shield -= absorbed
	health = maxi(0, health - ceili(damage - absorbed))
	var broke := had_shield and shield <= 0.0
	if broke:
		velocity.x *= SHIELD_BREAK_MOVEMENT
		velocity.z *= SHIELD_BREAK_MOVEMENT
		shield_break_remaining = SHIELD_BREAK_SECONDS
	update_visibility()
	return broke


func eliminate() -> void:
	health = 0
	shield = 0.0
	shield_break_remaining = 0.0
	update_visibility()


func movement_state() -> Array:
	var flags := int(_was_on_floor) | (int(_on_mag_curve) << 1) | (int(_was_sliding) << 2) \
		| (int(_is_sliding) << 3) | (int(_is_crouching) << 4)
	return [_floor_normal, _surface_contact_normal, _surface_contact_pos, _smoothed_normal,
		PackedFloat32Array([flags, _coyote_remaining, _jump_buffer_remaining, _launch_grace_remaining,
			_slide_kick_cooldown, _boost_control_remaining, _kinetic_meter, _buttons, shield_break_remaining]),
		_surface_kind, tether_anchor()]


func restore_movement(row: Array, state: Array) -> void:
	global_position = row[1]
	velocity = row[2]
	rotation.y = row[3]
	_pitch = row[4]
	_floor_normal = state[0]
	_surface_contact_normal = state[1]
	_surface_contact_pos = state[2]
	_smoothed_normal = state[3]
	var values: PackedFloat32Array = state[4]
	var flags := int(values[0])
	_was_on_floor = bool(flags & 1)
	_on_mag_curve = bool(flags & 2)
	_was_sliding = bool(flags & 4)
	_is_sliding = bool(flags & 8)
	_is_crouching = bool(flags & 16)
	_coyote_remaining = values[1]
	_jump_buffer_remaining = values[2]
	_launch_grace_remaining = values[3]
	_slide_kick_cooldown = values[4]
	_boost_control_remaining = values[5]
	_kinetic_meter = values[6]
	_buttons = int(values[7])
	shield_break_remaining = values[8]
	_surface_kind = state[5]
	restore_tether(state[6])


func set_remote_target(row: Array) -> void:
	_target_pos = row[1]
	velocity = row[2]
	_target_yaw = row[3]
	_pitch = row[4]
	var anchor: Vector3 = row[9]
	if anchor != tether_anchor():
		restore_tether(anchor)


func render_remote(delta: float) -> void:
	var weight := 1.0 - exp(-20.0 * delta)
	global_position = global_position.lerp(_target_pos, weight)
	rotation.y = lerp_angle(rotation.y, _target_yaw, weight)
	_render_tether(tether_anchor())


func render_local(delta: float, visible_pitch: float) -> void:
	_update_camera_feel(delta)
	# Mouse look has no network round trip.
	head.rotation.x = visible_pitch + _cam_kick_pitch
	if _weapon_rig != null:
		_weapon_rig.update_rig(delta, true, _is_sliding, cannon_charge, cannon_held,
			_equipment_controller.tethering, _equipment_controller.tension)
	_render_tether(tether_anchor())


func render_authoritative() -> void:
	_render_tether(tether_anchor())


func _render_tether(anchor: Vector3) -> void:
	if not anchor.is_finite() or health <= 0:
		if _tether_line != null:
			_tether_line.hide()
		return
	if _tether_line == null:
		_tether_line = MeshInstance3D.new()
		_tether_line.mesh = CylinderMesh.new()
		_tether_line.mesh.top_radius = 0.035
		_tether_line.mesh.bottom_radius = 0.035
		_tether_line.mesh.height = 1.0
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = TEAM_COLORS[team]
		_tether_line.material_override = material
		add_child(_tether_line)
	var start := global_position + Vector3.UP * 1.07
	var span := anchor - start
	var length := span.length()
	if length < 0.1:
		_tether_line.hide()
		return
	_tether_line.show()
	_tether_line.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, span / length))
		.scaled_local(Vector3(1.0, length, 1.0)), start + span * 0.5)
