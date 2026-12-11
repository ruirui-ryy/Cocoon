shader_type sky;

float star_hash(vec2 cell) {
	vec3 p = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void sky() {
	vec3 zenith = vec3(0.015, 0.024, 0.062);
	vec3 twilight = vec3(0.055, 0.068, 0.145);
	vec3 horizon = vec3(0.26, 0.095, 0.165);
	vec3 ember = vec3(0.48, 0.17, 0.21);
	vec3 ground = vec3(0.045, 0.048, 0.085);
	vec3 moon_dir = vec3(0.604, 0.342, 0.720);
	if (LIGHT0_ENABLED) {
		moon_dir = LIGHT0_DIRECTION;
	}
	float height = EYEDIR.y;
	vec3 horizon_dir = normalize(vec3(moon_dir.x, 0.0, moon_dir.z + 0.00001));
	float ember_glow = pow(max(dot(EYEDIR, horizon_dir), 0.0), 9.0) * exp(-abs(height) * 14.0);
	vec3 color = mix(horizon, ember, ember_glow * 0.72);
	color = mix(color, twilight, smoothstep(0.0, 0.23, height));
	color = mix(color, zenith, smoothstep(0.12, 0.92, height));
	color = mix(color, ground, smoothstep(0.0, 0.12, -height));

	float moon_distance = length(EYEDIR - moon_dir);
	float disc = 1.0 - smoothstep(0.013, 0.015, moon_distance);
	float corona = exp(-moon_distance * 42.0) * 0.19;
	vec3 moon_color = vec3(0.67, 0.78, 0.96);
	color += moon_color * (disc * 0.72 + corona);

	if (height > 0.06) {
		// Project the upper hemisphere onto a seamless grid.
		vec2 grid = EYEDIR.xz / (1.0 + height) * 210.0;
		vec2 cell = floor(grid);
		float seed = star_hash(cell);
		vec2 center = vec2(star_hash(cell + 17.0), star_hash(cell - 43.0)) * 0.56 + 0.22;
		float radius = mix(0.045, 0.115, star_hash(cell + 61.0));
		float star = 1.0 - smoothstep(radius * 0.35, radius, length(fract(grid) - center));
		float visibility = smoothstep(0.06, 0.23, height) * smoothstep(0.03, 0.17, moon_distance);
		color += moon_color * star * visibility * smoothstep(0.969, 0.999, seed) * 1.1;
	}
	COLOR = color;
}
