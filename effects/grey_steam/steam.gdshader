shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform sampler2D vortices : filter_linear_mipmap, repeat_enable;
// Local clock, release age (-1 before closing), quench age (-1 when hot),
// and density/far distance. All independent of time spent paused.
uniform vec4 state = vec4(0., -1., -1., 40.);
uniform float gain : hint_range(0., 1.4) = 1.;
varying vec2 swirl;
varying vec3 tint;
varying vec2 shape; // density, nozzle

void vertex() {
	vec3 p = VERTEX - vec3(UV * 0.03125, 0.);
	float kind = floor(UV2.x);
	float seed = fract(UV2.x);
	float other = fract(seed * 16.275);
	float lane = UV2.y;
	float clock = state.x;
	float t = fract(lane + clock * (0.41 + seed * 0.19));
	float side = seed * 2. - 1.;
	vec2 size = vec2(1.);
	float fog = 0.;
	float jet = 0.;
	vec2 drift = vec2(0.);
	if (kind < 0.5 || (kind > 1.5 && kind < 2.5)) {
		// Gas entrains air and spreads as momentum decays.
		bool tail = kind > 1.5;
		float rise = t * (1.34 - 0.34 * t);
		p.y += (tail ? 0.23 : 0.14) + rise * (2.73 + other * 1.44);
		p.xz += t * vec2(side * 0.85 + 0.31 * sin(4.3 * t + seed * 54.), 0.83 * (other - 0.5));
		size = vec2(0.69 + 1.26 * t, 0.95 + 0.78 * t) * (0.84 + other * 0.33);
		fog = (tail ? 0.26 : 0.53) * smoothstep(0., 0.11, t) * (1. - smoothstep(0.39, 0.99, t));
		if (state.y > 0.) {
			fog *= smoothstep(state.y * 0.44 - 0.07, state.y * 0.44 + 0.05, t);
			fog *= 1. - smoothstep(0.24, 1.46, state.y);
			p.y += state.y * 0.62;
		}
	} else if (kind < 1.5) {
		// The thin admission jets retain their feet on the vent grating.
		float pulse = 0.5 + 0.5 * sin((4.5 + seed) * clock + lane * 7.);
		size = vec2(0.43 + 0.14 * seed, 0.48 + 0.22 * pulse + seed * 0.45);
		float head = 0.5 + 0.5 * UV.y;
		drift = vec2(0.23 * side + 0.066 * cos(clock * 3.14 + 8. * lane), 0.0) * head * head;
		p.y += size.y * 0.85;
		fog = (0.55 + 0.16 * pulse) * (1. - smoothstep(0., 0.24, state.y));
		jet = 1.;
		t = 0.18;
	} else {
		// Four side ports and two local wheel seals use the same profile.
		bool valve = kind > 5.5;
		float age = max(0., state.z);
		float period = valve ? 1.02 : 1.33;
		float born = age / period - lane;
		t = fract(max(0., born));
		float spread = t * (1.57 - 0.57 * t);
		float outwards = sign(p.x - 18.);
		if (valve) {
			p += vec3(sign(p.x) * (0.73 + 0.32 * seed), t * (1.44 + seed * 0.57), 0.3 + 0.3 * other) * spread;
			size = vec2(0.22 + 0.58 * t, 0.11 + 0.83 * t);
		} else {
			p.x += outwards * spread * (1.55 + seed * 1.26);
			p.y += t * (side * 1.2 - 0.44) + t * t * 1.99;
			p.z += spread * (0.56 + 0.77 * other);
			size = vec2(0.38 + 1.52 * t, 0.17 + 1.53 * t);
		}
		float end = valve ? 0.94 : 3.37;
		fog = (valve ? 0.62 : 0.71) * (1. - smoothstep(end - 0.52, end, age - t * period));
		fog *= smoothstep(0., 0.055, t) * (1. - smoothstep(0.32, 1., t));
	}
	vec3 view = (MODELVIEW_MATRIX * vec4(p, 1.)).xyz;
	float distance_to_eye = length(view);
	fog *= smoothstep(0.48, 2.22, -view.z);
	fog *= 1. - smoothstep(state.w - 6., state.w, distance_to_eye);
	// Along the wall, the closest two banks have already obscured the rest.
	// Open the arc again when elevated or viewing the grates broadside.
	if (kind < 2.5) {
		vec3 separation = abs((MODEL_MATRIX * vec4(p, 1.)).xyz - CAMERA_POSITION_WORLD);
		float reach = 5.33 + 1.09 * separation.z + 0.33 * separation.y;
		fog *= 1. - smoothstep(reach - 2.5, reach, separation.x);
		// Fine jets fall behind one another in an end-on view. Retain
		// the two outside jets and the middle one in each bank there.
		if (jet > 0. && mod(floor(mod(p.x, 4.) / 0.52), 2.) < 0.5) {
			fog *= smoothstep(0.64, 2.46, separation.z);
		}
		if (kind > 1.5) {
			fog *= smoothstep(3.0, 6.9, distance_to_eye);
			fog *= 1. - smoothstep(0.37, 0.68, seed);
			size *= vec2(0.78, 0.84);
		} else if (kind < 0.5) {
			size *= vec2(0.85, 0.93);
			fog *= 1.21;
		}
	}
	swirl = vec2(seed * 1.4, lane * 0.7) + UV * mix(vec2(0.21), vec2(0.11, 0.28), jet);
	swirl.y -= clock * mix(0.033 + 0.04 * seed, 0.46, jet);
	swirl.x += sin(clock * 2. + 5. * lane) * 0.026;
	float thermal = smoothstep(0.13, 1.94, p.y + jet * UV.y * size.y);
	tint = mix(vec3(0.98, 0.63, 0.41), vec3(0.60, 0.73, 0.83), thermal);
	tint = mix(tint, vec3(0.69, 0.87, 1.), step(2.5, kind) * 0.75);
	shape = vec2(fog * gain, jet);
	// Collapse very near and far cards before rasterization, not in fragment().
	VERTEX = view + vec3((UV * size + drift) * smoothstep(0.018, 0.076, fog), 0.);
}

void fragment() {
	float curl = texture(vortices, swirl).r;
	float detail = texture(vortices, swirl.yx * 1.99 + vec2(state.x * 0.056, curl * 0.11)).r;
	float n = 0.68 * curl + 0.32 * detail;
	float rim = 1. - smoothstep(0.04, 1., dot(UV, UV));
	float taper = abs(UV.x) * (1.42 - 0.78 * UV.y);
	rim *= 1. - shape.y * smoothstep(0.18, 0.98, taper + n * 0.11);
	float billow = smoothstep(0.17, 0.92, n + rim * 0.19);
	float shading = 0.57 + 0.58 * n + 0.11 * UV.y + 0.14 * shape.y;
	ALBEDO = tint * shading;
	ALPHA = shape.x * rim * (0.24 + 0.76 * billow);
}
