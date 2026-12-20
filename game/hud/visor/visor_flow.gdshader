shader_type canvas_item;
render_mode unshaded;

// The flow rides just the tinted bevels, not a transparent screen copy.
// Opposite edges receive the same travelling pulse, like a paired bus.
uniform float activity : hint_range(0.0, 1.0) = 1.0;
uniform vec4 fibre : source_color = vec4(0.37, 0.86, 1.0, 1.0);

void fragment() {
	vec2 glass = SCREEN_UV;
	float lateral = abs(glass.x * 2.0 - 1.0);
	float route = mix(0.40 * lateral, 1.60 - 0.40 * lateral, smoothstep(0.02, 0.98, glass.y));
	float phase = fract(route * 0.61 - TIME * 0.169 + 0.33);
	float trail = smoothstep(0.77, 0.99, phase) * (1.0 - smoothstep(0.99, 1.0, phase));
	float core = smoothstep(0.972, 0.995, phase) * (1.0 - smoothstep(0.995, 1.0, phase));
	float glint = smoothstep(0.24, 0.73, COLOR.b);
	float wave = activity * glint * (trail * 0.62 + core * 0.38);
	COLOR.rgb = mix(COLOR.rgb, fibre.rgb, wave * 0.75) + vec3(0.43, 0.58, 0.65) * wave;
	COLOR.a = min(1.0, COLOR.a * (1.0 + 1.25 * wave));
}
