shader_type spatial;
// Squad ground effect disc (SQ-FX-B). One flat plane in the XZ plane draws an AoE ring, a filled
// area or an arc sector. Gameplay size arrives as the node scale, so the shader works on the
// normalised UV radius and never invents a range.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 color : source_color = vec4(0.5, 0.95, 1.0, 1.0);
uniform vec4 color2 : source_color = vec4(1.0, 1.0, 1.0, 1.0);
// 0 = ring band, 1 = filled soft disc, 2 = arc sector centred on local +X (angle_a..angle_b).
uniform int style = 0;
uniform float ring_inner : hint_range(0.0, 1.0) = 0.82;
uniform float ring_outer : hint_range(0.0, 1.0) = 1.0;
uniform float soft : hint_range(0.0, 0.5) = 0.06;
uniform float angle_a = -3.14159265;
uniform float angle_b = 3.14159265;
uniform float energy : hint_range(0.0, 8.0) = 1.6;
uniform float alpha : hint_range(0.0, 1.0) = 1.0;
// Pixel steps across the disc (0 = smooth). Keeps the cartoon hard-edge look at any radius.
uniform float pixels : hint_range(0.0, 96.0) = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float a = 0.0;
	if (style == 0) {
		a = smoothstep(ring_inner - soft, ring_inner + soft, r)
			* (1.0 - smoothstep(ring_outer - soft, ring_outer + soft, r));
	} else if (style == 1) {
		a = 1.0 - smoothstep(ring_inner, max(ring_outer, ring_inner + 0.001), r);
	} else {
		float da = mod(ang - angle_a + 6.2831853, 6.2831853);
		float span = max(angle_b - angle_a, 0.0001);
		float ang_mask = smoothstep(0.0, soft * span, da)
			* (1.0 - smoothstep(span - soft * span, span, da));
		float band = smoothstep(ring_inner - soft, ring_inner + soft, r)
			* (1.0 - smoothstep(ring_outer - soft, ring_outer + soft, r));
		a = band * ang_mask;
	}
	if (pixels > 0.0) {
		vec2 cell = (floor(UV * pixels) + 0.5) / pixels;
		float qr = length(cell * 2.0 - 1.0);
		a *= 1.0 - 0.45 * step(0.5, abs(qr - r) * pixels);
	}
	vec3 col = mix(color.rgb, color2.rgb, clamp(1.0 - r, 0.0, 1.0) * 0.3);
	ALBEDO = col * energy;
	ALPHA = clamp(a * color.a * alpha, 0.0, 1.0);
}
