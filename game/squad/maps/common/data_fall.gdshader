shader_type spatial;
// Scrolling "data waterfall" sheet (design.md 降级 1: simple mesh + scrolling texture, no particles).
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D rain_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(0.35, 0.95, 1.0, 1.0);
uniform float speed = 0.25;
uniform float energy = 1.4;
uniform vec2 tiling = vec2(2.0, 4.0);

void fragment() {
	vec2 uv = UV * tiling - vec2(0.0, TIME * speed);
	vec4 t = texture(rain_tex, uv);
	float edge = smoothstep(0.0, 0.12, UV.x) * smoothstep(1.0, 0.88, UV.x);
	float fade = smoothstep(0.0, 0.05, UV.y) * smoothstep(1.0, 0.55, UV.y);
	ALBEDO = tint.rgb * t.rgb * energy;
	ALPHA = clamp(t.a * edge * fade * tint.a, 0.0, 1.0);
}
