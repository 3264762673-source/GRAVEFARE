shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

// A cross-pipe relief blast followed by the smaller brass bypass jets.
// Roots stay fixed as the fronts leave the flanges and curl into the air.
uniform sampler2D swirl : filter_linear_mipmap, repeat_enable;
uniform float strength = 1.0;
uniform vec3 pulse = vec3(0.0); // seconds, route, white-hot return
varying vec2 field;
varying vec4 plume;

void vertex() {
	float side = (INSTANCE_ID % 2 == 0) ? -1.0 : 1.0;
	bool backwash = INSTANCE_ID > 1;
	float delay = 0.017 * (1.0 - side * pulse.y);
	float age = pulse.x - delay - (backwash ? 0.30 : 0.113);
	float t = max(0.0, age);
	float s = UV.x;
	float v = 1.0 - UV.y * 2.0;
	float advance = 1.0 - exp(-t * (backwash ? 9.0 : 15.5));
	float push = s * advance;
	float bend = sin(9.1 * push - 7.5 * t + 2.0 * side) + 0.34 * cos(18.0 * s - 17.0 * t);
	float span = backwash ? 1.11 : 1.94;
	float rise = backwash ? (0.34 + 0.79 * push) : (0.09 + 0.58 * push);
	float lift = push * (rise + 0.085 * bend + 0.98 * t * t);
	float width = 0.027 + push * (0.31 + 0.38 * push + 0.065 * bend);
	// Main flanges on the cast-iron crossbar and the smaller brass valves
	// above them, measured from the shared upper and lower pressure trim.
	vec3 source = backwash ? vec3(0.703 * side, 1.727, 0.166) : vec3(0.91 * side, 1.31, 0.079);
	VERTEX = source + vec3(side * span * push, lift, push * (backwash ? 0.55 : 0.31));
	VERTEX.y += v * width;
	field = vec2(1.42 * push - 1.61 * t + side * 0.29, (0.07 + 0.36 * push) * v + 0.26 * t);
	float fade = smoothstep(0.0, 0.035, age) * (1.0 - smoothstep(0.17, 0.52, age));
	float tail = smoothstep(0.10, 0.52, age);
	float density = fade * (backwash ? 0.72 : 0.91) * mix(0.36, 1.0, strength);
	plume = vec4(push, v, density, tail);
	// Withdraw spent strips instead of rasterizing fully transparent pixels.
	VERTEX = mix(source, VERTEX, step(0.002, density));
}

void fragment() {
	float n = texture(swirl, field).r - 0.5;
	float d = texture(swirl, field.yx * 2.26 + vec2(n * 0.47, -pulse.x)).r - 0.5;
	float s = plume.x;
	float wind = n * 1.41 + d * 0.63;
	float edge = abs(plume.y + wind * 0.37);
	float body = 1.0 - smoothstep(0.14, 0.99, edge - 0.32 * wind);
	float rim = 1.0 - smoothstep(0.68, 1.0, abs(plume.y));
	float tip = (1.0 - smoothstep(0.49, 1.0, UV.x)) * smoothstep(-0.16, 0.08, s - plume.w);
	float core = (1.0 - smoothstep(0.0, 0.58, edge)) * (1.0 - smoothstep(0.03, 0.51, s));
	vec3 tint = mix(vec3(0.40, 0.63, 0.78), vec3(0.94, 0.98, 1.0), 0.43 + d + 0.53 * core);
	vec3 color = mix(tint, vec3(1.0, 0.71, 0.38), pulse.z * (0.7 - 0.38 * plume.y));
	ALBEDO = OUTPUT_IS_SRGB ? color : pow(color, vec3(2.2));
	ALPHA = plume.z * rim * tip * clamp(body * (0.63 + wind) + 0.64 * core, 0.0, 1.0);
}
