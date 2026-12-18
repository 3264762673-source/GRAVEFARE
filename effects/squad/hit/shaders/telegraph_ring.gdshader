shader_type spatial;
// Squad-mode ground danger ring (SQ-FX-A, FX-SQ-03). Drawn flat on the ground; the bright rim sits
// at the real gameplay radius, and a thin inner ring sweeps from the rim to the centre as
// `progress` goes 0 -> 1, so it lands exactly when the attack fires (duration = gameplay windup).
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.16, 0.22, 1.0);
uniform vec4 color_fill : source_color = vec4(1.0, 0.3, 0.3, 1.0);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float alpha : hint_range(0.0, 1.0) = 0.75;
uniform float rim_width : hint_range(0.01, 0.3) = 0.07;
uniform float block_px = 42.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 c = (UV - 0.5) * 2.0;
	float r = length(c);
	if (r > 1.0) {
		discard;
	}
	vec2 block = floor(c * block_px);
	float n = hash(block);
	float rim = 1.0 - smoothstep(1.0 - rim_width, 1.0, r);
	rim = max(rim, smoothstep(1.0 - rim_width * 1.6, 1.0 - rim_width, r) * 0.5);
	// Sweep ring: starts at the rim (progress 0) and reaches the centre (progress 1).
	float sweep_r = 1.0 - progress;
	float sweep = exp(-pow((r - sweep_r) / (0.04 + rim_width * 0.4), 2.0));
	float fill = 0.10 + 0.10 * n;
	float a = (fill + rim * 0.85 + sweep * 0.8) * alpha;
	// Dither the inner fill so it reads as data, not a smoke decal.
	a *= mix(0.55, 1.0, step(0.35, n));
	vec3 col = mix(color_fill.rgb, color.rgb, clamp(rim + sweep, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
