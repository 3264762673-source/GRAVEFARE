shader_type spatial;
// Squad hero glow outline (SQ-FX-B, FX-SQ-05). A rim shader on a shell slightly larger than the
// hero: only the silhouette edge lights up, so it reads as a glowing contour without hiding the
// body. Gold during overclock; it follows its owner and fades out.
render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.82, 0.35, 1.0);
uniform float energy : hint_range(0.0, 8.0) = 2.0;
uniform float power : hint_range(0.6, 6.0) = 2.6;
uniform float level : hint_range(0.0, 1.0) = 1.0;
uniform float pulse : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float facing = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float rim = pow(1.0 - facing, power);
	float glow = rim * level * (0.8 + 0.5 * pulse);
	ALBEDO = color.rgb * energy * glow;
	ALPHA = clamp(glow, 0.0, 1.0);
}
