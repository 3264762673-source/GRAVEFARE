shader_type spatial;
// ROLE-05-ART melee calibration: chapter-coloured scanning ring.
// Shared by the ring torus, the laser-axe flow ribbon and the pooled energy motes; per-node fade
// uses the fade uniform so no material is duplicated per calibration.
// Pixel steps and a 24 Hz per-cell flicker keep it a data scan, not a smooth neon donut.
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, shadows_disabled;

uniform vec4 ring_color : source_color = vec4(0.271, 0.902, 0.980, 1.0);
uniform float energy : hint_range(0.0, 4.0) = 1.35;
// Layer fade. GeometryInstance3D.transparency is ignored on the Compatibility renderer, so the
// module drives brightness and alpha through this uniform and toggles node visibility instead.
uniform float fade : hint_range(0.0, 1.0) = 1.0;
// Fraction of the ring revealed by the scan, measured from UV.x = 0.25.
uniform float arc : hint_range(0.0, 1.0) = 1.0;
uniform float thickness : hint_range(0.0, 2.5) = 1.0;
uniform float pixels : hint_range(8.0, 128.0) = 56.0;

float h21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	float a = fract(UV.x - 0.25);
	float cell = floor(a * pixels);
	float revealed = step(a, arc);
	float edge = smoothstep(0.0, 0.015, arc - a) * (1.0 - smoothstep(0.015, 0.09, arc - a));
	float flick = 0.86 + 0.14 * h21(vec2(cell, floor(TIME * 24.0)));
	float band = (0.30 + 0.70 * revealed) * flick;
	vec3 col = ring_color.rgb * (band * 0.85 + edge * 1.9) * energy * thickness * fade;
	float alpha = clamp((band * 0.55 + edge * 0.9) * thickness, 0.0, 1.0) * fade;
	ALBEDO = col;
	ALPHA = alpha;
}
