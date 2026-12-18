shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, cull_disabled, shadows_disabled;

uniform float body_strength : hint_range(0, 0.65) = 0.36;
uniform vec3 left_sole;
uniform vec3 right_sole;
uniform vec2 center;
uniform float contact : hint_range(0, 0.85) = 0.65;
varying vec2 at;

void vertex() {
	at = VERTEX.xz;
}

float shade(vec3 sole) {
	vec2 v = (at - sole.xz) / vec2(0.24, 0.34);
	float raised = clamp(sole.y * 3.1, 0.0, 1.0);
	return (1.0 - raised) * (1.0 - smoothstep(0.05, 1.16 + 0.55 * raised, dot(v, v)));
}

void fragment() {
	vec2 body = (at - center) / vec2(0.91, 0.68);
	float base = body_strength * (1.0 - smoothstep(0.0, 1.0, dot(body, body)));
	ALBEDO = vec3(0.004, 0.005, 0.009);
	ALPHA = base + (1.0 - base) * max(shade(left_sole), shade(right_sole)) * contact;
}
