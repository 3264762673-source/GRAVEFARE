shader_type spatial;
render_mode unshaded;

// A fixed three-light inspection rig follows the review eye. No lights
// enter the limited Compatibility light list or spill into the beach.
uniform float value : hint_range(0.0, 1.0) = 0.65;
uniform bool liner = false;

void fragment() {
	vec3 n = normalize(NORMAL);
	float key = max(dot(n, normalize(vec3(-0.52, 0.81, 0.43))), 0.0);
	float bounce = max(dot(n, normalize(vec3(0.62, 0.27, 0.72))), 0.0);
	float edge = max(dot(n, normalize(vec3(0.95, 0.42, -0.28))), 0.0);
	float diffuse = 0.29 + 0.73 * key + 0.34 * bounce + 0.39 * edge;
	float albedo = value;
	if (liner) {
		// The segmented glove carries the rubber/plate split in its paint.
		float plate = smoothstep(0.1, 0.42, max(COLOR.r, COLOR.g));
		albedo *= mix(0.64, 1.0, plate);
	}
	float result = clamp(diffuse * albedo, 0.0, 1.0);
	ALBEDO = vec3(OUTPUT_IS_SRGB ? result : pow(result, 2.2));
}
