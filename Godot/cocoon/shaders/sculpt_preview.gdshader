shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded;

uniform vec4 tint_color : source_color = vec4(0.32, 0.94, 1.0, 1.0);

uniform vec4 reference_tint : source_color = vec4(0.32, 0.94, 1.0, 1.0);

varying float v_profile;
varying float v_rise;
varying vec3 v_world_n;

void vertex() {
	v_profile = UV.x;
	v_rise = UV.y;
	v_world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float fade_h = smoothstep(0.012, 0.08, v_rise);
	float ndotl = dot(normalize(v_world_n), normalize(vec3(0.45, 0.82, 0.35)));
	float shade = mix(0.48, 1.15, clamp(ndotl * 0.5 + 0.5, 0.0, 1.0));

	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.2);

	float wave = pow(0.5 + 0.5 * sin(v_rise * 7.5 - TIME * 9.0), 3.0);
	float contour_half = 1.0 - smoothstep(0.0, 0.055, abs(fract(v_rise * 2.0 + 0.5) - 0.5));
	float contour_1m = 1.0 - smoothstep(0.0, 0.045, abs(fract(v_rise + 0.5) - 0.5));
	float seam = smoothstep(0.005, 0.06, v_rise) * (1.0 - smoothstep(0.08, 0.22, v_rise));
	float plateau_rim = smoothstep(0.75, 0.99, v_profile) * (1.0 - step(0.995, v_profile) * 0.35);

	vec3 base_col = mix(vec3(0.10, 0.52, 0.72), vec3(0.28, 0.94, 1.0), clamp(v_profile * 0.65 + wave * 0.35, 0.0, 1.0));
	base_col *= shade;
	vec3 glow_col = vec3(0.52, 0.98, 1.0) * (
		fresnel * 0.85
		+ wave * 0.42
		+ contour_half * 0.28
		+ contour_1m * 0.65
		+ seam * 0.85
		+ plateau_rim * 0.25
	);

	// Express the tint relative to the default cyan so manual previews keep their palette.
	vec3 tint = tint_color.rgb / reference_tint.rgb;
	ALBEDO = base_col * tint;
	EMISSION = glow_col * tint;
	ALPHA = fade_h * clamp(0.30 + fresnel * 0.34 + wave * 0.14 + contour_1m * 0.22 + seam * 0.28, 0.0, 0.86);
}
