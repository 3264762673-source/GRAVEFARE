shader_type spatial;
render_mode unshaded, fog_disabled, blend_add, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform vec3 high_port;
uniform vec3 low_port;
uniform vec3 flow = vec3(0.0); // shot seconds, upper and lower water fill
varying vec4 glint;

void vertex() {
	float i = float(INSTANCE_ID);
	vec3 seed = fract((i + 1.0) * vec3(0.61803, 0.324717, 0.754877));
	vec3 p;
	vec3 velocity;
	float width;
	if (i < 32.0) {
		// Cinders rise out of the firebox beyond the handrail. The stronger
		// updraft carries them further into the cold air above the wheel.
		float t = fract(seed.x + flow.x * (0.29 + 0.36 * seed.z));
		float angle = 8.1 * t + i * 2.31;
		p = vec3(0.94 + 2.31 * seed.y, -1.57, 0.22 + 3.52 * seed.z);
		// A few have already cleared the far edge of the walk.
		if (i < 10.0) {
			p.x = -4.81 - 0.64 * seed.y;
			p.z = 1.28 + 2.32 * seed.z;
		}
		p += vec3(0.22 * sin(angle) - 0.22 * t, 4.2 * t, 0.18 * cos(angle));
		velocity = vec3(1.78 * cos(angle) - 0.22, 4.2, -1.46 * sin(angle)) * (0.29 + 0.36 * seed.z);
		float flicker = 0.64 + 0.32 * sin(i * 3.0 + t * 18.1);
		float heat = 1.0 - 0.35 * (flow.y + flow.z);
		glint = vec4(1.0, 0.32 + seed.y * 0.41, 0.09, heat * flicker);
		glint.a *= smoothstep(0.04, 0.26, t) * (1.0 - smoothstep(0.62, 1.0, t));
		width = 0.019 + 0.031 * seed.x;
	} else {
		// Condensate follows the last pressure pulse, falling free of the pipe.
		bool upper = i < 44.0;
		float fill = upper ? flow.y : flow.z;
		float t = fract(seed.z + flow.x * (1.41 + 0.57 * seed.y)) * 0.61;
		float surge = 4.0 * fill * (1.0 - fill);
		velocity = vec3(1.08 + seed.x * 1.45, 0.74 * seed.y, -0.57 * seed.z);
		p = (upper ? high_port : low_port) + velocity * t;
		p.y -= 4.905 * t * t;
		velocity.y -= 9.81 * t;
		glint = vec4(0.67, 0.88, 1.0, (0.33 + 0.57 * surge) * (1.0 - smoothstep(0.57, 1.0, fill)));
		glint.a *= smoothstep(0.01, 0.08, t) * (1.0 - smoothstep(0.29, 0.58, t));
		width = 0.010 + 0.005 * seed.x;
	}
	vec3 eye = (MODELVIEW_MATRIX * vec4(p, 1.0)).xyz;
	vec2 v = (MODELVIEW_MATRIX * vec4(velocity, 0.0)).xy;
	vec2 dir = v / max(0.001, length(v));
	vec2 size = vec2(width, width + length(v) * 0.012);
	vec2 d = mat2(vec2(dir.y, -dir.x), dir) * ((2.0 * UV - 1.0) * size);
	VERTEX = eye + vec3(d * step(0.003, glint.a), 0.0);
}

void fragment() {
	vec2 p = 2.0 * UV - 1.0;
	float halo = max(0.0, 1.0 - dot(p, p));
	float core = smoothstep(0.84, 1.0, halo);
	vec3 color = glint.rgb + 0.23 * core;
	ALBEDO = OUTPUT_IS_SRGB ? color : pow(color, vec3(2.2));
	ALPHA = glint.a * (0.22 * halo * halo + 0.78 * core);
}
