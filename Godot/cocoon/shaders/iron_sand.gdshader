shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 loose_color : source_color = vec3(0.549, 0.231, 0.169); // #8C3B2B
uniform vec3 magnetized_color : source_color = vec3(0.165, 0.188, 0.220); // #2A3038
uniform vec3 em_glow_color : source_color = vec3(0.18, 0.85, 1.0);
uniform vec3 power_color : source_color = vec3(1.0, 0.82, 0.25);
uniform float em_rim_strength : hint_range(0.0, 4.0) = 1.15;
uniform float em_edge_strength : hint_range(0.0, 4.0) = 0.90;
uniform float power_glow_strength : hint_range(0.0, 6.0) = 2.40;
uniform float grain_strength : hint_range(0.0, 0.3) = 0.08;
uniform bool use_local_grain = false;
uniform float construct_powered : hint_range(0.0, 1.0) = 0.0;
uniform vec3 absorb_hot_color : source_color = vec3(1.0, 0.30, 0.08);
uniform vec3 absorb_core_color : source_color = vec3(1.0, 0.84, 0.28);
uniform float absorb_glow_strength : hint_range(0.0, 8.0) = 3.8;
// Unstable walls are cold fracturing (violet/ice), never heat. Tunable so the
// look can be adjusted without touching the shader body.
uniform vec3 unstable_core_color : source_color = vec3(0.36, 0.26, 1.0);
uniform vec3 unstable_crack_color : source_color = vec3(0.72, 0.95, 1.0);
uniform float chunk_absorbed_charge : hint_range(0.0, 1.0) = 0.0;
uniform float chunk_sonic_glow : hint_range(0.0, 1.0) = 0.0;
// Detached chunks keep the unstable look of the wall they were cut from.
uniform float chunk_unstable : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	world_pos = use_local_grain ? VERTEX : (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (!use_local_grain && UV2.y > 0.5) {
		// Unstable sand visibly shivers: a motion cue that heat does not have.
		VERTEX.xz += vec2(sin(TIME * 32.0 + world_pos.y * 9.0), cos(TIME * 29.0 + world_pos.x * 9.0)) * 0.045 * clamp(UV2.y, 0.0, 1.0);
	}
	if (use_local_grain) {
		// Let detached chunks fade below their baked charge as they cool.
		UV2.x = min(UV2.x, chunk_absorbed_charge);
	}
}

void fragment() {
	float unstable = use_local_grain ? chunk_unstable : clamp(UV2.y, 0.0, 1.0);
	float mag = clamp(COLOR.r, 0.0, 1.0);
	float mag_edge = clamp(COLOR.g, 0.0, 1.0);
	float slope_shade = clamp(COLOR.b, 0.0, 1.0);
	float powered = max(clamp(COLOR.a, 0.0, 1.0), construct_powered);
	float absorbed = max(clamp(UV2.x, 0.0, 1.0), chunk_absorbed_charge);

	// Multi-scale procedural grain in world XZ space
	float fine_grain = value_noise(world_pos.xz * 26.0);
	float coarse_grain = value_noise(world_pos.xz * 5.5 + vec2(13.7, -8.2));
	float grain = mix(fine_grain, coarse_grain, 0.45) - 0.5;

	vec3 base_loose = loose_color * (1.0 + grain * grain_strength * 1.4);
	vec3 base_mag = magnetized_color * (1.0 + grain * grain_strength * 0.65);

	vec3 albedo_col = mix(base_loose, base_mag, mag);
	albedo_col *= mix(0.88, 1.08, slope_shade);
	if (absorbed > 0.001) {
		// Molten crust: the surface itself goes dark and glows from the inside.
		albedo_col = mix(albedo_col, vec3(0.13, 0.035, 0.015), absorbed * 0.88);
	}

	// Unstable is cold fracturing, not heat. A blue-slate crust keeps the two
	// states apart even when a wall is unstable AND red-hot at the same time.
	albedo_col = mix(albedo_col, vec3(0.10, 0.12, 0.21), unstable * 0.70);
	ALBEDO = clamp(albedo_col, vec3(0.0), vec3(1.0));
	ROUGHNESS = mix(0.92, 0.36, mag);
	METALLIC = mix(0.08, 0.78, mag);

	// Fresnel electromagnetic rim + boundary highlight on magnetized sand
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.8);
	float pulse = 0.85 + 0.15 * sin(TIME * 3.0 + world_pos.y * 3.5);

	float em_factor = (fresnel * mag * em_rim_strength + mag_edge * em_edge_strength) * pulse;
	vec3 em_emission = em_glow_color * em_factor;
	em_emission *= mix(1.0, 0.45, unstable);

	// Flowing electric current on energized magnetized paths
	float arc_wave = 0.5 + 0.5 * sin(world_pos.x * 3.0 - world_pos.z * 2.5 - TIME * 7.5);
	float sparkle = smoothstep(0.62, 0.95, value_noise(world_pos.xz * 7.0 + vec2(TIME * 2.4, -TIME * 1.7)));
	float power_intensity = powered * (0.38 + 0.42 * arc_wave + 0.55 * sparkle) * power_glow_strength;
	vec3 power_emission = mix(em_glow_color, power_color, arc_wave * 0.75 + sparkle * 0.25) * power_intensity;

	float heat_pulse = 0.72 + 0.28 * sin(TIME * 9.5 + world_pos.y * 4.5 + world_pos.x * 2.5);
	float heat_crackle = smoothstep(0.50, 0.90, value_noise(world_pos.xz * 8.5 + vec2(-TIME * 3.2, TIME * 2.8)));
	vec3 absorb_emission = mix(absorb_hot_color, absorb_core_color, heat_crackle * 0.68 + fresnel * 0.32) * absorbed * (0.55 + 0.45 * heat_pulse + 0.65 * heat_crackle) * absorb_glow_strength;
	vec3 sonic_emission = vec3(0.52, 0.96, 1.0) * chunk_sonic_glow * (1.15 + fresnel * 2.6);
	float ridge_a = 1.0 - abs(value_noise(world_pos.xz * 4.2 + vec2(world_pos.y * 2.6, -world_pos.y * 2.0)) * 2.0 - 1.0);
	float ridge_b = 1.0 - abs(value_noise(world_pos.xz * 8.4 + vec2(-world_pos.y * 3.1, world_pos.y * 2.4)) * 2.0 - 1.0);
	float crack = max(smoothstep(0.76, 0.94, ridge_a), smoothstep(0.80, 0.96, ridge_b) * 0.75);
	float u_pulse = 0.68 + 0.32 * sin(TIME * 11.0 + world_pos.y * 5.0);
	vec3 unstable_col = mix(unstable_core_color, unstable_crack_color, crack);
	vec3 unstable_emission = unstable_col * unstable * (0.22 + fresnel * 1.5 + mag_edge * 0.8 + crack * 4.6) * u_pulse;
	EMISSION = em_emission + power_emission + absorb_emission + sonic_emission + unstable_emission;
}
