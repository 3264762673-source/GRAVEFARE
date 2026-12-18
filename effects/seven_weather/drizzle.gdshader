shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;

// Seconds along the quay and the morning switch.
uniform vec2 weather = vec2(0.0);
uniform float rain_gain : hint_range(0.0, 1.0) = 0.47;
uniform float dust_gain : hint_range(0.0, 1.0) = 0.73;
varying vec4 glint;
varying float dust;

void vertex() {
	float seconds = weather.x;
	float morning = weather.y;
	float index = float(INSTANCE_ID) + 1.0;
	// Stable placement in the bridge volume. A different phase,
	// speed and wind response for each drop, all sampled without history.
	vec4 seed = fract(index * vec4(0.1031, 0.1099, 0.0973, 0.1237));
	seed += dot(seed, seed.wzxy + 21.35);
	seed = fract((seed.xxyz + seed.yzzw) * seed.zywx);
	dust = morning * step(0.24, seed.w);
	float ticks = seconds * mix(1.19, 1.97, seed.z) * mix(1.0, 0.63, morning);
	float cycle = ticks + seed.y;
	float phase = fract(cycle);
	float depth = mix(-1.58, 6.85, seed.x);
	float width = 2.28 + 0.52 * depth;
	float slant = mix(0.26, 0.39, seed.w) * mix(1.0, 0.38, morning);
	float span = 4.65;
	// Keep the crosswind offset independent of fall speed and phase to
	// avoid sweeping gaps in the curtain during the opening dolly.
	float lane = fract(12.28 * seed.w + 0.618034 * floor(cycle)) * 2.0 - 1.0;
	vec3 center = vec3(width * lane + slant * span * (phase - 0.5), span * (1.0 - phase), depth);
	float gain = rain_gain * mix(0.35, 1.0, seed.w) * smoothstep(0.0, 0.09, phase);
	gain *= 1.0 - smoothstep(0.92, 1.0, phase);
	float size = mix(0.009, 0.016, seed.z) * (1.0 + 0.17 * depth);
	float streak = mix(0.16, 0.31, seed.z) * mix(1.0, 0.45, morning);
	vec3 tint = mix(vec3(0.55, 0.81, 1.0), vec3(1.0, 0.85, 0.64), morning);
	if (dust > 0.5) {
		// Drifting motes catch the sidelight as the rain stops.
		float turn = seconds * (0.55 + 0.32 * seed.z) + seed.y * TAU;
		center.x = width * (2.0 * seed.z - 1.0) + 0.42 * sin(turn);
		center.y = 0.6 + seed.y * 2.7 + 0.25 * cos(turn * 1.67);
		gain = dust_gain * (0.51 + 0.48 * sin(turn * 2.23));
		size = mix(0.031, 0.083, seed.w);
		streak = size;
		slant = 0.0;
		tint = vec3(1.0, 0.67, 0.29);
	}
	// The nearest veil runs along the two rails, leaving the actor's
	// walking line clear. Farther drops disappear behind the real figure.
	gain *= max(smoothstep(0.68, 1.08, depth), smoothstep(0.72, 1.16, abs(center.x)));
	vec4 eye = MODELVIEW_MATRIX * vec4(center, 1.0);
	gain *= smoothstep(0.94, 1.91, -eye.z);
	float lamp = 1.0 - smoothstep(0.15, 1.0, length(center - vec3(1.77, 1.82, 1.01)));
	tint = mix(tint, vec3(1.0, 0.59, 0.24), lamp);
	glint = vec4(OUTPUT_IS_SRGB ? tint : pow(tint, vec3(2.2)), gain * (1.0 + lamp));
	VERTEX.xy *= vec2(size, streak);
	VERTEX.x -= slant * VERTEX.y;
	VERTEX += center;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float stripe = 1.0 - smoothstep(0.0, 1.0, abs(p.x));
	float exposure = stripe * (1.0 - p.y * p.y) * (0.65 + 0.49 * p.y);
	float radius = dot(p, p);
	float mote = (1.0 - smoothstep(0.0, 0.115, radius)) + 0.19 * max(1.0 - radius, 0.0);
	ALBEDO = glint.rgb;
	// The director uses a 42–44 degree vertical lens. Fall out of the
	// sidelight above the dialogue strip and below the top controls.
	float slope = VERTEX.y / max(-VERTEX.z, 0.01);
	float mask = smoothstep(-0.16, -0.06, slope) * (1.0 - smoothstep(0.22, 0.30, slope));
	ALPHA = glint.a * mix(exposure, mote, dust) * mask;
}
