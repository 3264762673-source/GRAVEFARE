shader_type canvas_item;
// Execution moment grade (FX-02): dark vignette plus saturation/contrast boost, 0.6 s.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.75;
uniform float saturation_boost : hint_range(0.0, 1.5) = 0.6;
uniform float contrast_boost : hint_range(0.0, 1.0) = 0.25;
uniform vec4 tint : source_color = vec4(1.0, 0.25, 0.3, 1.0);

void fragment() {
	vec3 col = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(lum), col, 1.0 + saturation_boost * amount);
	col = (col - 0.5) * (1.0 + contrast_boost * amount) + 0.5;
	vec2 c = SCREEN_UV - 0.5;
	c.x *= SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	float v = smoothstep(0.25, 0.85, length(c));
	col *= 1.0 - v * vignette_strength * amount;
	col += tint.rgb * v * 0.08 * amount;
	COLOR = vec4(max(col, vec3(0.0)), amount > 0.001 ? 1.0 : 0.0);
}
