shader_type spatial;
// ROLE-05-ART calibration completion: a pixel-stepped white core with a hard four-point star.
// Only one quad uses this shader; brightness is driven by the energy uniform.
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, shadows_disabled;

uniform vec4 core_color : source_color = vec4(0.94, 0.99, 1.0, 1.0);
uniform float energy : hint_range(0.0, 6.0) = 1.0;
uniform float pixels : hint_range(8.0, 96.0) = 40.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	vec2 q = floor(p * pixels * 0.5) / (pixels * 0.5);
	float r = length(q);
	float glow = pow(max(0.0, 1.0 - r), 2.2);
	float star = max(0.0, 1.0 - abs(q.x) * 7.0) * max(0.0, 1.0 - abs(q.y) * 1.3)
		+ max(0.0, 1.0 - abs(q.y) * 7.0) * max(0.0, 1.0 - abs(q.x) * 1.3);
	float a = clamp(glow * 0.85 + star * 0.55, 0.0, 1.0) * energy;
	ALBEDO = core_color.rgb * (0.6 + glow * 0.8 + star * 0.9) * energy;
	ALPHA = clamp(a, 0.0, 1.0);
}
