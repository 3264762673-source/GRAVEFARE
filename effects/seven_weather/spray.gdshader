shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled;

uniform vec2 weather = vec2(0.0);
uniform float density : hint_range(0.0, 1.0) = 0.25;
varying float drift;

void vertex() {
	float n = float(INSTANCE_ID);
	float side = 2.0 * mod(n, 2.0) - 1.0;
	float layer = floor(n * 0.5);
	drift = weather.x * mix(0.8, 0.35, weather.y) + 2.07 * n;
	float x = side * (2.5 + 0.83 * layer) + 0.63 * sin(drift * 0.72);
	float y = 1.05 + 0.07 * layer + 0.19 * cos(drift * 0.81);
	VERTEX.xy *= vec2(3.71 + layer, 0.91 + 0.15 * layer);
	VERTEX += vec3(x, y, 1.41 + 2.6 * layer);
}

void fragment() {
	vec2 p = 2.0 * UV - 1.0;
	float fold = 0.21 * sin(4.6 * p.x + drift) + 0.07 * sin(11.3 * p.x + drift * 1.41);
	p.y += (fold + p.x * 0.15) * (1.0 - p.y * p.y);
	float fringe = 1.0 - smoothstep(0.0, 0.95, p.x * p.x + 1.52 * p.y * p.y);
	float veil = 0.64 + 0.21 * cos(p.y * 6.0 - drift + fold * 5.0);
	veil += 0.15 * sin(18.0 * p.y + 4.0 * p.x + drift * 0.33);
	vec3 tint = mix(vec3(0.49, 0.76, 0.91), vec3(1.0, 0.78, 0.54), weather.y);
	ALBEDO = OUTPUT_IS_SRGB ? tint : pow(tint, vec3(2.2));
	float slope = VERTEX.y / max(-VERTEX.z, 0.01);
	ALPHA = fringe * veil * density * smoothstep(-0.16, -0.07, slope);
}
