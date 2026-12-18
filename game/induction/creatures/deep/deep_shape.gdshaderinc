#include "res://game/induction/creatures/shell_hinge.gdshaderinc"

// xyz is signed lag from the original hinge. w is a motion sample,
// deliberately separate from the authoritative warning strength hinge.w.
uniform vec4 wake = vec4(0.0);
varying vec3 rest;

void open_gill(inout vec3 p, inout vec3 n, float hinge_weight, float tip, float film) {
	float side = sign(p.x);
	float expansion = hinge.x + side * hinge.y;
	vec3 scale = vec3(
		1.0 + expansion * (0.39 + 0.50 * hinge_weight),
		1.0 + hinge.z * (0.5 + 1.3 * hinge_weight),
		1.0 + expansion * (0.24 + 0.32 * hinge_weight)
	);
	p = (p + vec3(0.0, 0.04, 0.0)) * scale - vec3(0.0, 0.04, 0.0);
	n = normalize(n / scale);
	// The lamellae fan out before the sacs rupture. Keep the film close to
	// its host but allow the lower tip to rock on the same pressure wave.
	float give = wake.x + side * wake.y;
	vec3 flow = vec3(
		side * (0.16 * give + 0.007 * wake.w),
		0.14 * wake.z + 0.013 * wake.w,
		0.17 * wake.z
	);
	p += tip * flow * mix(1.0, 0.35, film);
	if (film < 0.5) {
		// Fold the hard plates towards the back as the arms reach out.
		// The tip clears the wrist instead of widening across the warning.
		float roll = side * 0.52 * hinge.w;
		float c = cos(roll);
		float s = sin(roll);
		mat2 slide = mat2(vec2(c, s), vec2(-s, c));
		p.xz = slide * p.xz;
		n.xz = slide * n.xz;
		p.y -= 0.074 * hinge.w * smoothstep(0.08, 0.34, p.y);
	}
}
