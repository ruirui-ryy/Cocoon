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
uniform vec3 world_origin_offset = vec3(0.0, 0.0, 0.0);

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
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float mag = clamp(COLOR.r, 0.0, 1.0);
	float mag_edge = clamp(COLOR.g, 0.0, 1.0);
	float slope_shade = clamp(COLOR.b, 0.0, 1.0);
	float powered = clamp(COLOR.a, 0.0, 1.0);

	vec3 sample_pos = world_pos + world_origin_offset;

	// Multi-scale procedural grain in world XZ space
	float fine_grain = value_noise(sample_pos.xz * 26.0);
	float coarse_grain = value_noise(sample_pos.xz * 5.5 + vec2(13.7, -8.2));
	float grain = mix(fine_grain, coarse_grain, 0.45) - 0.5;

	vec3 base_loose = loose_color * (1.0 + grain * grain_strength * 1.4);
	vec3 base_mag = magnetized_color * (1.0 + grain * grain_strength * 0.65);

	vec3 albedo_col = mix(base_loose, base_mag, mag);
	albedo_col *= mix(0.88, 1.08, slope_shade);

	ALBEDO = clamp(albedo_col, vec3(0.0), vec3(1.0));
	ROUGHNESS = mix(0.92, 0.36, mag);
	METALLIC = mix(0.08, 0.78, mag);

	// Fresnel electromagnetic rim + boundary highlight on magnetized sand
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.8);
	float pulse = 0.85 + 0.15 * sin(TIME * 3.0 + sample_pos.y * 3.5);

	float em_factor = (fresnel * mag * em_rim_strength + mag_edge * em_edge_strength) * pulse;
	vec3 em_emission = em_glow_color * em_factor;

	// Flowing electric current on energized magnetized paths
	float arc_wave = 0.5 + 0.5 * sin(sample_pos.x * 3.0 - sample_pos.z * 2.5 - TIME * 7.5);
	float sparkle = smoothstep(0.62, 0.95, value_noise(sample_pos.xz * 7.0 + vec2(TIME * 2.4, -TIME * 1.7)));
	float power_intensity = powered * (0.38 + 0.42 * arc_wave + 0.55 * sparkle) * power_glow_strength;
	vec3 power_emission = mix(em_glow_color, power_color, arc_wave * 0.75 + sparkle * 0.25) * power_intensity;

	EMISSION = em_emission + power_emission;
}
