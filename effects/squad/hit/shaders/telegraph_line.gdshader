shader_type spatial;
// Squad-mode aim line (SQ-FX-A, FX-SQ-03). A flat ground strip along the enemy's telegraph
// direction; a dithered bright band sweeps outward as `progress` goes 0 -> 1.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.16, 0.22, 1.0);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float alpha : hint_range(0.0, 1.0) = 0.7;
uniform float block_px = 40.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 block = floor(vec2(UV.x * block_px, UV.y * 6.0));
	float n = hash(block);
	float edge = smoothstep(0.0, 0.18, UV.y) * smoothstep(0.0, 0.18, 1.0 - UV.y);
	float head = exp(-pow((UV.x - progress) / 0.12, 2.0));
	float a = (0.22 + 0.12 * n + head * 0.9) * edge * alpha;
	a *= mix(0.6, 1.0, step(0.3, n));
	ALBEDO = color.rgb;
	ALPHA = clamp(a, 0.0, 1.0);
}
