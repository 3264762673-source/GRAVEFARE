shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never;

// A film of silt on the existing first-person livery. The glove's
// centimetre UVs move with its skin. The rigid bracer uses its own axis.
uniform sampler2D water : repeat_enable, filter_linear_mipmap;
uniform bool glove = false;

varying vec2 mark;

void vertex() {
	mark = glove ? UV * 0.135 : vec2(VERTEX.z + VERTEX.x * 0.32, VERTEX.x + VERTEX.y * 0.8) * 9.0;
}

void fragment() {
	float wet = texture(water, mark).r;
	float grain = texture(water, mark * 3.79).r;
	float stain = smoothstep(0.26, 0.75, mix(wet, grain, 0.37));
	float scar = texture(water, mark * vec2(1.4, 27.0)).r;
	float line = smoothstep(0.66, 0.78, scar) * smoothstep(0.41, 0.8, grain);
	vec3 soil = mix(vec3(0.075, 0.054, 0.045), vec3(0.286, 0.202, 0.145), grain);
	vec3 deposit = mix(soil, vec3(0.575, 0.518, 0.462), line);
	ALBEDO = OUTPUT_IS_SRGB ? deposit : pow(deposit, vec3(2.2));
	ALPHA = clamp(0.09 + 0.52 * stain + line * 0.36, 0.0, 0.76);
}
