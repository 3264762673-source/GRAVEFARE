shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.19, 0.78, 1.0, 0.82);
instance uniform float progress = 0.0;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	float angle = atan(p.y, p.x);
	float outer = 1.0 - smoothstep(0.91, 0.98, r);
	float rim = smoothstep(0.80, 0.88, r) * outer;
	float spokes = pow(abs(cos(angle * 6.0)), 24.0) * smoothstep(0.25, 0.5, r) * outer;
	float ripple = 1.0 - smoothstep(0.025, 0.075, abs(r - fract(progress * 3.0) * 0.78));
	float inner = (1.0 - smoothstep(0.0, 0.78, r)) * 0.12;
	float alpha = (rim * 0.75 + spokes * 0.32 + ripple * 0.35 + inner) * tint.a;
	ALBEDO = tint.rgb;
	EMISSION = tint.rgb * 0.65;
	ALPHA = alpha;
}
