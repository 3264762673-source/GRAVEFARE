shader_type canvas_item;
// D40-FX screen edge: a soft vignette band in `edge_color` (perfect-dodge cyan afterimage, zeal red).
// `streak` > 0 adds horizontal smear streaks that drift outward (the afterimage read).

uniform vec4 edge_color : source_color = vec4(0.3, 0.95, 1.0, 0.55);
uniform float inner = 0.55;
uniform float outer = 1.05;
uniform float streak = 1.0;
uniform float speed = 0.6;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.x *= 1.25;
	float d = length(p);
	float band = smoothstep(inner, outer, d);
	float lines = 0.0;
	if (streak > 0.0) {
		float y = UV.y * 46.0;
		float row = floor(y);
		float jitter = fract(sin(row * 12.9898) * 43758.5453);
		float slide = fract(UV.x * 1.5 + jitter + TIME * speed * (0.5 + jitter));
		lines = smoothstep(0.85, 1.0, slide) * smoothstep(0.0, 0.25, fract(y)) * (1.0 - smoothstep(0.75, 1.0, fract(y)));
		lines *= streak * smoothstep(0.7, 1.05, d);
	}
	float a = clamp(band * 0.85 + lines * 0.5, 0.0, 1.0) * edge_color.a;
	COLOR = vec4(edge_color.rgb, a);
}
