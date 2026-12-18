shader_type spatial;
// Squad camera-facing flash (SQ-FX-B): soft round core (shape 0) or a hard pixel star (shape 1).
// Used for muzzle flashes, impact puffs, skill sparks and heal motes. World size stays in the
// node scale; the quad always faces the camera.
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, skip_vertex_transform;

uniform vec4 color_core : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 color_edge : source_color = vec4(0.5, 0.95, 1.0, 1.0);
uniform float energy : hint_range(0.0, 8.0) = 2.0;
uniform float shape = 0.0;
uniform float points : hint_range(3.0, 16.0) = 6.0;
uniform float inner : hint_range(0.02, 0.6) = 0.3;
uniform float soft : hint_range(0.0, 0.6) = 0.35;
uniform float seed = 0.0;

void vertex() {
	vec3 center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float s = length(MODEL_MATRIX[0].xyz);
	VERTEX = center + vec3(VERTEX.xy * s, 0.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = 0.0;
	if (shape < 0.5) {
		a = 1.0 - smoothstep(1.0 - soft, 1.0, r);
	} else {
		float ang = atan(p.y, p.x) / 6.2831853 + 0.5;
		float local = fract(ang * points) - 0.5;
		float spike = mix(inner, 1.0, pow(1.0 - abs(local) * 2.0, 2.2));
		a = r < spike ? 1.0 : 0.0;
	}
	vec3 col = mix(color_core.rgb, color_edge.rgb, smoothstep(0.15, 0.9, r));
	ALBEDO = col * energy;
	ALPHA = clamp(a * color_core.a, 0.0, 1.0);
}
