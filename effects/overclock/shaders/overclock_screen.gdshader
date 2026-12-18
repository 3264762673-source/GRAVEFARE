shader_type canvas_item;
// Overclock ("暴走") full-screen layer (FX-02). Drawn on CanvasLayer 0: above the 3D view,
// below the HUD. Edge glitch bands, mild edge-only chromatic aberration, scanlines, rare
// tearing bands, a white start flash and an expanding shockwave ring. The centre stays clean.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec4 color_a : source_color = vec4(0.21, 0.91, 1.0, 1.0);
uniform vec4 color_b : source_color = vec4(1.0, 0.17, 0.84, 1.0);
// 0..1 master level (fade in/out), driven by the script.
uniform float level : hint_range(0.0, 1.0) = 0.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
// Shockwave radius in screen heights (<0 = none) and its strength.
uniform float wave_radius = -1.0;
uniform float wave_strength : hint_range(0.0, 1.0) = 0.0;
// Edge pulse 0..1 (heartbeat while active).
uniform float pulse : hint_range(0.0, 1.0) = 0.0;
uniform float edge_width : hint_range(0.05, 0.5) = 0.2;
uniform float aberration_px = 5.0;
uniform float scanline_strength : hint_range(0.0, 0.5) = 0.12;
uniform float tear_chance : hint_range(0.0, 1.0) = 0.035;
uniform float time_seed = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 px = SCREEN_PIXEL_SIZE;
	float aspect = px.y / px.x;
	vec2 c = uv - 0.5;
	vec2 ca = vec2(c.x * aspect, c.y);
	// Edge mask: 0 in the middle, 1 at the border (rounded rectangle).
	vec2 d = abs(c) * 2.0;
	float edge_dist = 1.0 - max(d.x, d.y);
	float edge = 1.0 - smoothstep(0.0, edge_width * (1.0 + 0.35 * pulse), edge_dist);
	float t = TIME + time_seed;
	float tick = floor(t * 12.0);
	// Rare tearing band.
	float band = floor(uv.y * 48.0);
	float tear = step(1.0 - tear_chance * level, hash(vec2(band, floor(t * 7.0))));
	vec2 suv = uv;
	suv.x += tear * (hash(vec2(tick, band)) - 0.5) * 0.04;
	// Shockwave distortion.
	float wave = 0.0;
	if (wave_radius > 0.0) {
		float r = length(ca);
		float ring = 1.0 - smoothstep(0.0, 0.06, abs(r - wave_radius));
		wave = ring * wave_strength;
		suv -= normalize(ca + 1e-5) * vec2(1.0 / aspect, 1.0) * ring * 0.03 * wave_strength;
	}
	// Edge chromatic aberration.
	vec2 off = normalize(c + 1e-5) * px * aberration_px * edge * level;
	vec3 col;
	col.r = textureLod(screen_tex, suv + off, 0.0).r;
	col.g = textureLod(screen_tex, suv, 0.0).g;
	col.b = textureLod(screen_tex, suv - off, 0.0).b;
	// Glitch colour bands along the edges.
	float stripe_row = floor(uv.y * 90.0);
	float stripe = step(0.62, hash(vec2(stripe_row, floor(t * 9.0))));
	float stripe_len = hash(vec2(stripe_row * 1.3, floor(t * 5.0))) * 0.6 + 0.2;
	float side = min(uv.x, 1.0 - uv.x) * 2.0;
	float stripe_mask = stripe * step(side, stripe_len * edge_width * 2.0);
	vec3 band_col = mix(color_a.rgb, color_b.rgb, step(0.5, hash(vec2(stripe_row, 7.0))));
	float glow = edge * (0.35 + 0.45 * pulse);
	col += band_col * stripe_mask * edge * 0.9 * level;
	col += mix(color_b.rgb, color_a.rgb, 0.5 + 0.5 * sin(t * 3.0 + uv.y * 6.0)) * glow * 0.45 * level;
	// Scanlines (edges stronger than the middle).
	float scan = step(0.5, fract(uv.y / px.y / 3.0));
	col *= 1.0 - scanline_strength * scan * level * (0.4 + 0.6 * edge);
	col += tear * band_col * 0.06 * level;
	col += mix(color_a.rgb, vec3(1.0), 0.5) * wave * 1.2;
	col = mix(col, vec3(1.0), flash);
	float any_effect = max(max(level, flash), wave);
	COLOR = vec4(col, any_effect > 0.001 ? 1.0 : 0.0);
}
