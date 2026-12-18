shader_type spatial;
// FXT-05 chapter-3 screen art: samples the model's baked pixel picture (stained glass, moon)
// with a light CRT treatment (barrel warp, scanlines, rolling refresh band, gentle breathing).
// Unlike crt.gdshader it does not draw glyphs, so the chapter-3 picture stays readable.
render_mode unshaded, cull_back, depth_draw_opaque, shadows_disabled;

#include "res://effects/env/shaders/env_common.gdshaderinc"

uniform sampler2D art_texture : source_color, filter_nearest, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float energy : hint_range(0.0, 4.0) = 1.0;
uniform float scanline_strength : hint_range(0.0, 1.0) = 0.12;
uniform float scanline_count : hint_range(16.0, 512.0) = 180.0;
uniform float breathe_amount : hint_range(0.0, 0.3) = 0.03;
uniform float breathe_speed : hint_range(0.0, 4.0) = 0.3;
uniform float refresh_amount : hint_range(0.0, 0.3) = 0.05;
uniform float warp : hint_range(0.0, 0.3) = 0.04;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.25;

void fragment() {
	float phase = env_instance_phase(NODE_POSITION_WORLD);
	vec2 c = UV - 0.5;
	c *= 1.0 + warp * dot(c, c) * 4.0;
	vec2 uv = c + 0.5;
	float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	vec3 col = texture(art_texture, clamp(uv, 0.0, 1.0)).rgb * tint.rgb;
	float scan = 1.0 - scanline_strength * (0.5 + 0.5 * cos(uv.y * scanline_count * 6.2832));
	float band = 1.0 + refresh_amount * smoothstep(0.92, 1.0,
		1.0 - abs(fract(uv.y * 0.5 - TIME * 0.1 + phase) - 0.5) * 2.0);
	float breathe = 1.0 - breathe_amount * (0.5 + 0.5 * sin((TIME + phase * 17.0) * breathe_speed * 6.2832));
	float vig = clamp(1.0 - dot(c, c) * vignette_strength * 6.0, 0.0, 1.0);
	ALBEDO = col * energy * scan * band * breathe * vig * inside;
}
