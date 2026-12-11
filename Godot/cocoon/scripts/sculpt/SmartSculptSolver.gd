extends RefCounted

const SculptedMagnetBody = preload("res://scripts/sculpt/SculptedMagnetBody.gd")

enum SmartIntent { LAUNCH_RAMP, CATCH_RAMP, ARC_WALL, VERTICAL_WALL }
enum SmartAxisLock { NONE, VERTICAL_RAMP, HORIZONTAL_ARC }

const DEADZONE_PX := 18.0
const AXIS_RATIO := 1.25
const SWITCH_PX := 56.0
const SWITCH_FORCE_PX := 72.0
const SWITCH_RATIO := 1.60
const SWITCH_COOLDOWN_MS := 120

const CATCH_MAX_STEPS := 18
const CATCH_STEP_DT := 0.125
const CATCH_MIN_CLEARANCE := 1.4
const CATCH_MIN_AIR_ELAPSED := 0.10
const CATCH_S_TARGET := 0.76
const CATCH_SLOPE_FORGIVENESS_RAD := deg_to_rad(3.0)
const CATCH_AUTO_HEIGHT_CAP := 11.5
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
	var previous_gap := p0.y - terrain.get_sculpt_surface_height_at_world_pos(terrain.clamp_world_pos_to_bounds(p0, bound_margin), p0.y)
	var t_land := 0.0
	for step in range(1, CATCH_MAX_STEPS + 1):
		var t := step * CATCH_STEP_DT
		var p := _ballistic_point(p0, v0, g_air, t)
		var ground := terrain.get_sculpt_surface_height_at_world_pos(terrain.clamp_world_pos_to_bounds(p, bound_margin), p.y)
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
	landing.y = terrain.get_sculpt_surface_height_at_world_pos(landing, raw.y + 2.0)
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
	var effective_len := maxf(ramp_len * 1.25, 16.0)
	var face_len := effective_len - 0.35
	var target_weight := SculptedMagnetBody.ramp_profile(CATCH_S_TARGET)
	var slope_per_meter := SculptedMagnetBody.ramp_profile_derivative(CATCH_S_TARGET) / face_len
	var theta := clampf(atan2(v_dn, v_h) - CATCH_SLOPE_FORGIVENESS_RAD, deg_to_rad(18.0), deg_to_rad(44.0))
	var auto_height := tan(theta) / slope_per_meter if moving else 5.5 + v_dn * 0.14
	auto_height = clampf(auto_height, min_h, CATCH_AUTO_HEIGHT_CAP)
	var requested_height := clampf(auto_height + height_offset, min_h, max_h)
	var t_land: float = landing.t_land
	var half_w := clampf(base_half_w + 0.9 + clampf(t_land * 0.55, 0.0, 0.9), 3.4, 4.4)
	var d_crest := effective_len - CATCH_S_TARGET * face_len
	var run := fwd * effective_len
	var p_land: Vector3 = landing.p_land
	var start := Vector3.ZERO
	var tip := Vector3.ZERO
	var touch := Vector3.ZERO
	var touch_time := t_land
	var top_y := 0.0
	var height := 0.0
	var low := 0.0
	var high := requested_height
	var candidate := high
	# A lower lip moves the target contact forward. Solve placement and lip clearance
	# together so lowering the height cannot silently move contact down to the tail.
	for attempt in range(13):
		var contact_y := p_land.y + target_weight * candidate
		var contact_time := _descending_time_at_height(p0, v0, g_air, contact_y)
		var anchor := _ballistic_point(p0, v0, g_air, contact_time) - fwd * d_crest
		var trial_start := _fit_run(anchor, run, terrain, half_w + 1.1)
		var trial_tip := trial_start + run
		var trial_touch := trial_start + fwd * d_crest
		trial_start.y = terrain.get_sculpt_surface_height_at_world_pos(trial_start, contact_y + 2.0)
		trial_tip.y = terrain.get_sculpt_surface_height_at_world_pos(trial_tip, contact_y + 2.0)
		var base_y := maxf(trial_start.y, trial_tip.y)
		var crest_time := maxf((trial_start - p0).dot(fwd) / maxf(v_h, 0.5), 0.0) if moving else 0.0
		var back_time := maxf(crest_time - (0.25 + SculptedMagnetBody.BACK_DROP) / maxf(v_h, 0.5), 0.0)
		var margin := 0.55 if crest_time > 0.0 else 0.45
		var crest_clearance := minf(_ballistic_point(p0, v0, g_air, crest_time).y,
			_ballistic_point(p0, v0, g_air, back_time).y)
		var max_safe_h := crest_clearance - base_y - margin
		if candidate <= minf(max_safe_h, _height_room(base_y, terrain)):
			low = candidate
			height = candidate
			start = trial_start
			tip = trial_tip
			touch = trial_touch
			top_y = base_y + candidate
			touch.y = lerpf(tip.y, top_y, target_weight)
			touch_time = _descending_time_at_height(p0, v0, g_air, touch.y)
			if attempt == 0:
				break
		else:
			high = candidate
		candidate = (low + high) * 0.5
	var blocked := terrain.is_hardened_at_world_pos(start, 2.0) or terrain.is_hardened_at_world_pos(touch, 2.0)
	var trajectory := PackedVector3Array()
	for i in range(6):
		var point := _ballistic_point(p0, v0, g_air, touch_time * (i + 1) / 6.0)
		trajectory.append(point + Vector3.UP * 0.35)
	for i in range(4):
		var point := touch.lerp(tip, i / 3.0)
		point.y = lerpf(tip.y, top_y, SculptedMagnetBody.ramp_profile(CATCH_S_TARGET * (1.0 - i / 3.0)))
		trajectory.append(point + Vector3.UP * 0.35)
	return {"valid": height >= 0.55 and terrain.is_within_bounds(start) and terrain.is_within_bounds(tip),
		"blocked_by_hardened": blocked, "start": start, "tip": tip, "target_top_y": top_y,
		"catch_height": height, "half_width": half_w, "t_land": t_land, "slope": (top_y - tip.y) * slope_per_meter,
		"immediate": touch_time < maxf(terrain.sculpt_erupt_duration + 0.12, 0.36), "forward": fwd, "trajectory": trajectory}


static func _sample_max_surface_height(a: Vector3, b: Vector3, terrain: SandTerrain, ref_y: float, steps: int = 4) -> float:
	var max_y := -INF
	for i in range(steps + 1):
		var surface_y := terrain.get_sculpt_surface_height_at_world_pos(a.lerp(b, float(i) / steps), ref_y)
		if is_finite(surface_y):
			max_y = maxf(max_y, surface_y)
			ref_y = surface_y
	return max_y


static func compute_launch_ramp(p0: Vector3, v_h: float, fwd: Vector3, pitch_rad: float, height_offset: float, terrain: SandTerrain, base_half_w: float, ramp_len: float, min_h: float, max_h: float, aimed_ground: Vector3 = Vector3.INF) -> Dictionary:
	fwd = _flat_forward(fwd)
	var run := fwd * ramp_len
	var anchor := _aim_or_lead(p0, fwd, clampf(v_h * LAUNCH_LEAD_TIME, 2.5, 7.5), aimed_ground, 1.8, 18.0)
	var start := _fit_run(anchor, run, terrain, base_half_w + 1.1)
	var tip := start + run
	var ref_y := aimed_ground.y if aimed_ground.is_finite() else p0.y
	start.y = terrain.get_sculpt_surface_height_at_world_pos(start, ref_y)
	var max_ground_y := _sample_max_surface_height(start, tip, terrain, ref_y, 4)
	tip.y = terrain.get_sculpt_surface_height_at_world_pos(tip, maxf(ref_y, max_ground_y))
	var height_cap := minf(max_h, _height_room(start.y, terrain))
	var height := clampf(launch_auto_height(v_h, pitch_rad, min_h) + height_offset, minf(min_h, height_cap), height_cap)
	var min_clear_top := maxf(tip.y, max_ground_y) + maxf(height * 0.45, 1.2)
	var max_world_y := terrain.global_position.y + terrain.maximum_height - 0.1
	var lip_y := minf(maxf(start.y + height, min_clear_top), max_world_y)
	var effective_height := maxf(lip_y - start.y, 0.0)
	var lip := Vector3(tip.x, lip_y, tip.z)
	var slope := SculptedMagnetBody.ramp_profile_derivative(0.96) * effective_height / maxf(ramp_len - 0.35, 0.05)
	var launch_speed := maxf(v_h, 6.0)
	var launch_velocity := (fwd + Vector3.UP * slope).normalized() * launch_speed
	var trajectory := PackedVector3Array()
	for i in range(10):
		trajectory.append(_ballistic_point(lip, launch_velocity, 24.0, i * 0.065) + Vector3.UP * 0.35)
	return {"valid": effective_height >= 0.55 and terrain.is_within_bounds(start) and terrain.is_within_bounds(tip),
		"blocked_by_hardened": terrain.is_hardened_at_world_pos(start, 2.0) or terrain.is_hardened_at_world_pos(tip, 2.0),
		"start": start, "tip": tip, "target_top_y": lip.y, "height": effective_height, "half_width": base_half_w, "slope": slope,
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
	if v_h >= CATCH_MIN_HORIZ_SPEED:
		anchor = p0 + fwd * clampf((anchor - p0).dot(fwd), 2.0, 22.0)
	anchor.y = aimed_ground.y if aimed_ground.is_finite() else p0.y
	var points := build_heading_wall_arc(anchor, fwd, curve, wall_len, wall_height, terrain, half_thickness, anchor.y)
	var trajectory := PackedVector3Array()
	for point in points:
		trajectory.append(point + Vector3.UP * 1.2)
	return {"valid": points.size() >= 2, "points": points, "curve": curve, "curve_max": curve_max,
		"length": wall_len, "anchor": anchor, "trajectory": trajectory}


static func _ballistic_point(p0: Vector3, v0: Vector3, gravity: float, t: float) -> Vector3:
	return p0 + v0 * t - Vector3.UP * (0.5 * gravity * t * t)


static func _descending_time_at_height(p0: Vector3, v0: Vector3, gravity: float, height: float) -> float:
	var discriminant := v0.y * v0.y + 2.0 * gravity * (p0.y - height)
	return maxf((v0.y + sqrt(maxf(discriminant, 0.0))) / gravity, 0.0)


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


static func compute_heading_wall_lateral_offset(curve: float, wall_height: float, half_thickness: float = 1.05, player_radius: float = 0.38, width_limit: float = INF) -> float:
	var width := SculptedMagnetBody.arc_apron_width(clampf(wall_height, 0.8, 15.0), half_thickness)
	var apron_offset := maxf(minf(width, width_limit) * 0.72 - player_radius, 0.0)
	return apron_offset * clampf(-curve / 0.10, -1.0, 1.0)


static func build_heading_wall_arc(anchor: Vector3, forward: Vector3, curve: float, total_len: float, wall_height: float, sand_terrain: SandTerrain = null, half_thickness: float = 1.05, ref_y: float = INF) -> PackedVector3Array:
	const STEPS := SculptedMagnetBody.ARC_STEPS
	var curvature := PackedFloat32Array()
	var integral := 0.0
	for i in STEPS:
		var t := (i + 0.5) / STEPS
		var weight := smoothstep(0.0, 0.22, t) * (1.0 - 0.35 * smoothstep(0.82, 1.0, t))
		curvature.append(weight)
		integral += weight

	var fwd := _flat_forward(forward)
	var right := fwd.cross(Vector3.UP)
	var step_len := maxf(total_len, 8.0) / STEPS
	var max_turn := absf(curve) * WALL_MAX_TURN_RAD / integral
	var radius_limit := 0.9 * step_len / maxf(max_turn, 0.000001)
	var lateral_offset := compute_heading_wall_lateral_offset(curve, wall_height, half_thickness, 0.38, radius_limit)
	var cursor := anchor + right * lateral_offset
	var pts := PackedVector3Array([cursor])
	var heading := 0.0
	for weight in curvature:
		var turn := curve * WALL_MAX_TURN_RAD * weight / integral
		cursor += fwd.rotated(Vector3.UP, -(heading + 0.5 * turn)) * step_len
		heading += turn
		pts.append(cursor)

	if sand_terrain != null:
		# Translate the spine as a unit at terrain edges to preserve its curvature.
		var lower := sand_terrain.to_local(pts[0])
		var upper := lower
		for point in pts:
			var local := sand_terrain.to_local(point)
			lower = lower.min(local)
			upper = upper.max(local)
		var width := SculptedMagnetBody.arc_apron_width(clampf(wall_height, 0.8, 15.0), half_thickness)
		var extent := (upper - lower) * 0.5
		var center := (lower + upper) * 0.5
		var world_center := sand_terrain.to_global(center)
		var fit_x := sand_terrain.to_local(sand_terrain.clamp_world_pos_to_bounds(world_center, width + extent.x))
		var fit_z := sand_terrain.to_local(sand_terrain.clamp_world_pos_to_bounds(world_center, width + extent.z))
		var offset := Vector3(fit_x.x - center.x, 0.0, fit_z.z - center.z)
		for i in pts.size():
			var point := sand_terrain.to_global(sand_terrain.to_local(pts[i]) + offset)
			point.y = sand_terrain.get_sculpt_surface_height_at_world_pos(point, ref_y)
			pts[i] = point
	return pts


static func compute_manual_reverse_ramp(p0: Vector3, fwd: Vector3, requested_height: float, terrain: SandTerrain, half_w: float, ramp_len: float, min_h: float, max_h: float, aim: Vector3) -> Dictionary:
	fwd = _flat_forward(fwd)
	var run := fwd * ramp_len
	var anchor := _aim_or_lead(p0, fwd, 4.2, aim, 1.8, 18.0)
	var start := _fit_run(anchor, run, terrain, half_w + 1.1)
	var tip := start + run
	var ref_y := aim.y if aim.is_finite() else p0.y
	start.y = terrain.get_sculpt_surface_height_at_world_pos(start, ref_y)
	var max_ground_y := _sample_max_surface_height(start, tip, terrain, ref_y, 4)
	tip.y = terrain.get_sculpt_surface_height_at_world_pos(tip, maxf(ref_y, max_ground_y))
	var base_y := maxf(maxf(start.y, tip.y), max_ground_y)
	var height := minf(clampf(requested_height, min_h, max_h), _height_room(base_y, terrain))
	var top_y := base_y + height
	var trajectory := PackedVector3Array()
	for i in range(8):
		var fraction := i / 7.0
		var point := start.lerp(tip, fraction)
		var profile := SculptedMagnetBody.ramp_profile(clampf((1.0 - fraction) * ramp_len / (ramp_len - 0.35), 0.0, 1.0))
		point.y = lerpf(tip.y, top_y, profile) + 0.35
		trajectory.append(point)
	return {"valid": height >= 0.55 and terrain.is_within_bounds(start) and terrain.is_within_bounds(tip),
		"blocked_by_hardened": terrain.is_hardened_at_world_pos(start, 2.0),
		"start": start, "tip": tip, "target_top_y": top_y, "catch_height": height,
		"half_width": half_w, "forward": fwd, "trajectory": trajectory,
		"slope": (top_y - tip.y) * SculptedMagnetBody.ramp_profile_derivative(CATCH_S_TARGET) / (ramp_len - 0.35)}
