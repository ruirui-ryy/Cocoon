shader_type spatial;

varying vec3 world_pos;
varying vec4 layers;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	layers = COLOR;
}

float contour(float altitude, float interval, float aa, float width) {
	float stripe = abs(fract(altitude / interval + 0.5) - 0.5) * interval;
	return 1.0 - smoothstep(width, width + aa, stripe);
}

void fragment() {
	float bands = sin(world_pos.y * 1.25 + sin(world_pos.x * 0.053) * 0.9);
	float grain = sin(world_pos.x * 6.37 + world_pos.z * 4.12) * sin(world_pos.z * 7.61);
	float grain_fade = 1.0 - smoothstep(24.0, 85.0, length(CAMERA_POSITION_WORLD - world_pos));
	vec3 sand = mix(vec3(0.37, 0.14, 0.069), vec3(0.69, 0.35, 0.15), 0.55 + bands * 0.21);
	sand *= 1.0 - 0.48 * layers.b;
	vec3 basalt = vec3(0.12, 0.105, 0.105) + bands * vec3(0.042, 0.028, 0.022);
	float glass = smoothstep(0.0, 0.65, layers.g);
	float crack = pow(1.0 - abs(sin(world_pos.x * 0.68 + sin(world_pos.z * 0.79) * 2.0) *
		sin(world_pos.z * 0.59 + sin(world_pos.x * 0.42))), 18.0);
	vec3 base = mix(mix(basalt, sand, smoothstep(0.0, 0.65, layers.r)),
		vec3(0.085, 0.062, 0.125), glass);
	float distance_to_eye = length(CAMERA_POSITION_WORLD - world_pos);
	float pixel_span = fwidth(world_pos.y);
	float aa = clamp(pixel_span * 0.75, 0.018, 0.55);
	float minor = contour(world_pos.y, 2.0, aa, 0.035) *
		(1.0 - smoothstep(0.38, 1.35, pixel_span)) * (1.0 - smoothstep(70.0, 265.0, distance_to_eye));
	float major = contour(world_pos.y, 10.0, aa, 0.085) *
		(1.0 - smoothstep(140.0, 430.0, distance_to_eye));
	ALBEDO = base * (1.0 + grain * grain_fade * 0.045) * (1.0 - max(minor * 0.23, major * 0.37));
	ROUGHNESS = mix(0.92 - layers.b * 0.31, 0.19, glass);
	SPECULAR = mix(0.24, 0.63, glass);
	EMISSION = vec3(0.9, 0.18, 0.035) * layers.a * (0.10 + crack * 0.19)
		+ vec3(0.22, 0.055, 0.34) * glass * crack * 0.12;
}
