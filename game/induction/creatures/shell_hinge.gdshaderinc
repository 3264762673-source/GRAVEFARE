// xy is paired and asymmetric opening. z pitches both halves, w is
// committed pressure. Rotate the normals with the shell in one pass.
uniform vec4 hinge = vec4(0.0);
uniform bool finishable = false;

// The inherited 2.2 Hz finisher pulse, applied after the vertices bend.
vec3 shell_rim(float grazing) {
	if (!finishable) {
		return vec3(0.0);
	}
	float pulse = 0.5 + 0.5 * sin(TIME * 6.2831853 * 2.2);
	return vec3(0.72, 0.32, 1.0) * (0.76 + 0.66 * pulse) * smoothstep(0.45, 0.86, grazing);
}

void hinge_plate(inout vec3 p, inout vec3 n, vec3 pivot, float weight) {
	float side = sign(p.x);
	pivot.x *= side;
	vec2 angles = vec2(side * hinge.x + hinge.y, hinge.z) * weight;
	vec2 c = cos(angles);
	vec2 s = sin(angles);
	mat2 fan = mat2(vec2(c.x, -s.x), vec2(s.x, c.x));
	mat2 pitch = mat2(vec2(c.y, s.y), vec2(-s.y, c.y));
	p -= pivot;
	p.xy = fan * p.xy;
	p.yz = pitch * p.yz;
	p += pivot;
	n.xy = fan * n.xy;
	n.yz = pitch * n.yz;
}
