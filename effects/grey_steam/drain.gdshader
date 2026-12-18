shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec2 state = vec2(0., 1.); // seconds, live pressure
uniform sampler2D scale_map : filter_linear_mipmap, repeat_enable;
varying float part;
varying vec3 rest;

void vertex() {
	part = UV2.x;
	rest = VERTEX;
}

void fragment() {
	float dark = texture(scale_map, rest.xz * 0.55).r;
	float beat = 0.5 + 0.5 * cos(3.4 * state.x + 0.8 * rest.x);
	float glint = smoothstep(0.7, 0.96, -UV.x);
	vec3 rust = vec3(0.11, 0.093, 0.079) + vec3(0.29, 0.20, 0.10) * dark;
	vec3 active = vec3(1.0, 0.23 + beat * 0.23, 0.063);
	vec3 off = vec3(0.16, 0.64, 0.72);
	vec3 paint = mix(off, active, state.y);
	vec3 c = rust * 0.29;
	if (part > 4.5) {
		c = mix(rust * 2.4, rust * 0.56, smoothstep(0.39, 0.86, length(UV)));
	} else if (part > 3.5) {
		c = paint * mix(0.28, 0.77 + 0.42 * beat, state.y);
	} else if (part > 2.5) {
		c = mix(rust * 0.8, vec3(0.96, 0.61, 0.23) * (0.45 + dark), state.y);
	} else if (part > 1.5) {
		c = paint;
	} else if (part > 0.5) {
		float reflection = state.y * (1.0 - smoothstep(0.25, 0.92, abs(UV.y)));
		c = rust * (0.59 + glint) + reflection * 0.31 * active;
	}
	ALBEDO = c;
}
