shader_type spatial;
// Squad-mode data debris (SQ-FX-A): a flat-shaded, unlit chunk of hard "data" — a coloured block
// (confetti cube) or a broken character glyph. `glyph > 0` carves a random blocky character out of
// the quad; `fade` dissolves it. Never a realistic blood material (design.md §9 降级 4).
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled;

uniform vec4 color : source_color = vec4(0.35, 0.95, 1.0, 1.0);
uniform vec4 color_edge : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float seed = 0.0;
uniform float glyph : hint_range(0.0, 1.0) = 0.0;
uniform float fade : hint_range(0.0, 1.0) = 0.0;
uniform float pixels : hint_range(3.0, 12.0) = 5.0;

float h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void fragment() {
	float keep = 1.0;
	if (glyph > 0.5) {
		vec2 cell = floor(UV * pixels);
		float bit = h11(cell.x * 7.7 + cell.y * 13.3 + seed * 51.0);
		// Leave the centre band solid so every fragment still reads as a glyph stroke.
		float solid = step(abs(cell.x * 2.0 - (pixels - 1.0)), 1.0) * step(abs(cell.y * 2.0 - (pixels - 1.0)), 1.5);
		keep = (bit > 0.42) ? 1.0 : solid;
		if (keep < 0.5) {
			discard;
		}
	}
	if (fade > 0.0) {
		vec2 cell = floor(UV * pixels);
		if (h11(cell.x * 3.7 + cell.y * 9.1 + seed * 71.0) < fade) {
			discard;
		}
	}
	vec2 c = abs(UV - 0.5) * 2.0;
	float rim = smoothstep(0.55, 1.0, max(c.x, c.y));
	ALBEDO = mix(color.rgb, color_edge.rgb, rim * 0.7);
}
