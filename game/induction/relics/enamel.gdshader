shader_type spatial;
render_mode specular_schlick_ggx;

uniform vec4 enamel : source_color = vec4(0.13, 0.91, 0.91, 1.0);
uniform vec4 glint : source_color = vec4(0.6, 0.99, 1.0, 1.0);
uniform bool vessel = false;

// The meshes turn on local Z. A ring's shoulders keep the original flat
// normals, so the highlights track the body camera across the machined edge.
varying vec3 local;
varying float shoulder;
varying vec3 radial;

void vertex() {
	local = VERTEX;
	shoulder = 4.0 * abs(NORMAL.z) * (1.0 - abs(NORMAL.z));
	radial = vec3(0.0);
	if (vessel) {
		radial = mat3(VIEW_MATRIX) * (MODEL_NORMAL_MATRIX * vec3(VERTEX.xy, 0.0));
	}
}

// The eight index cuts lie halfway between the raised compass points.
// Fade the incision when its width falls below one display pixel.
float index_cut(vec2 p, float radius) {
	vec2 q = abs(p);
	vec2 sector = vec2(max(q.x, q.y), min(q.x, q.y));
	float d = abs(dot(sector, vec2(0.382683, -0.923880)));
	float width = max(fwidth(d), 0.001);
	float tick = 1.0 - smoothstep(0.003, 0.009 + width, d);
	return tick * smoothstep(0.426, 0.452, radius) * (1.0 - smoothstep(0.008, 0.022, width));
}

void fragment() {
	float edge = 1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0);
	float clock = 0.5 + 0.5 * sin(3.141593 * TIME - UV.y * 4.0);
	float brass = step(0.45, UV.x);
	float crown = step(0.64, UV.x);
	float inlay = step(0.78, UV.x);
	float gem = step(0.9, UV.x);
	vec3 steel = mix(vec3(0.059, 0.097, 0.126), vec3(0.095, 0.153, 0.195), step(0.15, UV.x));
	vec3 gilt = mix(vec3(0.369, 0.194, 0.089), vec3(0.697, 0.409, 0.172), crown);
	vec3 housing = mix(steel, gilt, brass);
	vec3 light = mix(enamel.rgb, glint.rgb, gem);

	float groove = 0.0;
	float seat = 1.0;
	float glass = 0.53 + 0.21 * clock + 0.285 * gem;
	if (vessel) {
		// Leave the white sign readable while turning down its hot centre.
		float height = abs(local.z);
		float collar = smoothstep(0.108, 0.16, height);
		glass = (0.32 + 0.118 * clock + 0.257 * gem) * (1.0 - 0.26 * collar);
		seat = 0.65 + 0.35 * smoothstep(-0.24, -0.12, local.z);
	} else {
		float radius = length(local.xy);
		groove = crown * index_cut(local.xy, radius);
		// Receiver shadow under the concentric lips. Keep the steel recess
		// between the enamel and brass separate from the exposed shoulders.
		float clear_span = min(abs(radius - 0.192), abs(radius - 0.38));
		float open_face = smoothstep(0.013, 0.061, clear_span);
		groove += (1.0 - brass) * (1.0 - open_face) * 0.68;
		seat = 0.22 + 0.78 * smoothstep(0.0, 0.068, local.z);
	}

	float polish = shoulder * (1.0 - groove);
	float reflection = smoothstep(0.3, 0.74, reflect(-VIEW, NORMAL).y);
	vec3 return_light = mix(vec3(0.044, 0.071, 0.097), vec3(0.125, 0.088, 0.063), brass);
	vec3 bounce = return_light * (0.48 + 0.42 * reflection + 0.54 * edge * edge);
	vec3 reflection_band = vec3(0.176, 0.197, 0.20) * polish * (0.32 + 0.68 * reflection);
	float joint = seat * (1.0 - 0.69 * groove);
	ALBEDO = mix(housing * joint, light * 0.24, inlay);
	ROUGHNESS = mix(0.51 - 0.10 * brass - 0.11 * polish + 0.24 * groove, 0.52, inlay);
	METALLIC = (0.52 + 0.15 * polish) * (1.0 - inlay);
	EMISSION = mix((bounce + reflection_band) * joint,
			light * (glass + 0.12 * edge + 0.09 * shoulder), inlay);

	if (vessel) {
		// The octagonal cage has a round, polished insert. The narrow
		// reflected window softens to a broader patch on a distant vial.
		float pane = inlay * (1.0 - gem);
		vec3 curve = radial * inversesqrt(max(dot(radial, radial), 0.00001));
		NORMAL = normalize(mix(NORMAL, curve, pane * 0.89));
		vec3 ray = reflect(-VIEW, NORMAL);
		float window = ray.x + 0.16 * ray.y - 0.19 * (mat3(INV_VIEW_MATRIX) * ray).z;
		float pitch = max(fwidth(window), 0.001);
		float sharp = 1.0 - smoothstep(0.092, 0.38, pitch);
		float flank = abs(window + 0.59);
		float strip = 1.0 - smoothstep(0.017, 0.069 + pitch * 0.42, flank);
		float wash = 1.0 - smoothstep(0.04, 0.32, flank);
		float return_strip = 1.0 - smoothstep(0.02, 0.13, abs(window - 0.66));
		float fresnel = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float h = abs(local.z);
		float px = max(fwidth(h), 0.0001);
		float crisp = 1.0 - smoothstep(0.006, 0.022, px);
		float collar = 1.0 - smoothstep(0.103, 0.155, h);
		float bead = 1.0 - smoothstep(0.001, 0.005 + px, abs(h - 0.133));
		vec3 sky = vec3(0.68, 0.86, 1.0) * (strip * sharp * 0.50 + wash * 0.14);
		vec3 floor_light = vec3(1.0, 0.49, 0.27) * (return_strip * 0.24 + bead * 0.25 * crisp);
		float fill = 0.48 + 0.51 * collar + 0.32 * smoothstep(-0.12, 0.08, local.z);
		EMISSION = mix(EMISSION, EMISSION * fill + (sky + floor_light) * (0.24 + 0.76 * collar)
				+ vec3(0.42, 0.23, 0.24) * fresnel * fresnel, pane);

		// An inset compression line and the return from the roof break
		// up the two brass hoops, including their shadowed underside.
		float channel = (1.0 - smoothstep(0.001, 0.004 + px, abs(h - 0.196))) * crisp;
		float hoop = crown * (1.0 - inlay);
		EMISSION += (1.0 - inlay) * (sky * 0.42 + vec3(0.055, 0.063, 0.078));
		EMISSION += hoop * vec3(0.25, 0.127, 0.048) * (0.48 + 0.52 * shoulder);
		EMISSION *= 1.0 - channel * hoop * 0.74;
		ALBEDO *= 1.0 - channel * hoop * 0.62;

		// Ivory enamel on the raised sign, smoked steel on the round cap.
		float cap = gem * step(0.245, h);
		float badge = gem - cap;
		float relief = smoothstep(0.206, 0.217, max(abs(local.x), abs(local.y)));
		EMISSION *= 1.0 - 0.56 * badge * (1.0 - relief);
		float seal = 1.0 - smoothstep(0.002, 0.009 + px, abs(length(local.xy) - 0.066));
		vec3 lid = vec3(0.079, 0.106, 0.132) + sky * 0.33
				+ vec3(0.42, 0.24, 0.093) * seal * crisp;
		EMISSION = mix(EMISSION, lid, cap);
		ALBEDO = mix(ALBEDO, vec3(0.087, 0.113, 0.15), cap);
		ROUGHNESS = mix(ROUGHNESS, 0.24, pane + cap);
		METALLIC = mix(METALLIC, 0.61, cap);
	}
}
