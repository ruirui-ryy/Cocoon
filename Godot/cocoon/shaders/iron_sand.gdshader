shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

instance uniform int magnet_state = 0;
instance uniform float resonance_glow = 0.0;

uniform vec3 loose_color : source_color = vec3(0.66, 0.29, 0.19);       // Warm terracotta desert iron-sand
uniform vec3 loose_shadow_tint : source_color = vec3(0.38, 0.16, 0.18); // Rich dusty plum-ochre shadow crevices
uniform vec3 magnetized_color : source_color = vec3(0.11, 0.14, 0.18);  // Deep obsidian iron-steel
uniform vec3 em_glow_color : source_color = vec3(0.20, 0.88, 1.0);
uniform vec3 power_color : source_color = vec3(1.0, 0.82, 0.28);
uniform vec3 unstable_core_color : source_color = vec3(0.36, 0.26, 1.0);
uniform vec3 unstable_crack_color : source_color = vec3(0.72, 0.95, 1.0);
uniform vec3 sun_glint_color : source_color = vec3(1.0, 0.92, 0.72);

uniform float em_rim_strength : hint_range(0.0, 4.0) = 1.15;
uniform float em_edge_strength : hint_range(0.0, 4.0) = 1.25;
uniform float power_glow_strength : hint_range(0.0, 6.0) = 2.60;
uniform float grain_strength : hint_range(0.0, 0.35) = 0.11;
uniform float ripple_strength : hint_range(0.0, 0.45) = 0.20;
uniform float glint_strength : hint_range(0.0, 2.0) = 0.42;
uniform vec3 world_origin_offset = vec3(0.0, 0.0, 0.0);

// Optional PBR maps for loose sand and magnetized iron-sand.
uniform sampler2D loose_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D mag_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D loose_roughness_tex : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D loose_albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D mag_roughness_tex : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D mag_albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float custom_detail_blend : hint_range(0.0, 1.0) = 0.0;
uniform float custom_normal_blend : hint_range(0.0, 1.0) = 0.0;
uniform float custom_tex_scale : hint_range(0.02, 2.0) = 0.18;
uniform bool flip_dx_normal_y = false;

varying vec3 world_pos;
varying vec3 world_nrm;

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

// Wind-sculpted desert sand ripples in world XZ
float sand_ripples(vec2 p) {
	float warp = value_noise(p * 0.22) * 2.2;
	float wave1 = sin(p.x * 2.3 + p.y * 1.15 + warp);
	float wave2 = sin(p.x * 5.2 - p.y * 2.4 + warp * 1.6) * 0.35;
	return (wave1 + wave2) * 0.5;
}

vec3 sample_triplanar(sampler2D tex, vec2 uv_x, vec2 uv_y, vec2 uv_z, vec3 weights) {
	return texture(tex, uv_x).rgb * weights.x
		+ texture(tex, uv_y).rgb * weights.y
		+ texture(tex, uv_z).rgb * weights.z;
}

vec2 normal_slope(sampler2D tex, vec2 uv) {
	vec2 xy = texture(tex, uv).rg * 2.0 - 1.0;
	if (flip_dx_normal_y) {
		xy.y = -xy.y;
	}
	// BC5 normal maps store only XY. Reconstruct the positive hemisphere.
	float z = sqrt(max(1.0 - dot(xy, xy), 0.04));
	return xy / z;
}

vec3 triplanar_slope(vec2 x, vec2 y, vec2 z, vec3 sides, vec3 weights) {
	// These signed plane bases match the UVs and face the surface on either side.
	return vec3(0.0, x.y, -sides.x * x.x) * weights.x
		+ vec3(y.x, 0.0, -sides.y * y.y) * weights.y
		+ vec3(sides.z * z.x, z.y, 0.0) * weights.z;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	if (UV2.y > 0.5 || magnet_state == 2) {
		VERTEX.xz += vec2(sin(TIME * 32.0 + world_pos.y * 9.0), cos(TIME * 29.0 + world_pos.x * 9.0)) * 0.045 * max(clamp(UV2.y, 0.0, 1.0), magnet_state == 2 ? 1.0 : 0.0);
	}
}

void fragment() {
	float hardened = max(clamp(UV2.x, 0.0, 1.0), magnet_state == 1 ? 1.0 : 0.0);
	float unstable = max(clamp(UV2.y, 0.0, 1.0), magnet_state == 2 ? 1.0 : 0.0);
	float mag = clamp(COLOR.r, 0.0, 1.0);
	float mag_edge = clamp(COLOR.g, 0.0, 1.0);
	float slope_shade = clamp(COLOR.b, 0.0, 1.0);
	float powered = clamp(COLOR.a, 0.0, 1.0);
	vec3 sample_pos = world_pos + world_origin_offset;
	vec3 wn = normalize(world_nrm);
	vec3 weights = pow(abs(wn), vec3(4.0));
	weights /= weights.x + weights.y + weights.z;
	vec3 sides = sign(wn);
	vec2 uv_x = vec2(-sides.x * sample_pos.z, sample_pos.y) * custom_tex_scale;
	vec2 uv_y = vec2(sample_pos.x, -sides.y * sample_pos.z) * custom_tex_scale;
	vec2 uv_z = vec2(sides.z * sample_pos.x, sample_pos.y) * custom_tex_scale;
	float angle = radians(37.0);
	mat2 rotation = mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle)));
	vec2 secondary_x = rotation * uv_x * 0.37;
	vec2 secondary_y = rotation * uv_y * 0.37;
	vec2 secondary_z = rotation * uv_z * 0.37;
	vec2 mag_x = uv_x * 1.45;
	vec2 mag_y = uv_y * 1.45;
	vec2 mag_z = uv_z * 1.45;

	// Triplanar-aware coordinates so steep 70-deg curve walls never stretch
	vec2 grain_uv = mix(sample_pos.xz, vec2(sample_pos.x + sample_pos.z, sample_pos.y * 1.15), clamp(1.0 - abs(wn.y), 0.0, 1.0));

	// Multi-scale procedural sand grain & wind ripples
	float fine_grain = value_noise(grain_uv * 24.0);
	float coarse_grain = value_noise(grain_uv * 4.5 + vec2(13.7, -8.2));
	float grain = mix(fine_grain, coarse_grain, 0.45) - 0.5;

	float r0 = sand_ripples(sample_pos.xz);
	float rx = sand_ripples(sample_pos.xz + vec2(0.08, 0.0));
	float rz = sand_ripples(sample_pos.xz + vec2(0.0, 0.08));
	vec2 ripple_grad = vec2(rx - r0, rz - r0) / 0.08;

	// Subtle contour / magnetic field lines on magnetized iron-sand
	float contour = abs(fract(sample_pos.y * 1.15) - 0.5) * 2.0;
	float contour_line = smoothstep(0.90, 0.99, contour) * mag;
	float brushed = (value_noise(vec2(grain_uv.x * 16.0, grain_uv.y * 2.5)) - 0.5) * mag;

	// Painterly warm-terracotta loose sand vs sleek obsidian magnetized iron-sand
	vec3 base_loose = mix(loose_shadow_tint, loose_color, clamp(slope_shade * 1.08 + r0 * 0.09, 0.0, 1.0));
	base_loose *= (1.0 + grain * grain_strength * 1.45);

	vec3 base_mag = magnetized_color * (1.0 + grain * grain_strength * 0.55 + brushed * 0.16);
	float loose_roughness = 0.93 - r0 * 0.03;
	float mag_roughness = 0.54;
	if (custom_detail_blend > 0.001) {
		vec3 tex_col = mix(sample_triplanar(loose_albedo_tex, uv_x, uv_y, uv_z, weights),
			sample_triplanar(loose_albedo_tex, secondary_x, secondary_y, secondary_z, weights), 0.28);
		vec3 rel = tex_col / max((tex_col.r + tex_col.g + tex_col.b) / 3.0, 0.25);
		base_loose *= mix(vec3(1.0), clamp(rel, vec3(0.65), vec3(1.45)), 0.38 * custom_detail_blend);
		float loose_r = mix(sample_triplanar(loose_roughness_tex, uv_x, uv_y, uv_z, weights).r,
			sample_triplanar(loose_roughness_tex, secondary_x, secondary_y, secondary_z, weights).r, 0.28);
		loose_roughness = clamp(loose_roughness + (loose_r - 0.5) * 0.10 * custom_detail_blend, 0.86, 0.98);

		vec3 mag_col = sample_triplanar(mag_albedo_tex, mag_x, mag_y, mag_z, weights);
		float lum = dot(mag_col, vec3(0.2126, 0.7152, 0.0722));
		base_mag *= mix(1.0, clamp(lum / 0.35, 0.72, 1.32), 0.35 * custom_detail_blend);
		float mag_r = sample_triplanar(mag_roughness_tex, mag_x, mag_y, mag_z, weights).r;
		mag_roughness = clamp(mix(0.54, mag_r * 0.44 + 0.36, custom_detail_blend), 0.38, 0.82);
	}
	base_mag += em_glow_color * contour_line * 0.08;

	vec3 albedo_col = mix(base_loose, base_mag, mag);
	albedo_col *= mix(0.84, 1.10, slope_shade);

	vec2 ripple_slope = -ripple_grad * ripple_strength * (1.0 - mag * 0.75)
		+ vec2(grain * 0.08, brushed * 0.14);
	vec3 slope = vec3(ripple_slope.x, 0.0, ripple_slope.y);
	if (custom_normal_blend > 0.001) {
		// Undo the secondary UV rotation on its sampled slopes before blending.
		mat2 inverse_rotation = transpose(rotation);
		vec3 loose_slope = triplanar_slope(
			mix(normal_slope(loose_normal_tex, uv_x), inverse_rotation * normal_slope(loose_normal_tex, secondary_x), 0.28),
			mix(normal_slope(loose_normal_tex, uv_y), inverse_rotation * normal_slope(loose_normal_tex, secondary_y), 0.28),
			mix(normal_slope(loose_normal_tex, uv_z), inverse_rotation * normal_slope(loose_normal_tex, secondary_z), 0.28),
			sides, weights);
		vec3 mag_slope = triplanar_slope(normal_slope(mag_normal_tex, mag_x),
			normal_slope(mag_normal_tex, mag_y), normal_slope(mag_normal_tex, mag_z), sides, weights);
		slope = mix(slope, mix(loose_slope, mag_slope, mag), custom_normal_blend);
	}
	// Project the blended slope onto the terrain's tangent plane so flat maps preserve wn.
	vec3 final_world_nrm = normalize(wn + 0.85 * (slope - wn * dot(wn, slope)));
	NORMAL = normalize((VIEW_MATRIX * vec4(final_world_nrm, 0.0)).xyz);

	albedo_col = mix(albedo_col, vec3(0.10, 0.12, 0.21), unstable * 0.70);
	ALBEDO = clamp(albedo_col, vec3(0.0), vec3(1.0));
	ROUGHNESS = mix(loose_roughness, mag_roughness, mag);
	METALLIC = mix(0.0, 0.46, mag);
	SPECULAR = mix(0.18, 0.36, mag);

	// Journey-style sun-glint micro sparkles on loose desert sand
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.6);
	float sparkle_cell = hash21(floor(sample_pos.xz * 18.0 + VIEW.xz * 3.5));
	float sand_glint = smoothstep(0.982, 0.999, sparkle_cell) * (1.0 - mag) * clamp(final_world_nrm.y, 0.0, 1.0) * mix(0.65, 1.0, fresnel) * glint_strength;

	// Crisp electromagnetic Fresnel rim + bright transition edge on magnetized sand
	float pulse = 0.86 + 0.14 * sin(TIME * 3.2 + sample_pos.y * 3.0);
	float em_factor = (fresnel * mag * em_rim_strength + mag_edge * em_edge_strength + contour_line * 0.24) * pulse;
	vec3 em_emission = em_glow_color * em_factor;
	em_emission *= mix(1.0, 0.45, unstable);

	// Flowing electric current on energized magnetized paths
	float arc_wave = 0.5 + 0.5 * sin(sample_pos.x * 3.0 - sample_pos.z * 2.5 - TIME * 7.5);
	float sparkle = smoothstep(0.62, 0.95, value_noise(sample_pos.xz * 7.0 + vec2(TIME * 2.4, -TIME * 1.7)));
	float power_intensity = powered * (0.38 + 0.42 * arc_wave + 0.55 * sparkle) * power_glow_strength;
	vec3 power_emission = mix(em_glow_color, power_color, arc_wave * 0.75 + sparkle * 0.25) * power_intensity;

	float ridge_a = 1.0 - abs(value_noise(world_pos.xz * 4.2 + vec2(world_pos.y * 2.6, -world_pos.y * 2.0)) * 2.0 - 1.0);
	float ridge_b = 1.0 - abs(value_noise(world_pos.xz * 8.4 + vec2(-world_pos.y * 3.1, world_pos.y * 2.4)) * 2.0 - 1.0);
	float crack = max(smoothstep(0.76, 0.94, ridge_a), smoothstep(0.80, 0.96, ridge_b) * 0.75);
	float u_pulse = 0.68 + 0.32 * sin(TIME * 11.0 + world_pos.y * 5.0);
	vec3 unstable_col = mix(unstable_core_color, unstable_crack_color, crack);
	vec3 unstable_emission = unstable_col * unstable * (0.22 + fresnel * 1.5 + mag_edge * 0.8 + crack * 4.6) * u_pulse;
	vec2 plate_uv = vec2(sample_pos.x + sample_pos.y * 0.68, sample_pos.z - sample_pos.y * 0.73) * 1.55;
	plate_uv.x += mod(floor(plate_uv.y), 2.0) * 0.5;
	vec2 plate_cell = fract(plate_uv);
	vec2 plate_edge = min(plate_cell, 1.0 - plate_cell);
	float edge_dist = min(plate_edge.x, plate_edge.y);
	float seam = 1.0 - smoothstep(0.018, 0.034, edge_dist);
	float bevel = smoothstep(0.025, 0.045, edge_dist) * (1.0 - smoothstep(0.045, 0.072, edge_dist));
	vec3 forged_albedo = vec3(0.27, 0.23, 0.20) * (1.0 - seam * 0.64 + bevel * 0.42);
	vec3 forged_emission = vec3(1.0, 0.56, 0.14) * (0.045 + fresnel * 1.05 + mag_edge * 0.68 + bevel * 0.24 + contour_line * 0.44);
	ALBEDO = mix(ALBEDO, forged_albedo, hardened);
	METALLIC = mix(METALLIC, 0.88, hardened);
	ROUGHNESS = mix(ROUGHNESS, 0.25, hardened);
	EMISSION = mix(em_emission + power_emission + sun_glint_color * sand_glint + unstable_emission, forged_emission, hardened);
	if (magnet_state == 2) {
		float fissure = smoothstep(0.66, 0.93, crack);
		float pulse = 0.65 + 0.35 * sin(TIME * 34.0 + world_pos.y * 9.0);
		ALBEDO = vec3(0.19, 0.012, 0.045);
		EMISSION = vec3(0.9, 0.012, 0.12) * (0.35 + fresnel) +
			vec3(1.0, 0.035, 0.31) * fissure * (1.1 + 2.5 * pulse);
	}
	if (magnet_state == 3) {
		float radius = length(world_pos - NODE_POSITION_WORLD);
		float phase = fract(radius * 1.8 - TIME * 3.6);
		float ripple = smoothstep(0.65, 0.86, phase) * (1.0 - smoothstep(0.88, 0.99, phase));
		ALBEDO = vec3(0.085, 0.012, 0.23);
		EMISSION = vec3(0.38, 0.045, 0.95) * (0.45 + fresnel) +
			vec3(1.0, 0.12, 0.85) * ripple * 2.3;
	}
	if (resonance_glow > 0.01) {
		float wave = fract(world_pos.y * 0.85 - TIME * 3.2);
		float band = smoothstep(0.62, 0.85, wave) * (1.0 - smoothstep(0.87, 0.98, wave));
		float beat = 0.72 + 0.28 * sin(TIME * 16.0);
		vec3 res_col = mix(vec3(0.24, 0.94, 1.0), vec3(0.98, 0.32, 0.96), 0.5 + 0.5 * sin(TIME * 6.0 + world_pos.y * 1.5));
		EMISSION += res_col * resonance_glow * (0.45 + fresnel * 1.6 + band * 3.4) * beat;
	}
}
