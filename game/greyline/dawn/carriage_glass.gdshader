shader_type spatial;
render_mode unshaded, shadows_disabled;

// Keep the curtain of seats in two batches. The south row reserves the last
// instance for Seven, independent of where his seat is along the platform.
uniform int empty_slot = -1;
uniform float answer : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D condensation : repeat_enable, filter_linear_mipmap;
varying vec2 pane;
varying float neighbour;
varying vec2 passenger;
varying float seventh;

void vertex() {
	pane = vec2(VERTEX.x / 1.402, VERTEX.y / 0.97) + 0.5;
	seventh = INSTANCE_ID == empty_slot ? 1.0 : 0.0;
	neighbour = fract(0.38197 * (float(INSTANCE_ID) + float(empty_slot) * 0.29));
	passenger = vec2(0.258 + 0.484 * step(0.5, neighbour), 0.13 * sin(neighbour * 7.7));
}

void fragment() {
	float water = texture(condensation, pane * vec2(0.74, 0.31) + neighbour).r;
	vec2 inside = min(pane, 1.0 - pane);
	float frame = smoothstep(0.0, 0.068, min(inside.x, inside.y));
	// Vary the height and outline of the passengers behind steamed glass.
	vec2 seat = (pane - passenger) * vec2(1.83, 1.0);
	vec2 hood = (seat - vec2(0.0, 0.39)) * vec2(4.36, 5.28);
	float head = 1.0 - smoothstep(0.47, 1.58, dot(hood, hood));
	float coat = 1.0 - smoothstep(0.12, 0.31, seat.y + 0.72 * seat.x * seat.x);
	float shadow = max(head, coat) * (1.0 - seventh) * (0.31 + water * 0.23);
	float wave = smoothstep(pane.y * 0.34, 0.66 + pane.y * 0.34, answer);
	float fill = mix(1.0, wave, seventh);
	vec3 amber = mix(vec3(0.88, 0.33, 0.051), vec3(1.0, 0.81, 0.37), pane.y);
	amber += seventh * vec3(0.12, 0.19, 0.29);
	float glow = (0.64 + 0.27 * frame + 0.19 * water) * (1.0 - shadow);
	ALBEDO = mix(vec3(0.08, 0.14, 0.17), amber * glow, fill);
}
