shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha;

uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform sampler2D fluid_tex : filter_linear, repeat_disable;
uniform bool molten = false;

varying vec3 v_world_pos;
varying float v_depth;
varying float v_speed;

void vertex() {
	vec2 grid_uv = (VERTEX.xz + vec2(256.0)) / 512.0;
	vec2 terrain_uv = (grid_uv * 256.0 + vec2(0.5)) / 257.0;
	vec2 fluid_uv = (grid_uv * 128.0 + vec2(0.5)) / 129.0;
	float solid_h = texture(height_tex, terrain_uv).r;
	vec4 f = texture(fluid_tex, fluid_uv);
	v_depth = molten ? f.g : f.r;
	v_speed = f.b;
	VERTEX.y = solid_h + (v_depth >= 0.04 ? v_depth + 0.03 : -0.15);
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (v_depth < 0.038) {
		discard;
	}
	float depth = v_depth;
	vec2 p = v_world_pos.xz;
	float t = TIME;
	if (molten) {
		float fold = sin(p.x * 0.53 + sin(p.y * 0.48) * 2.1 - t * 0.52);
		float fissure = 1.0 - smoothstep(0.08, 0.26, abs(fold + sin(p.y * 0.62 + t * 0.28) * 0.48));
		float hot = fissure * (0.68 + 0.32 * sin(p.y * 0.8 + t * 1.6));
		ALBEDO = mix(vec3(0.29, 0.047, 0.02), vec3(1.0, 0.37, 0.047), hot);
		EMISSION = vec3(0.54, 0.068, 0.008) + vec3(2.0, 0.49, 0.05) * hot;
		ROUGHNESS = 0.68;
		ALPHA = 1.0;
	} else {
		float swell = sin(p.x * 0.37 - p.y * 0.61 + t * 1.27);
		float ripple = sin(p.y * 1.03 + p.x * 0.51 - t * 2.7 + swell * 1.6);
		float chop = sin(p.x * 1.43 - p.y * 1.62 + t * 1.8 + ripple * 0.6);
		float foam = smoothstep(0.72, 1.26, swell * 0.35 + ripple * 0.40 + chop * 0.25 + v_speed * 0.46) *
			smoothstep(0.12, 0.85, v_speed + 0.20) * (1.0 - smoothstep(0.35, 2.7, depth));
		float fresnel = pow(1.0 - abs(dot(NORMAL, VIEW)), 3.0);
		vec3 water = mix(vec3(0.017, 0.45, 0.65), vec3(0.012, 0.19, 0.39), smoothstep(0.1, 4.0, depth));
		ALBEDO = mix(water * (0.91 + ripple * 0.09), vec3(0.78, 0.96, 1.0), foam * 0.83 + fresnel * 0.13);
		EMISSION = ALBEDO * 0.16;
		ROUGHNESS = 0.17 + foam * 0.37;
		ALPHA = clamp(0.35 + depth * 0.15 + fresnel * 0.19 + foam * 0.25, 0.0, 0.91);
	}
}
