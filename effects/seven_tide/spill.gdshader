shader_type spatial;
render_mode unshaded, fog_disabled, cull_back, depth_draw_never;

uniform float seconds = 0.0;
uniform float current : hint_range(0.1, 1.0) = 1.;
varying float fall;
varying float twist;
varying float seed;
varying float crest;

void vertex() {
	seed = float(INSTANCE_ID) * 3.71;
	fall = clamp((3.44 - VERTEX.y) / 6.88, 0.0, 1.0);
	// A short ballistic projection followed by gravity and turbulent breakup.
	float time = sqrt(0.055 + fall) * 1.27;
	twist = 12. * time - 8.5 * seconds + seed;
	float aeration = sin(twist * 3.2 + NORMAL.x * 6.) + 0.71 * cos(twist * 4.2);
	float bottom = smoothstep(0.55, 1., fall);
	float spray = smoothstep(0.77, 1., fall);
	crest = aeration * 0.24;
	VERTEX.xz *= (0.89 + crest * (0.19 + fall) + 0.57 * bottom + 0.6 * spray) * current;
	VERTEX.x += (0.11 + 0.15 * sin(seed)) * fall + 0.048 * aeration * bottom;
	VERTEX.z += 0.89 + 1.53 * (time - 0.298);
}

void fragment() {
	float phase = twist + UV.x * 0.71;
	float column = sin(phase * 3. + 6.3 * sin(18. * UV.x + seed));
	float stream = sin(phase * 7.1 + 4. * sin(32. * UV.x + 0.7 * twist));
	float edge = abs(dot(NORMAL, VIEW));
	float volume = smoothstep(0., 0.13, fall) * (1. - smoothstep(0.81, 1., fall));
	float splash = smoothstep(0.35, 1., fall);
	float foam = clamp(0.5 + crest + 0.23 * column + 0.19 * stream + splash * 0.22, 0., 1.);
	ALBEDO = mix(vec3(0.09, 0.31, 0.47), vec3(0.83, 0.98, 1.), foam);
	ALPHA = volume * (0.14 + 0.42 * foam) * edge;
}
