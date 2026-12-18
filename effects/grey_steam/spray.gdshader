shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform vec4 state = vec4(0., -1., -1., 35.);
varying vec4 tint;

void vertex() {
	vec3 p = VERTEX - vec3(UV * 0.03125, 0.);
	float seed = fract(UV2.x);
	float other = fract(seed * 179.715);
	float angle = fract(seed * 98.61);
	float age = state.z;
	float alpha;
	vec2 extent;
	vec3 v;
	if (UV2.x > 5.) {
		float t = fract(UV2.y + state.x * (0.34 + 0.37 * seed));
		v = vec3(1.6 * (other - 0.5), 2.57 + 1.93 * seed, 0.);
		p += v * t;
		p.xz += 0.24 * vec2(sin(7.3 * t + seed * 76.), cos(13. * t + seed * 28.));
		alpha = smoothstep(0., 0.11, t) * (1. - smoothstep(0.29, 1., t));
		alpha *= (1. - smoothstep(0., 1.28, age)) * (0.68 + 0.32 * sin(t * 27. + 13. * other));
		tint.rgb = vec3(1.0, 0.31 + angle * 0.47, 0.072);
		extent = vec2(0.012 + seed * 0.029, 0.023 + other * 0.085);
	} else {
		// Short jets of condensate. Tangents follow projected velocity, and
		// each droplet terminates at the floor before the door starts to move.
		float launch = UV2.y * 2.06;
		float t = max(0., age - launch);
		float pressure = 1. - 0.22 * launch;
		v = pressure * vec3(sign(p.x - 18.) * (1.88 + seed * 3.4), -1.25 + 3.75 * angle, 0.6 + 2.9 * other);
		// Solve the contact with the floor analytically. Each drop scatters
		// once before dissolving, without allocating a physics object.
		float impact = (v.y + sqrt(v.y * v.y + 19.62 * p.y)) / 9.81;
		float fall = min(impact, t);
		p += fall * v - vec3(0., 4.905 * fall * fall, 0.);
		v.y -= 9.81 * fall;
		float hop = t - fall;
		if (hop > 0.) {
			v *= vec3(0.31, -0.104, 0.46);
			p += hop * v - vec3(0., 4.905 * hop * hop, 0.);
			v.y -= 9.81 * hop;
		}
		alpha = smoothstep(0., 0.042, t) * (1. - smoothstep(0.03, 0.14, hop));
		alpha *= smoothstep(0.002, 0.046, p.y);
		tint.rgb = mix(vec3(0.45, 0.82, 1.), vec3(1., 0.94, 0.81), angle);
		extent = vec2(0.014 + other * 0.014, 0.021 + length(v) * 0.009);
	}
	vec3 eye = (MODELVIEW_MATRIX * vec4(p, 1.)).xyz;
	alpha *= smoothstep(0.28, 2., -eye.z) * (1. - smoothstep(state.w - 6., state.w, length(eye)));
	vec2 dir = (MODELVIEW_MATRIX * vec4(v, 0.)).xy;
	dir /= max(0.01, length(dir));
	tint.a = alpha;
	VERTEX = eye + vec3(mat2(vec2(dir.y, -dir.x), dir) * (UV * extent) * step(0.001, alpha), 0.);
}

void fragment() {
	float glint = max(0., 1. - dot(UV, UV));
	ALBEDO = tint.rgb;
	ALPHA = glint * tint.a;
}
