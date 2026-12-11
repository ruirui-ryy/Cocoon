shader_type spatial;

uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform sampler2D fluid_tex : filter_linear, repeat_disable;

varying vec3 world_pos;
varying vec2 terrain_uv;
varying vec2 fluid_uv;

void vertex() {
	vec2 grid_uv = (VERTEX.xz + vec2(256.0)) / 512.0;
	terrain_uv = (grid_uv * 256.0 + vec2(0.5)) / 257.0;
	fluid_uv = (grid_uv * 128.0 + vec2(0.5)) / 129.0;
	vec2 step_x = vec2(1.0 / 257.0, 0.0);
	vec2 step_z = step_x.yx;
	VERTEX.y = texture(height_tex, terrain_uv).r;
	float h_l = texture(height_tex, terrain_uv - step_x).r;
	float h_r = texture(height_tex, terrain_uv + step_x).r;
	float h_d = texture(height_tex, terrain_uv - step_z).r;
	float h_u = texture(height_tex, terrain_uv + step_z).r;
	NORMAL = normalize(vec3(h_l - h_r, 4.0, h_d - h_u));
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float contour(float altitude, float interval, float aa, float width) {
	float stripe = abs(fract(altitude / interval + 0.5) - 0.5) * interval;
	return 1.0 - smoothstep(width, width + aa, stripe);
}

void fragment() {
	vec3 terrain = texture(height_tex, terrain_uv).rgb;
	vec2 fluid = texture(fluid_tex, fluid_uv).rg;
	float sand_ratio = clamp(terrain.g / 4.0, 0.0, 1.0);
	float obsidian_ratio = clamp(terrain.b / 1.3, 0.0, 1.0);
	float wetness = smoothstep(0.02, 0.09, fluid.r) * 0.72;
	float heat = smoothstep(0.02, 0.09, fluid.g) * 0.86;
	float bands = sin(world_pos.y * 1.25 + sin(world_pos.x * 0.053) * 0.9);
	float grain = sin(world_pos.x * 6.37 + world_pos.z * 4.12) * sin(world_pos.z * 7.61);
	float grain_fade = 1.0 - smoothstep(24.0, 85.0, length(CAMERA_POSITION_WORLD - world_pos));
	vec3 sand = mix(vec3(0.37, 0.14, 0.069), vec3(0.69, 0.35, 0.15), 0.55 + bands * 0.21);
	sand *= 1.0 - 0.48 * wetness;
	vec3 basalt = vec3(0.12, 0.105, 0.105) + bands * vec3(0.042, 0.028, 0.022);
	float glass = smoothstep(0.0, 0.65, obsidian_ratio);
	float crack = pow(1.0 - abs(sin(world_pos.x * 0.68 + sin(world_pos.z * 0.79) * 2.0) *
		sin(world_pos.z * 0.59 + sin(world_pos.x * 0.42))), 18.0);
	vec3 base = mix(mix(basalt, sand, smoothstep(0.0, 0.65, sand_ratio)),
		vec3(0.085, 0.062, 0.125), glass);
	float distance_to_eye = length(CAMERA_POSITION_WORLD - world_pos);
	float pixel_span = fwidth(world_pos.y);
	float aa = clamp(pixel_span * 0.75, 0.018, 0.55);
	float minor = contour(world_pos.y, 2.0, aa, 0.035) *
		(1.0 - smoothstep(0.38, 1.35, pixel_span)) * (1.0 - smoothstep(70.0, 265.0, distance_to_eye));
	float major = contour(world_pos.y, 10.0, aa, 0.085) *
		(1.0 - smoothstep(140.0, 430.0, distance_to_eye));
	ALBEDO = base * (1.0 + grain * grain_fade * 0.045) * (1.0 - max(minor * 0.23, major * 0.37));
	ROUGHNESS = mix(0.92 - wetness * 0.31, 0.19, glass);
	SPECULAR = mix(0.24, 0.63, glass);
	EMISSION = vec3(0.9, 0.18, 0.035) * heat * (0.10 + crack * 0.19)
		+ vec3(0.22, 0.055, 0.34) * glass * crack * 0.12;
}
