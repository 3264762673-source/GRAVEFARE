shader_type spatial;
// Squad beam / tracer / light pillar (SQ-FX-B): one cylinder with a fade along its local Y axis.
// The script orients and scales it: vertical pillars (orbital, judgment, teleporter), horizontal
// tracers (bolts, rockets, kunai, coin absorb) and rising bars (cover wall) all reuse it.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 color : source_color = vec4(0.6, 0.95, 1.0, 1.0);
uniform vec4 color_tip : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float energy : hint_range(0.0, 8.0) = 1.8;
// Fraction of the length (local V, 0 = tail, 1 = head) that stays bright; the tail fades out.
uniform float head_pos : hint_range(0.0, 1.0) = 0.0;
uniform float fade_pow : hint_range(0.25, 4.0) = 1.0;
uniform float edge_glow : hint_range(0.0, 1.0) = 0.0;
// 0 = a hard cylinder, 1 = a soft light shaft whose silhouette fades (no visible rectangle edges).
uniform float soft_radius : hint_range(0.0, 1.0) = 0.3;

varying float v_along;

void vertex() {
	v_along = UV.y;
}

void fragment() {
	float k = smoothstep(head_pos, 1.0, v_along);
	float a = pow(clamp(k, 0.0, 1.0), fade_pow);
	float facing = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	a *= mix(1.0, pow(facing, 0.55), soft_radius);
	vec3 col = mix(color.rgb, color_tip.rgb, smoothstep(max(head_pos, 0.001), 1.0, v_along) * 0.8);
	col *= 1.0 + edge_glow * 0.8;
	ALBEDO = col * energy;
	ALPHA = clamp(a * color.a, 0.0, 1.0);
}
