shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// Both poses use the same underlying paint and the same body UVs. Preserve
// scratching, baked shading and polished edges across the break at the wrist.
uniform sampler2D paint : source_color, filter_linear_mipmap;
uniform sampler2D contact : hint_default_white, filter_linear_mipmap;
uniform float strength : hint_range(0.0, 1.0) = 0.86;
uniform float reflected_light : hint_range(0.0, 2.0) = 0.0;
uniform vec3 metal;
uniform vec2 edge;
uniform vec4 porcelain : source_color = vec4(0.0902, 0.2745, 0.2863, 1.0);
uniform vec4 manganese : source_color = vec4(0.2863, 0.2510, 0.3137, 1.0);

void fragment() {
	vec3 pigment = texture(paint, UV).rgb;
	float cavity = (1.0 - texture(contact, UV).r) * strength;
	// Separate the enamel from exposed steel by chroma. Saturated lacquer
	// keeps a dense finish. Bare metal takes on the violet temper colour.
	float intensity = max(max(pigment.r, pigment.g), pigment.b);
	float coat = smoothstep(0.10, 0.34, (pigment.r - pigment.g) / (intensity + 0.01));
	vec3 tint = mix(manganese.rgb, porcelain.rgb, coat);
	float peak = max(max(tint.r, tint.g), tint.b);
	vec3 base = tint * (intensity / max(0.001, peak));
	float edge_wear = smoothstep(0.45, 0.90, intensity);
	base = mix(base, vec3(intensity), 0.08 + 0.72 * edge_wear);
	ALBEDO = base * (1.0 - cavity);
	METALLIC = metal.x + 0.12 * (1.0 - coat);
	ROUGHNESS = metal.y - 0.085 * edge_wear;
	SPECULAR = metal.z * (1.0 - 0.72 * cavity);
	RIM = edge.x * (1.0 - cavity);
	RIM_TINT = edge.y;
	EMISSION = ALBEDO * (0.076 + 0.082 * coat);
	// Only the projected close-ups receive this return. Use the animated
	// normal for the skylight and a second, warmer band for the wet floor.
	if (reflected_light > 0.0) {
		float up = dot(NORMAL, VIEW_MATRIX[1].xyz);
		vec3 reflected = reflect(-VIEW, NORMAL);
		float reflected_up = dot(reflected, VIEW_MATRIX[1].xyz);
		float across = dot(reflected, VIEW_MATRIX[0].xyz);
		float window = smoothstep(0.15, 0.82, reflected_up);
		float floor_band = 1.0 - smoothstep(0.0, 0.49, abs(reflected_up + 0.51));
		vec3 ambient = mix(vec3(0.116, 0.078, 0.055), vec3(0.087, 0.145, 0.20), 0.5 + 0.5 * up);
		vec3 sky = vec3(0.037, 0.062, 0.09) * window;
		vec3 floor_tint = vec3(0.062, 0.039, 0.024) * floor_band;
		vec3 indirect = sqrt(base) * ambient + (sky + floor_tint) * (0.45 + 0.55 * edge_wear);
		// The high narrow skylight breaks up the broad return on the pauldron.
		// Anchor both jambs to the stage so they cross the animated plates.
		float slot = reflected_up + 0.24 * across;
		float opening = 1.0 - smoothstep(0.028, 0.16, abs(slot - 0.54));
		float frame = smoothstep(0.02, 0.11, abs(across + 0.38));
		float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float grazing = (1.0 - facing) * (1.0 - facing);
		float polish = mix(0.44, 1.0, max(coat, edge_wear));
		vec3 clerestory = vec3(0.099, 0.153, 0.184) * opening * frame;
		vec3 kick = vec3(0.145, 0.084, 0.046) * floor_band * smoothstep(0.22, 0.83, across);
		indirect += (clerestory + kick) * polish * (0.38 + grazing);
		float unoccluded = (1.0 - cavity) * (1.0 - cavity);
		EMISSION += indirect * unoccluded * reflected_light;
	}
}
