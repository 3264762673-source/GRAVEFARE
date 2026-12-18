shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// One opaque surface for both faces, the folded brass letter and its status
// strip. Each switch keeps its own material so the two routes stay independent.
uniform sampler2D tooth : filter_linear_mipmap, repeat_enable;
uniform sampler2D knurl : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec4 brass : source_color = vec4(0.79, 0.53, 0.256, 1.0);
uniform vec4 lamp : source_color = vec4(0.41, 0.934, 0.955, 1.0);
uniform float ready = 0.0;
uniform float trouble = 0.0;

varying vec2 drift;
varying vec2 face;
varying vec4 alloy;
varying vec3 wear;
varying vec3 signal_glass;
varying float bracket;

void vertex() {
	float zone = UV.x;
	drift = vec2(VERTEX.x * 0.6 + VERTEX.z * 0.77, VERTEX.y + VERTEX.z * 0.32);
	face = VERTEX.xy - vec2(0.0, 2.268);
	alloy = vec4(0.037, 0.049, 0.061, 0.34);
	wear = vec3(clamp(UV.y, 0.0, 1.0), smoothstep(1.0, 1.2, UV.y), 0.0);
	signal_glass = vec3(0.0);
	bracket = 0.0;
	if (zone > 9.5) {
		alloy = vec4(0.424, 0.251, 0.104, 0.61);
	} else if (zone > 8.5) {
		alloy = vec4(0.238, 0.029, 0.023, 0.14);
	} else if (zone > 7.5) {
		alloy = vec4(0.093, 0.117, 0.145, 0.11);
		vec3 lit = mix(vec3(1.0, 0.427, 0.067), lamp.rgb, ready);
		lit = mix(lit, vec3(1.0, 0.065, 0.022), trouble);
		signal_glass = lit * (0.61 + 0.39 * ready);
	} else if (zone > 6.5) {
		alloy = vec4(0.438, 0.479, 0.498, 0.76);
	} else if (zone > 5.5) {
		alloy = vec4(0.763, 0.047, 0.035, 0.06);
		wear.z = 1.0;
	} else if (zone > 4.5) {
		alloy = vec4(0.795, 0.546, 0.238, 0.85);
	} else if (zone > 3.5) {
		alloy = vec4(0.696, 0.518, 0.286, 0.52);
	} else if (zone > 2.5) {
		alloy = vec4(0.079, 0.249, 0.238, 0.47);
	} else if (zone > 1.5) {
		alloy = vec4(0.448, 0.266, 0.123, 0.76);
	} else if (zone > 0.5) {
		alloy = vec4(brass.rgb, 0.75);
		bracket = 1.0;
	}
}

void fragment() {
	vec3 grain = texture(tooth, drift).rgb;
	float grazing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// The turned marks follow the plate, including when the player passes
	// its reverse side. Suppress the grooves before their frequency aliases.
	float radius = length(face);
	float field = smoothstep(0.30, 0.385, radius);
	float clarity = 1.0 - smoothstep(0.006, 0.026, length(fwidth(face)));
	vec2 flow = mix(vec2(face.x * 0.9, face.y * 5.4), vec2(face.x * 0.8, radius * 8.9), field);
	float spun = texture(tooth, flow + vec2(0.163, 0.107)).g;
	vec2 scuff = texture(knurl, drift * 2.3).rg * 2.0 - 1.0;
	vec3 normal = normalize(NORMAL + (TANGENT * scuff.x + BINORMAL * scuff.y)
			* (0.17 - 0.09 * wear.z) * clarity);
	vec3 outside = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, normal);
	float blue = 1.0 - smoothstep(0.05, 0.38, abs(outside.y + 0.18 * outside.x - 0.51));
	float gold = 1.0 - smoothstep(0.024, 0.25, abs(outside.y - 0.14 * outside.z + 0.25));
	vec3 sky = mix(vec3(0.137, 0.084, 0.052), vec3(0.168, 0.239, 0.305),
			smoothstep(-0.72, 0.57, (mat3(INV_VIEW_MATRIX) * normal).y));
	vec3 shine = vec3(0.147, 0.209, 0.271) * blue + vec3(0.249, 0.147, 0.067) * gold;
	shine *= alloy.a * (0.22 + 0.5 * clarity) + 0.29 * wear.z;
	float cut = clamp((grain.r - 0.27) * 0.79 + (spun - 0.24) * 0.47, -0.29, 0.34);
	float nicks = smoothstep(0.16, 0.38, cut + 0.14 * wear.y) * alloy.a;
	vec3 paint = mix(alloy.rgb, vec3(0.552, 0.452, 0.308), nicks * (0.35 + 0.4 * clarity));
	paint *= 1.0 + cut * (0.44 + 0.39 * clarity) + wear.y * 0.169;
	float detail = dot(fwidth(normal), fwidth(normal));
	NORMAL = normalize(mix(normal, NORMAL, bracket));
	ALBEDO = paint * wear.x;
	METALLIC = alloy.a;
	ROUGHNESS = clamp(0.48 - 0.248 * alloy.a + 0.18 * grain.g - 0.19 * wear.z + 0.08 * detail, 0.21, 0.76);
	EMISSION = (paint * (sky + 0.13 * wear.y + 0.22 * wear.z) + shine) * wear.x;
	EMISSION += signal_glass * (0.74 + 0.33 * wear.x);
	if (bracket > 0.5) {
		ALBEDO = alloy.rgb * (0.83 + grain.r * 0.43);
		ROUGHNESS = 0.46 - 0.75 * 0.22 + grain.r * 0.24;
		EMISSION = alloy.rgb * (0.075 + 0.23 * grazing * grazing);
	}
}
