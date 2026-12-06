shader_type canvas_item;

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform vec4 line_color : source_color = vec4(0.86, 0.97, 1.0, 0.55);

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void fragment() {
	vec2 centered = UV - vec2(0.5);
	float dist = length(centered) * 2.0;
	float angle = atan(centered.y, centered.x);

	float sector = floor((angle + 3.14159265) / 6.2831853 * 64.0);
	float seed = hash11(sector);
	float radial = fract(dist * 1.8 - TIME * (3.2 + seed * 2.4) + seed * 10.0);
	float streak = smoothstep(0.76, 0.96, hash11(sector + floor(TIME * 10.0) * 0.13)) * smoothstep(0.0, 0.25, radial) * (1.0 - smoothstep(0.45, 0.95, radial));

	float edge_mask = smoothstep(0.52, 1.08, dist);
	float alpha = streak * edge_mask * intensity * line_color.a;
	COLOR = vec4(line_color.rgb, alpha);
}
