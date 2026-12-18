shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

uniform float light_gain : hint_range(0.0, 1.5, 0.05) = 0.96;
uniform float edge_gain : hint_range(0.0, 1.0, 0.05) = 0.34;
uniform float patina : hint_range(0.0, 1.0, 0.05) = 0.50;

varying vec2 grain_uv;

void vertex() {
	// The rigid pieces are stored in the centimetre-scale local bone frame.
	// Keep the finish attached to the piece through the camera orbit.
	grain_uv = vec2(VERTEX.x + 0.44 * VERTEX.z, VERTEX.y - 0.54 * VERTEX.z);
}

float fleck(vec2 cell) {
	vec3 p = fract(cell.xyx * vec3(0.1031, 0.11369, 0.13787));
	p += dot(p, p.yzx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float brushed(vec2 uv) {
	vec2 cell = floor(uv);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(uv));
	float low = mix(fleck(cell), fleck(cell + vec2(1.0, 0.0)), f.x);
	float high = mix(fleck(cell + vec2(0.0, 1.0)), fleck(cell + vec2(1.0)), f.x);
	return mix(low, high, f.y) - 0.5;
}

// RGB is authored in sRGB. UV carries metal and roughness. UV2 is reserved
// for the signal glass and the enamel's moving grazing-angle reflection.
void fragment() {
	vec3 tint = OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2));
	float edge = 1.0 - max(dot(NORMAL, VIEW), 0.0);
	float roll = smoothstep(0.40, 0.96, edge);
	vec3 ray = reflect(-VIEW, NORMAL);
	float across = dot(ray, VIEW_MATRIX[0].xyz);
	float up = dot(ray, VIEW_MATRIX[1].xyz);
	float cut = up + 0.24 * across;
	float gleam = 1.0 - smoothstep(0.032, 0.18, abs(cut - 0.54));
	gleam *= smoothstep(0.02, 0.11, abs(across + 0.38));
	vec3 sky = mix(tint, vec3(0.63, 0.83, 0.99), 0.44);
	// Fade the streaks below the pixel footprint and keep the lens clean.
	vec2 uv = grain_uv * vec2(1.47, 4.25);
	float fade = 1.0 - smoothstep(0.4, 1.3, length(fwidth(uv)));
	float opaque = step(0.32, UV.y) * (1.0 - step(0.58, UV2.x));
	float wear = patina * fade * brushed(uv) * opaque;
	// Rain dulls the porcelain in broad patches. Only narrow cuts expose
	// the nickel underneath. Keep both effects in the indexed opaque pass.
	vec2 cells = grain_uv * vec2(0.76, 1.18);
	float relief = opaque * (1.0 - smoothstep(0.62, 1.36, length(fwidth(cells))));
	float grain = brushed(cells);
	float nickel = smoothstep(0.26, 0.48, grain + wear * 0.6) * relief * patina;
	vec3 coat = tint * (1.0 - UV2.x * 0.59 + wear * 0.60 + grain * relief * 0.28);
	ALBEDO = mix(coat, vec3(0.53, 0.56, 0.60), nickel * 0.50);
	ROUGHNESS = clamp(UV.y - wear * 0.36 + grain * relief * 0.22 - nickel * 0.25, 0.21, 0.75);
	// Broaden subpixel highlights at tight turns, particularly the visor lip.
	vec3 spread = fwidth(NORMAL);
	ROUGHNESS = min(0.80, ROUGHNESS + 0.14 * min(dot(spread, spread), 1.0));
	METALLIC = UV.x + nickel * 0.28;
	EMISSION = tint * (UV2.x * light_gain + 0.07);
	float reflectivity = UV2.y + 0.16 * UV.x;
	EMISSION += sky * reflectivity * edge_gain * (roll * 0.72 + gleam * 0.91);
	// Warm return in the lower cheek plates, behind the cool glass.
	float lower = 1.0 - smoothstep(0.08, 0.46, abs(up + 0.51));
	vec3 return_light = vec3(0.097, 0.057, 0.03) * lower;
	return_light += vec3(0.022, 0.047, 0.065) * (0.55 + 0.45 * up);
	EMISSION += return_light * (0.24 + 1.13 * reflectivity) * (1.0 - smoothstep(0.3, 0.6, UV2.x));
}
