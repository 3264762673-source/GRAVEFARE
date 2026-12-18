shader_type canvas_item;
// Shot / hit punch (FXT-02, reference: Hole Punch Cocktail): one full-screen pass on CanvasLayer 0
// (above the 3D view, below the HUD). Radial blur from the screen centre outwards, red/blue
// chromatic split that grows towards the edges, optional lateral split (damage), chapter-colour
// edge glow (overclock shots) and a white flash. Hidden by the script whenever every term is 0.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
// 0..1 radial blur amount; max_blur is the sample spread at the screen edge (fraction of radius).
uniform float blur : hint_range(0.0, 1.0) = 0.0;
uniform float max_blur : hint_range(0.0, 0.3) = 0.12;
// Radius around the centre (in screen heights) kept sharp so the crosshair target stays readable.
uniform float clear_radius : hint_range(0.0, 0.5) = 0.12;
// Radial red/blue split at the edge, in pixels.
uniform float aberration_px = 0.0;
// Lateral (horizontal) red/blue split in pixels, signed (damage side).
uniform float lateral_px = 0.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 edge_color : source_color = vec4(1.0, 0.17, 0.84, 1.0);
uniform float edge_glow : hint_range(0.0, 1.0) = 0.0;
// Samples along the blur ray (cost: 3 texture reads per sample).
uniform int samples : hint_range(2, 16) = 10;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 px = SCREEN_PIXEL_SIZE;
	float aspect = px.y / px.x;
	vec2 c = uv - 0.5;
	vec2 ca = vec2(c.x * aspect, c.y);
	float r = length(ca);
	vec2 dir = r > 1e-5 ? c / max(length(c), 1e-5) : vec2(0.0);
	float falloff = smoothstep(clear_radius, clear_radius + 0.35, r);
	vec2 ray = c * blur * max_blur * falloff;
	vec2 split = dir * px * aberration_px * falloff + vec2(px.x * lateral_px, 0.0);
	vec3 acc = vec3(0.0);
	float wsum = 0.0;
	int n = max(samples, 2);
	for (int i = 0; i < n; i++) {
		float t = float(i) / float(n - 1);
		vec2 o = -ray * t;
		float w = 1.0 - t * 0.6;
		acc.r += textureLod(screen_tex, uv + o + split, 0.0).r * w;
		acc.g += textureLod(screen_tex, uv + o, 0.0).g * w;
		acc.b += textureLod(screen_tex, uv + o - split, 0.0).b * w;
		wsum += w;
	}
	vec3 col = acc / wsum;
	vec2 d = abs(c) * 2.0;
	float edge = smoothstep(0.55, 1.0, max(d.x, d.y));
	col += edge_color.rgb * edge * edge_glow * 0.8;
	col = mix(col, vec3(1.0), clamp(flash, 0.0, 1.0));
	COLOR = vec4(col, 1.0);
}
