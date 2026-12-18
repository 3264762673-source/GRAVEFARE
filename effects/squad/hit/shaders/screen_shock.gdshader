shader_type canvas_item;
// SQ-VFX2 full-screen shock ring for a boss collapse: a hard-edged ring that expands from the
// boss's screen position and fades. `progress` 0..1 is driven by squad_screen_shock.gd.
render_mode unshaded, blend_add;

uniform vec2 center = vec2(0.5, 0.5);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec4 color : source_color = vec4(1.0, 0.85, 0.3, 1.0);
uniform float width : hint_range(0.0, 0.5) = 0.06;
uniform float aspect = 1.7778;
uniform float pixels = 160.0;

void fragment() {
	vec2 uv = (floor(UV * pixels) + 0.5) / pixels;
	vec2 d = uv - center;
	d.x *= aspect;
	float r = length(d);
	float radius = progress * 1.6;
	float band = step(radius - width, r) * step(r, radius);
	float inner_lip = step(radius - width * 0.35, r) * band;
	float a = band * (1.0 - progress);
	COLOR = vec4(mix(color.rgb, vec3(1.0), inner_lip) * a, a);
}
