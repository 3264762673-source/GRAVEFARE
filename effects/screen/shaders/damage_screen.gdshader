shader_type canvas_item;
// Damage edge redness (FX-02): all four edges tint red by hit strength, with a slow pulse at low
// health. Direction is shown by the HUD's own hit arcs, so this layer is non-directional.
uniform vec4 blood_color : source_color = vec4(0.75, 0.0, 0.04, 1.0);
uniform float hit : hint_range(0.0, 1.0) = 0.0;
uniform float low_health : hint_range(0.0, 1.0) = 0.0;
uniform float pulse : hint_range(0.0, 1.0) = 0.0;
uniform float edge_width : hint_range(0.05, 0.6) = 0.2;
// Pixel block size of the ragged edge (keeps the low-res look).
uniform float block_px = 8.0;
uniform float max_alpha : hint_range(0.0, 1.0) = 0.6;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 c = (SCREEN_UV - 0.5) * 2.0;
	vec2 block = floor(FRAGCOORD.xy / block_px);
	float n = hash(block) * 0.12;
	float edge_dist = 1.0 - max(abs(c.x), abs(c.y) * 1.05);
	float strength = clamp(hit + low_health * (0.35 + 0.4 * pulse), 0.0, 1.0);
	float width = edge_width * (0.5 + 0.8 * strength);
	float m = 1.0 - smoothstep(0.0, width, edge_dist - n);
	float a = m * m * strength * max_alpha;
	COLOR = vec4(blood_color.rgb, a);
}
