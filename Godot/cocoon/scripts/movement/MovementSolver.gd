extends RefCounted


static func reflect_hardened_wall_velocity(incoming_velocity: Vector3, wall_normal: Vector3, min_impact_speed: float = 5.0, max_speed: float = 42.0) -> Dictionary:
	var n := wall_normal.normalized()
	var vn := incoming_velocity.dot(n)
	if vn < -min_impact_speed:
		var reflected_velocity := (incoming_velocity - 2.0 * vn * n).limit_length(max_speed)
		return {"reflected": true, "velocity": reflected_velocity, "impact_speed": -vn, "normal": n}
	return {"reflected": false, "velocity": incoming_velocity, "impact_speed": maxf(-vn, 0.0), "normal": n}


static func project_onto_plane(v: Vector3, n: Vector3) -> Vector3:
	var normal_length_squared: float = n.length_squared()
	if normal_length_squared <= 0.000001:
		return v
	return v - n * (v.dot(n) / normal_length_squared)


static func evaluate_natural_launch(
	velocity: Vector3,
	surface_normal: Vector3,
	ahead_normal: Vector3,
	surface_y_now: float,
	surface_y_ahead: float,
	has_ahead_surface: bool,
	dt_look: float,
	cfg,
	extra_adhesion: float = 0.0
) -> Dictionary:
	var n0: Vector3 = Vector3.UP if surface_normal.is_zero_approx() else surface_normal.normalized()
	var n1: Vector3 = Vector3.UP if ahead_normal.is_zero_approx() else ahead_normal.normalized()
	var v_t: Vector3 = project_onto_plane(velocity, n0)
	var horiz_speed: float = Vector2(v_t.x, v_t.z).length()
	var launch_angle_deg: float = rad_to_deg(atan2(v_t.y, maxf(horiz_speed, 0.001)))
	var air_gravity: float = cfg.gravity * cfg.air_gravity_scale
	var normal_gravity: float = maxf(cfg.gravity * n0.y, 0.0) + extra_adhesion
	var centripetal: float = 0.0
	var parabolic_gap: float = 0.0
	var should_launch: bool = false
	if cfg.enable_natural_launch and v_t.length() >= cfg.launch_min_speed and dt_look > 0.001:
		var dn_dt: Vector3 = (n1 - n0) / dt_look
		centripetal = v_t.dot(dn_dt)
		var normal_drop: float = ((surface_y_now + v_t.y * dt_look) - surface_y_ahead) * n0.y
		var normal_pull: float = 0.5 * (air_gravity * n0.y + extra_adhesion) * cfg.launch_curvature_threshold * dt_look * dt_look
		parabolic_gap = normal_drop - normal_pull if has_ahead_surface else 1.0
		if extra_adhesion > 0.0:
			# On a steep magnetized curve wall (52-80 deg), ignore vertical heightfield chord error
			# (parabolic_gap) which flickers on concave walls, but keep true 3D convex curvature
			# (centripetal = v_t . dn/dt) so flying over the top lip OR off the wall end launches cleanly!
			var cresting_up: bool = v_t.y > 1.5 and n1.y > n0.y + 0.12
			should_launch = (centripetal >= normal_gravity * cfg.launch_curvature_threshold) or (not has_ahead_surface) or (cresting_up and parabolic_gap > cfg.launch_clearance_margin * 2.0)
		else:
			should_launch = centripetal >= normal_gravity * cfg.launch_curvature_threshold or parabolic_gap > cfg.launch_clearance_margin
	return {
		"should_launch": should_launch,
		"launch_velocity": v_t,
		"launch_angle_deg": launch_angle_deg,
		"centripetal": centripetal,
		"normal_gravity": normal_gravity,
		"parabolic_gap": parabolic_gap,
	}


static func slope_angle_deg(n: Vector3) -> float:
	return rad_to_deg(Vector3.UP.angle_to(n)) if not n.is_zero_approx() else 0.0


static func can_adhere_magnetic_curve(surface_normal: Vector3, speed_3d: float, slide_held: bool, on_magnetized: bool, cfg) -> bool:
	if not cfg.enable_magnetic_curve or not slide_held or not on_magnetized or speed_3d < cfg.mag_curve_min_speed:
		return false
	var angle_deg: float = slope_angle_deg(surface_normal)
	return angle_deg > cfg.floor_max_angle_deg and angle_deg <= cfg.mag_curve_max_angle_deg


static func step_gravity_slide(velocity: Vector3, surface_normal: Vector3, move_dir: Vector3, on_magnetized: bool, cfg, delta: float, on_mag_curve: bool = false) -> Dictionary:
	var n: Vector3 = Vector3.UP if surface_normal.is_zero_approx() else surface_normal.normalized()
	var tangent: Vector3 = project_onto_plane(velocity, n)
	var initial_speed: float = tangent.length()
	var effective_g: float = cfg.gravity * (cfg.mag_curve_gravity_scale if on_mag_curve else 1.0)
	var gravity: Vector3 = Vector3.DOWN * effective_g
	var normal_load: float = maxf(-gravity.dot(n), 0.0) + (cfg.mag_curve_adhesion if on_mag_curve else 0.0)
	var slope_gravity: Vector3 = project_onto_plane(gravity, n)
	var travel_dir: Vector3 = tangent.normalized()
	tangent += slope_gravity * delta
	if travel_dir.is_zero_approx():
		travel_dir = tangent.normalized()

	var mu: float = cfg.slide_friction_magnetized if on_magnetized else cfg.slide_friction_loose
	var friction_decel: float = mu * normal_load
	var drag_decel: float = cfg.slide_air_drag_quad * tangent.length_squared()
	var decel: float = friction_decel + drag_decel
	tangent = tangent.move_toward(Vector3.ZERO, decel * delta)

	var speed: float = tangent.length()
	if move_dir.length_squared() > 0.0001 and speed > 0.35:
		var steer: Vector3 = project_onto_plane(move_dir, n)
		var forward: Vector3 = tangent / speed
		var lateral: Vector3 = project_onto_plane(steer, forward)
		var lateral_length: float = lateral.length()
		if lateral_length > 0.001:
			var strength: float = minf(lateral_length, 1.0)
			var angle: float = minf(cfg.slide_carve_rate * strength * delta, PI * 0.5)
			var direction: Vector3 = (forward * cos(angle) + lateral.normalized() * sin(angle)).normalized()
			tangent = direction * (speed * maxf(1.0 - cfg.slide_carve_scrub * strength * delta, 0.0))

	var slope_deg: float = slope_angle_deg(n)
	var mag_boost_kind: String = ""
	var mag_boost_active: bool = false
	var rail_accel: float = 0.0
	if on_magnetized and tangent.length() > 0.35:
		var cur_speed: float = tangent.length()
		var fwd: Vector3 = tangent / cur_speed
		var boost_accel: float = 0.0
		var soft_cap: float = cfg.mag_boost_soft_cap
		if on_mag_curve and cfg.mag_curve_boost > 0.0:
			mag_boost_kind = "mag_curve"
			boost_accel = cfg.mag_curve_boost
		elif slope_deg >= 7.5:
			if tangent.y > 0.35 and cfg.mag_ramp_uphill_boost > 0.0:
				mag_boost_kind = "ramp_up"
				var uphill_gravity: float = maxf(-project_onto_plane(gravity, n).dot(fwd), 0.0)
				boost_accel = cfg.mag_ramp_uphill_boost + uphill_gravity
			elif tangent.y < -0.35 and cfg.mag_ramp_downhill_boost > 0.0:
				mag_boost_kind = "ramp_down"
				boost_accel = cfg.mag_ramp_downhill_boost
				soft_cap = cfg.mag_boost_soft_cap + 6.0
		if not mag_boost_kind.is_empty():
			var headroom: float = clampf((soft_cap - cur_speed) / 6.0, 0.0, 1.0)
			if headroom > 0.01:
				rail_accel = boost_accel * headroom
				tangent += fwd * (rail_accel * delta)
				mag_boost_active = true

	tangent = tangent.limit_length(cfg.slide_max_speed_safety)
	return {
		"velocity": tangent,
		"tangent_speed": tangent.length(),
		"slope_angle_deg": slope_deg,
		"accel_signed": (tangent.length() - initial_speed) / maxf(delta, 0.0001),
		"friction_decel": decel,
		"force_gravity_accel": slope_gravity.dot(travel_dir),
		"force_mag_rail_accel": rail_accel,
		"force_friction_decel": friction_decel,
		"force_drag_decel": drag_decel,
		"mag_boost_kind": mag_boost_kind,
		"mag_boost_active": mag_boost_active,
	}


static func step_ground_run(velocity: Vector3, surface_normal: Vector3, move_dir: Vector3, crouch_held: bool, cfg, delta: float, run_speed_override: float = -1.0) -> Vector3:
	var tangent: Vector3 = project_onto_plane(velocity, surface_normal)
	var run_speed: float = cfg.run_speed if run_speed_override < 0.0 else run_speed_override
	var target_speed: float = run_speed * (0.5 if crouch_held else 1.0)
	var direction: Vector3 = project_onto_plane(move_dir, surface_normal).normalized()
	var speed: float = tangent.length()
	if speed > target_speed:
		var reduced_speed: float = move_toward(speed, target_speed, cfg.overspeed_run_friction * delta)
		var heading: Vector3 = tangent / speed
		if direction != Vector3.ZERO:
			# Steer at the new speed so input cannot refill the overspeed being shed.
			heading = heading.move_toward(direction, cfg.ground_accel * delta / speed).normalized()
		return heading * reduced_speed

	var rate: float = cfg.ground_friction if direction == Vector3.ZERO else cfg.ground_accel
	return tangent.move_toward(direction * target_speed, rate * delta)


static func step_air(velocity: Vector3, move_dir: Vector3, cfg, delta: float, run_speed_override: float = -1.0) -> Vector3:
	var horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var direction: Vector3 = Vector3(move_dir.x, 0.0, move_dir.z).normalized()
	if direction == Vector3.ZERO:
		horizontal = horizontal.move_toward(Vector3.ZERO, cfg.air_drag * delta)
	else:
		var run_speed: float = cfg.run_speed if run_speed_override < 0.0 else run_speed_override
		var speed: float = horizontal.length()
		if speed > run_speed and horizontal.dot(direction) >= 0.0:
			var forward: Vector3 = horizontal / speed
			var angle: float = forward.angle_to(direction)
			if angle > 0.001:
				var weight: float = minf(cfg.air_accel * delta / (speed * angle), 1.0)
				horizontal = forward.slerp(direction, weight) * speed
		else:
			# Countersteering can brake and reverse direction in midair.
			horizontal = horizontal.move_toward(direction * run_speed, cfg.air_accel * delta)

	var air_gravity: float = cfg.gravity * cfg.air_gravity_scale
	return Vector3(horizontal.x, velocity.y - air_gravity * delta, horizontal.z)


static func preserve_seam_momentum(pre_tangent_speed: float, post_velocity: Vector3, new_normal: Vector3, prev_normal: Vector3, min_normal_dot: float = 0.95) -> Vector3:
	var n: Vector3 = new_normal.normalized()
	if prev_normal.normalized().dot(n) <= min_normal_dot:
		return post_velocity

	var tangent: Vector3 = project_onto_plane(post_velocity, n)
	var speed: float = tangent.length()
	if speed > 0.001 and speed >= pre_tangent_speed * min_normal_dot:
		return tangent * (pre_tangent_speed / speed)
	return tangent


static func resolve_landing(
	incoming_velocity: Vector3,
	surface_normal: Vector3,
	slide_held: bool,
	on_magnetized: bool,
	cfg
) -> Dictionary:
	var n: Vector3 = Vector3.UP if surface_normal.is_zero_approx() else surface_normal.normalized()
	var speed_in: float = incoming_velocity.length()
	var tangent: Vector3 = project_onto_plane(incoming_velocity, n)
	var impact_speed: float = maxf(-incoming_velocity.dot(n), 0.0)
	var out_vel: Vector3 = tangent
	var conversion_enabled: bool = cfg.enable_landing_conversion and speed_in > 0.001
	if conversion_enabled:
		var mu_land: float = cfg.landing_standing_scrub
		if slide_held:
			mu_land = cfg.slide_friction_magnetized if on_magnetized else cfg.slide_friction_loose
		out_vel = tangent.move_toward(Vector3.ZERO, mu_land * impact_speed)

		var g_t: Vector3 = project_onto_plane(Vector3.DOWN, n)
		var sin_slope: float = g_t.length()
		if slide_held and sin_slope > 0.08 and impact_speed > 0.5 and cfg.landing_redirect_efficiency > 0.0:
			var downhill_dir: Vector3 = g_t / sin_slope
			if out_vel.dot(downhill_dir) >= -0.5:
				out_vel += downhill_dir * (cfg.landing_redirect_efficiency * impact_speed * sin_slope)
				out_vel = out_vel.limit_length(minf(speed_in, cfg.slide_max_speed_safety))

	var speed_out: float = out_vel.length()
	return {
		"velocity": out_vel,
		"speed_in": speed_in,
		"speed_out": speed_out,
		"retention": clampf(speed_out / maxf(speed_in, 0.001), 0.0, 1.0),
		"impact_speed": impact_speed,
		"converted_slide": conversion_enabled and slide_held and speed_out > cfg.slide_min_speed,
	}
