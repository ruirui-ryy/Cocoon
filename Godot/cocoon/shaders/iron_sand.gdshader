shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 loose_color : source_color = vec3(0.66, 0.29, 0.19);       // Warm terracotta desert iron-sand
uniform vec3 loose_shadow_tint : source_color = vec3(0.38, 0.16, 0.18); // Rich dusty plum-ochre shadow crevices
uniform vec3 magnetized_color : source_color = vec3(0.11, 0.14, 0.18);  // Deep obsidian iron-steel
uniform vec3 em_glow_color : source_color = vec3(0.20, 0.88, 1.0);
uniform vec3 power_color : source_color = vec3(1.0, 0.82, 0.28);
uniform vec3 sun_glint_color : source_color = vec3(1.0, 0.92, 0.72);

uniform float em_rim_strength : hint_range(0.0, 4.0) = 1.45;
uniform float em_edge_strength : hint_range(0.0, 4.0) = 1.25;
uniform float power_glow_strength : hint_range(0.0, 6.0) = 2.60;
uniform float grain_strength : hint_range(0.0, 0.35) = 0.11;
uniform float ripple_strength : hint_range(0.0, 0.45) = 0.20;
uniform float glint_strength : hint_range(0.0, 2.0) = 0.65;
uniform vec3 world_origin_offset = vec3(0.0, 0.0, 0.0);

// Optional drop-in PBR normal maps (supports Poly Haven / ambientCG / Fab textures)
uniform sampler2D loose_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D mag_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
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

vec3 sample_triplanar_normal(sampler2D tex, vec3 pos, vec3 nrm, float scale) {
	vec3 w = pow(abs(nrm), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.0001);
	vec3 nx = texture(tex, pos.zy * scale).rgb * 2.0 - 1.0;
	vec3 ny = texture(tex, pos.xz * scale).rgb * 2.0 - 1.0;
	vec3 nz = texture(tex, pos.xy * scale).rgb * 2.0 - 1.0;
	if (flip_dx_normal_y) {
		nx.y = -nx.y;
		ny.y = -ny.y;
		nz.y = -nz.y;
	}
	return normalize(nx * w.x + ny * w.y + nz * w.z);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float mag = clamp(COLOR.r, 0.0, 1.0);
	float mag_edge = clamp(COLOR.g, 0.0, 1.0);
	float slope_shade = clamp(COLOR.b, 0.0, 1.0);
	float powered = clamp(COLOR.a, 0.0, 1.0);
	vec3 sample_pos = world_pos + world_origin_offset;
	vec3 wn = normalize(world_nrm);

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
	base_mag += em_glow_color * contour_line * 0.08;

	vec3 albedo_col = mix(base_loose, base_mag, mag);
	albedo_col *= mix(0.84, 1.10, slope_shade);

	// Procedural micro-normal perturbation (plus optional custom PBR normal maps)
	vec3 proc_n = normalize(vec3(
		-ripple_grad.x * ripple_strength * (1.0 - mag * 0.75) + grain * 0.08,
		-ripple_grad.y * ripple_strength * (1.0 - mag * 0.75) + brushed * 0.14,
		1.0
	));
	if (custom_normal_blend > 0.001) {
		vec3 tex_loose = sample_triplanar_normal(loose_normal_tex, sample_pos, wn, custom_tex_scale);
		vec3 tex_mag = sample_triplanar_normal(mag_normal_tex, sample_pos, wn, custom_tex_scale * 1.3);
		vec3 tex_n = normalize(mix(tex_loose, tex_mag, mag));
		proc_n = normalize(mix(proc_n, tex_n, custom_normal_blend));
	}
	NORMAL_MAP = proc_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.85;

	ALBEDO = clamp(albedo_col, vec3(0.0), vec3(1.0));
	ROUGHNESS = mix(0.88 - r0 * 0.05, 0.28, mag);
	METALLIC = mix(0.06, 0.84, mag);

	// Journey-style sun-glint micro sparkles on loose desert sand
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.6);
	float sparkle_cell = hash21(floor(sample_pos.xz * 18.0 + VIEW.xz * 3.5));
	float sand_glint = smoothstep(0.982, 0.999, sparkle_cell) * (1.0 - mag) * clamp(wn.y, 0.0, 1.0) * glint_strength;

	// Crisp electromagnetic Fresnel rim + bright transition edge on magnetized sand
	float pulse = 0.86 + 0.14 * sin(TIME * 3.2 + sample_pos.y * 3.0);
	float em_factor = (fresnel * mag * em_rim_strength + mag_edge * em_edge_strength + contour_line * 0.24) * pulse;
	vec3 em_emission = em_glow_color * em_factor;

	// Flowing electric current on energized magnetized paths
	float arc_wave = 0.5 + 0.5 * sin(sample_pos.x * 3.0 - sample_pos.z * 2.5 - TIME * 7.5);
	float sparkle = smoothstep(0.62, 0.95, value_noise(sample_pos.xz * 7.0 + vec2(TIME * 2.4, -TIME * 1.7)));
	float power_intensity = powered * (0.38 + 0.42 * arc_wave + 0.55 * sparkle) * power_glow_strength;
	vec3 power_emission = mix(em_glow_color, power_color, arc_wave * 0.75 + sparkle * 0.25) * power_intensity;

	EMISSION = em_emission + power_emission + sun_glint_color * sand_glint;
}
