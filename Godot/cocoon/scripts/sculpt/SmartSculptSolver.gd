extends RefCounted

enum SmartIntent { LAUNCH_RAMP, CATCH_RAMP, ARC_WALL }
enum SmartAxisLock { NONE, VERTICAL_RAMP, HORIZONTAL_ARC }

const TAP_MAX_MS := 160
const HOLD_PROMOTE_MS := 140
const DEADZONE_PX := 18.0
const AXIS_RATIO := 1.25
const SWITCH_PX := 56.0
const SWITCH_FORCE_PX := 72.0
const SWITCH_RATIO := 1.60
const SWITCH_COOLDOWN_MS := 120

const CATCH_MAX_STEPS := 18
const CATCH_STEP_DT := 0.125
const CATCH_MIN_CLEARANCE := 2.2
const CATCH_MIN_AIR_ELAPSED := 0.18
const CATCH_S_TARGET := 0.72
const CATCH_S_POW_HEIGHT := 0.6416
const CATCH_S_SLOPE_COEFF := 0.0882
const CATCH_SLOPE_FORGIVENESS_RAD := deg_to_rad(10.0)
const CATCH_AUTO_HEIGHT_CAP := 6.8
const CATCH_MIN_HORIZ_SPEED := 2.5

const LAUNCH_HEIGHT_BASE := 1.6
const LAUNCH_HEIGHT_SPEED_K := 0.0042
const LAUNCH_HEIGHT_AUTO_CAP := 6.2
const LAUNCH_PITCH_BIAS_GAIN := 1.8
const LAUNCH_LEAD_TIME := 0.22

const WALL_CENTRIPETAL_BUDGET := 72.0
const WALL_MAX_TURN_RAD := deg_to_rad(135.0)
const WALL_MIN_ENGAGE_CURVE := 0.18
const WALL_DX_SENSITIVITY := 0.0068


static func should_use_catch_ramp(on_floor: bool, on_mag_curve: bool, tethering: bool, coyote: float, air_elapsed: float, clearance: float, vy: float) -> bool:
	return not on_floor and not on_mag_curve and not tethering and coyote <= 0.0 \
		and air_elapsed >= CATCH_MIN_AIR_ELAPSED and clearance >= CATCH_MIN_CLEARANCE and vy < 1.5


static func predict_ballistic_landing(p0: Vector3, v0: Vector3, g_air: float, terrain: SandTerrain, bound_margin: float = 3.5) -> Dictionary:
	if g_air <= 0.0 or not p0.is_finite() or not v0.is_finite():
		return {"valid": false, "t_land": 0.0, "p_land": p0, "v_land": v0, "clamped": false}
	var previous_gap := p0.y - terrain.get_height_at_world_pos(terrain.clamp_world_pos_to_bounds(p0, bound_margin))
	var t_land := 0.0
	for step in range(1, CATCH_MAX_STEPS + 1):
		var t := step * CATCH_STEP_DT
		var p := _ballistic_point(p0, v0, g_air, t)
		var ground := terrain.get_height_at_world_pos(terrain.clamp_world_pos_to_bounds(p, bound_margin))
		var gap := p.y - ground
		if gap <= 0.0:
			var fraction := previous_gap / (previous_gap - gap) if previous_gap > 0.0 else 0.0
			t_land = t - CATCH_STEP_DT * (1.0 - fraction)
			break
		previous_gap = gap
		if step == CATCH_MAX_STEPS:
			# Extend the ballistic solve using the last sampled ground elevation.
			var discriminant := v0.y * v0.y + 2.0 * g_air * (p0.y - ground)
			t_land = maxf(t, (v0.y + sqrt(maxf(discriminant, 0.0))) / g_air)
	var raw := _ballistic_point(p0, v0, g_air, t_land)
	var landing := terrain.clamp_world_pos_to_bounds(raw, bound_margin)
	landing.y = terrain.get_height_at_world_pos(landing)
	return {"valid": true, "t_land": t_land, "p_land": landing,
		"v_land": v0 - Vector3.UP * g_air * t_land,
		"clamped": Vector2(raw.x, raw.z).distance_squared_to(Vector2(landing.x, landing.z)) > 0.0001}


static func compute_catch_ramp(p0: Vector3, v0: Vector3, g_air: float, view_fwd: Vector3, terrain: SandTerrain, base_half_w: float, ramp_len: float, min_h: float, max_h: float, height_offset: float = 0.0) -> Dictionary:
	var landing := predict_ballistic_landing(p0, v0, g_air, terrain)
	if not landing.valid:
		return {"valid": false, "blocked_by_hardened": false}
	var v_land: Vector3 = landing.v_land
	var horizontal := Vector3(v_land.x, 0.0, v_land.z)
	var v_h := horizontal.length()
	var v_dn := maxf(-v_land.y, 0.0)
	var moving := v_h >= CATCH_MIN_HORIZ_SPEED
	var fwd := horizontal / v_h if moving else _flat_forward(view_fwd)
	var theta := clampf(atan2(v_dn, v_h) - CATCH_SLOPE_FORGIVENESS_RAD, deg_to_rad(14.0), deg_to_rad(36.0))
	var auto_height := tan(theta) / CATCH_S_SLOPE_COEFF if moving else clampf(5.5 + v_dn * 0.14, 5.5, max_h)
	auto_height = clampf(auto_height, min_h, CATCH_AUTO_HEIGHT_CAP)
	var height := clampf(auto_height + height_offset, min_h, max_h)
	var t_land: float = landing.t_land
	var half_w := clampf(base_half_w + 0.4 + clampf(t_land * 0.55, 0.0, 0.8), 2.6, 3.4)
	var d_crest := (1.0 - CATCH_S_TARGET) * (ramp_len - 0.35) if moving else 4.2
	var touch_time := _catch_touch_time(t_land, v_dn, g_air, height)
	var p_land: Vector3 = landing.p_land
	var touch := p_land - fwd * (v_h * (t_land - touch_time))
	var run := fwd * ramp_len
	var start := _fit_run(touch - fwd * d_crest, run, terrain, half_w + 1.1)
	var blocked := false
	for attempt in range(5):
		touch = start + fwd * d_crest
		blocked = terrain.is_hardened_at_world_pos(start, 2.0) or terrain.is_hardened_at_world_pos(touch, 2.0)
		if not blocked or attempt == 4:
			break
		start = _fit_run(start - fwd * 2.5, run, terrain, half_w + 1.1)
	var tip := start + run
	start.y = terrain.get_height_at_world_pos(start)
	tip.y = terrain.get_height_at_world_pos(tip)
	var base_y := maxf(start.y, tip.y)
	height = minf(height, _height_room(base_y, terrain))
	var dist_to_crest := Vector2(start.x - p0.x, start.z - p0.z).dot(Vector2(fwd.x, fwd.z))
	var max_safe_h := p0.y - base_y - 0.85
	if dist_to_crest > 0.0 and moving:
		var dist_back := maxf(dist_to_crest - 0.75, 0.0)
		var t_crest := dist_to_crest / maxf(v_h, 0.5)
		var t_back := dist_back / maxf(v_h, 0.5)
		# The concave-down path is lowest at one of the two ends of the back lip.
		var player_y := minf(_ballistic_point(p0, v0, g_air, t_crest).y, _ballistic_point(p0, v0, g_air, t_back).y)
		max_safe_h = player_y - base_y - 1.15
	height = minf(height, max_safe_h)
	if t_land < 0.28:
		var clearance := p0.y - terrain.get_height_at_world_pos(p0)
		height = minf(height, maxf((clearance - 0.35) / CATCH_S_POW_HEIGHT, 0.0))
	touch_time = _catch_touch_time(t_land, v_dn, g_air, height)
	var trajectory := PackedVector3Array()
	var ball_touch := _ballistic_point(p0, v0, g_air, touch_time)
	touch.y = tip.y + (base_y + height - tip.y) * CATCH_S_POW_HEIGHT
	for i in range(6):
		var fraction := (i + 1) / 6.0
		var point := _ballistic_point(p0, v0, g_air, touch_time * fraction)
		trajectory.append(point + (touch - ball_touch) * fraction + Vector3.UP * 0.35)
	trajectory.append(touch.lerp(tip, 0.5) + Vector3.UP * 0.35)
	trajectory.append(tip + Vector3.UP * 0.35)
	return {"valid": height >= 0.55 and terrain.is_within_bounds(start) and terrain.is_within_bounds(tip),
		"blocked_by_hardened": blocked, "start": start, "tip": tip, "target_top_y": base_y + height,
		"catch_height": height, "half_width": half_w, "t_land": t_land,
		"immediate": t_land < maxf(terrain.sculpt_erupt_duration + 0.12, 0.36), "forward": fwd, "trajectory": trajectory}


static func compute_launch_ramp(p0: Vector3, v_h: float, fwd: Vector3, pitch_rad: float, height_offset: float, terrain: SandTerrain, base_half_w: float, ramp_len: float, min_h: float, max_h: float, aimed_ground: Vector3 = Vector3.INF) -> Dictionary:
	fwd = _flat_forward(fwd)
	var run := fwd * ramp_len
	var anchor := _aim_or_lead(p0, fwd, clampf(v_h * LAUNCH_LEAD_TIME, 2.5, 7.5), aimed_ground, 1.8, 18.0)
	var start := _fit_run(anchor, run, terrain, base_half_w + 1.1)
	var tip := start + run
	start.y = terrain.get_height_at_world_pos(start)
	tip.y = terrain.get_height_at_world_pos(tip)
	var height_cap := minf(max_h, _height_room(start.y, terrain))
	var height := clampf(launch_auto_height(v_h, pitch_rad, min_h) + height_offset, minf(min_h, height_cap), height_cap)
	var lip := Vector3(tip.x, start.y + height, tip.z)
	var slope := 1.35 * height / maxf(ramp_len - 0.35, 0.05)
	var launch_speed := maxf(v_h, 6.0)
	var launch_velocity := (fwd + Vector3.UP * slope).normalized() * launch_speed
	var trajectory := PackedVector3Array()
	for i in range(10):
		trajectory.append(_ballistic_point(lip, launch_velocity, 24.0, i * 0.065) + Vector3.UP * 0.35)
	return {"valid": height >= 0.55 and terrain.is_within_bounds(start) and terrain.is_within_bounds(tip),
		"blocked_by_hardened": terrain.is_hardened_at_world_pos(start, 2.0) or terrain.is_hardened_at_world_pos(tip, 2.0),
		"start": start, "tip": tip, "target_top_y": lip.y, "height": height, "half_width": base_half_w,
		"forward": fwd, "trajectory": trajectory}


static func launch_auto_height(v_h: float, pitch_rad: float, min_h: float) -> float:
	var h_auto := clampf(LAUNCH_HEIGHT_BASE + LAUNCH_HEIGHT_SPEED_K * v_h * v_h, min_h, LAUNCH_HEIGHT_AUTO_CAP)
	return h_auto + clampf(pitch_rad, -0.35, 0.50) * LAUNCH_PITCH_BIAS_GAIN


static func compute_adaptive_wall_params(p0: Vector3, v_h: float, fwd: Vector3, curve_input: float, strafe_x: float, wall_height: float, terrain: SandTerrain, half_thickness: float = 1.05, aimed_ground: Vector3 = Vector3.INF) -> Dictionary:
	fwd = _flat_forward(fwd)
	var wall_len := clampf(18.0 + v_h * 0.65, 24.0, 40.0)
	var curve_max := clampf(WALL_CENTRIPETAL_BUDGET * wall_len / (maxf(v_h * v_h, 1.0) * WALL_MAX_TURN_RAD), 0.75, 1.0)
	var curve := clampf(curve_input, -curve_max, curve_max)
	if absf(curve) < WALL_MIN_ENGAGE_CURVE:
		var direction := signf(curve if not is_zero_approx(curve) else strafe_x)
		curve = (-1.0 if direction < 0.0 else 1.0) * minf(WALL_MIN_ENGAGE_CURVE, curve_max)
	var anchor := _aim_or_lead(p0, fwd, clampf(v_h * 0.18, 2.0, 5.5), aimed_ground, 2.0, 22.0)
	var points := build_heading_wall_arc(anchor, fwd, curve, wall_len, wall_height, terrain, half_thickness)
	var trajectory := PackedVector3Array()
	for point in points:
		trajectory.append(point + Vector3.UP * 1.2)
	return {"valid": points.size() >= 2, "points": points, "curve": curve, "curve_max": curve_max,
		"length": wall_len, "anchor": anchor, "trajectory": trajectory}


static func _ballistic_point(p0: Vector3, v0: Vector3, gravity: float, t: float) -> Vector3:
	return p0 + v0 * t - Vector3.UP * (0.5 * gravity * t * t)


static func _catch_touch_time(t_land: float, v_dn: float, gravity: float, height: float) -> float:
	var y_touch := CATCH_S_POW_HEIGHT * height
	var early := (v_dn - sqrt(maxf(v_dn * v_dn - 2.0 * gravity * y_touch, 0.0))) / gravity
	return t_land - clampf(early, 0.0, maxf(t_land - 0.05, 0.0))


static func _flat_forward(direction: Vector3) -> Vector3:
	var flat := Vector3(direction.x, 0.0, direction.z).normalized()
	return flat if not flat.is_zero_approx() else Vector3.FORWARD


static func _aim_or_lead(p0: Vector3, fwd: Vector3, lead: float, aim: Vector3, near: float, far: float) -> Vector3:
	if aim.is_finite():
		var distance := Vector2(aim.x - p0.x, aim.z - p0.z).length()
		if distance >= near and distance <= far:
			return aim
	return p0 + fwd * lead


static func _fit_run(anchor: Vector3, run: Vector3, terrain: SandTerrain, margin: float) -> Vector3:
	var start := terrain.clamp_world_pos_to_bounds(anchor, margin)
	return terrain.clamp_world_pos_to_bounds(start + run, margin) - run


static func _height_room(base_y: float, terrain: SandTerrain) -> float:
	return maxf(terrain.maximum_height - (base_y - terrain.global_position.y) - 0.1, 0.0)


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
	var total_turn: float = curve * WALL_MAX_TURN_RAD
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


static func compute_manual_reverse_ramp(p0: Vector3, fwd: Vector3, requested_height: float, terrain: SandTerrain, half_w: float, ramp_len: float, min_h: float, max_h: float, aim: Vector3) -> Dictionary:
	fwd = _flat_forward(fwd)
	var run := fwd * ramp_len
	var anchor := _aim_or_lead(p0, fwd, 4.2, aim, 1.8, 18.0)
	var start := _fit_run(anchor, run, terrain, half_w + 1.1)
	var tip := start + run
	start.y = terrain.get_height_at_world_pos(start)
	tip.y = terrain.get_height_at_world_pos(tip)
	var base_y := maxf(start.y, tip.y)
	var height := minf(clampf(requested_height, min_h, max_h), _height_room(base_y, terrain))
	var top_y := base_y + height
	var trajectory := PackedVector3Array()
	for i in range(8):
		var fraction := i / 7.0
		var point := start.lerp(tip, fraction)
		var profile := pow(clampf((1.0 - fraction) * ramp_len / (ramp_len - 0.35), 0.0, 1.0), 1.35)
		point.y = lerpf(tip.y, top_y, profile) + 0.35
		trajectory.append(point)
	return {"valid": height >= 0.55 and terrain.is_within_bounds(start) and terrain.is_within_bounds(tip),
		"blocked_by_hardened": terrain.is_hardened_at_world_pos(start, 2.0),
		"start": start, "tip": tip, "target_top_y": top_y, "catch_height": height,
		"half_width": half_w, "forward": fwd, "trajectory": trajectory}
