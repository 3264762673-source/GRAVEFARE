shader_type spatial;
// SQ-VFX2 camera-facing hard pixel ring: weak-point outline ring and the kill shock ring.
// Driven by squad_hit_star.gd (seed / fade per rendered frame, colours from the `look` dict).
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, skip_vertex_transform;

uniform float seed = 0.0;
uniform vec4 color_core : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 color_edge : source_color = vec4(1.0, 0.86, 0.1, 1.0);
uniform float energy : hint_range(0.0, 8.0) = 1.4;
uniform float pixels : hint_range(4.0, 96.0) = 40.0;
// Ring band in normalised radius (0 centre, 1 quad edge).
uniform float inner : hint_range(0.0, 1.0) = 0.72;
uniform float outer : hint_range(0.0, 1.0) = 0.92;
uniform float fade : hint_range(0.0, 1.0) = 0.0;
// Unused parameters accepted from the shared star `look` dictionary.
uniform float points = 0.0;
uniform vec4 color_mid : source_color = vec4(1.0);
uniform float core_share = 0.0;

float h21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 17.0) * 43758.5453);
}

void vertex() {
	vec3 center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float s = length(MODEL_MATRIX[0].xyz);
	VERTEX = center + vec3(VERTEX.xy * s, 0.0);
}

void fragment() {
	vec2 cell = floor(UV * pixels);
	vec2 p = (cell + 0.5) / pixels * 2.0 - 1.0;
	float r = length(p);
	if (r < inner || r > outer) {
		discard;
	}
	if (fade > 0.0 && h21(cell) < fade) {
		discard;
	}
	// Two hard bands: white inner lip, coloured outer band.
	float t = (r - inner) / max(outer - inner, 0.001);
	ALBEDO = (t < 0.35 ? color_core.rgb : color_edge.rgb) * energy;
}
