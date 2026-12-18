shader_type spatial;
// FX-03 laser-axe swing trail: a wide flat fan (annular sector) built in the vertex shader
// from the fan_sector mesh UVs. UV.x runs across the arc (sweep direction), UV.y from the inner
// to the outer radius. `sweep` 0..1 moves the leading edge; the band behind it fades out over
// `tail`. Hard pixel steps, cyan leading edge -> magenta tail.
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;

uniform float arc_degrees : hint_range(10.0, 270.0) = 150.0;
uniform float inner_radius : hint_range(0.0, 3.0) = 1.1;
uniform float outer_radius : hint_range(0.2, 6.0) = 3.0;
uniform float sweep : hint_range(0.0, 1.4) = 0.0;
uniform float tail : hint_range(0.05, 1.0) = 0.45;
// 1 = sweep right to left (default swing), -1 = left to right.
uniform float direction = 1.0;
uniform vec4 lead_color : source_color = vec4(0.85, 1.0, 1.0, 1.0);
uniform vec4 mid_color : source_color = vec4(0.0, 0.85, 1.0, 1.0);
uniform vec4 tail_color : source_color = vec4(1.0, 0.1, 0.8, 1.0);
uniform float energy : hint_range(0.0, 8.0) = 1.8;
uniform float pixels : hint_range(4.0, 256.0) = 96.0;
uniform float z_clip_scale : hint_range(0.05, 1.0) = 1.0;

float h21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	float a = radians(arc_degrees) * (UV.x - 0.5) * direction;
	float r = mix(inner_radius, outer_radius, UV.y);
	VERTEX = vec3(sin(a) * r, 0.0, -cos(a) * r);
	Z_CLIP_SCALE = z_clip_scale;
}

void fragment() {
	vec2 cell = floor(vec2(UV.x * pixels, UV.y * pixels * 0.25));
	float x = (cell.x + 0.5) / pixels;
	// x measured in the sweep direction: 1 at the start side, 0 at the end side.
	float s = 1.0 - x;
	float behind = sweep - s;
	float jag = (h21(cell + floor(TIME * 30.0)) - 0.5) * 0.06;
	if (behind < jag || behind > tail + jag) {
		discard;
	}
	float k = behind / tail;
	float radial = (cell.y + 0.5) / (pixels * 0.25);
	// Thin out the inner part of the fan so the outer sweep reads as the blade path.
	if (h21(cell * 1.7) < smoothstep(0.55, 0.0, radial) * 0.8 + k * 0.5) {
		discard;
	}
	vec3 col = k < 0.15 ? lead_color.rgb : (k < 0.55 ? mid_color.rgb : tail_color.rgb);
	col *= mix(1.0, 0.55, k) * (0.6 + 0.4 * radial);
	ALBEDO = col * energy;
}
