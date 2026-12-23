shader_type spatial;
// Scene-local adaptation of assets/client/greyline/fittings/freight_body.gdshader.
// The original plate texture is the surface colour sampler.
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
// Oxide red is outbound. Slate blue is returning to the sorting yard.
// Both finishes use the existing yard's rivet, pitting and roughness maps.
uniform sampler2D surface_texture : filter_linear_mipmap, repeat_enable;
uniform sampler2D cut : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rough : filter_linear_mipmap, repeat_enable;
uniform vec4 enamel : source_color = vec4(0.471, 0.119, 0.091, 1.0);

varying vec4 finish;
varying vec4 wear;
varying vec2 mill;
varying vec2 runoff;
varying vec2 ridges;

void vertex() {
	float grade = UV.x;
	float lot = fract(dot(MODEL_MATRIX[3].xz, vec2(0.1913, 0.6319)));
	float side = abs(NORMAL.x) > 0.645 ? 1.0 : 0.0;
	vec3 p = VERTEX;
	vec3 n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	float above = step(0.686, abs(NORMAL.y));
	float along = mix(p.x, -p.z, side);
	float u = mix(along, p.x, above);
	float v = mix(p.y, p.z, above);
	mill = vec2(u * 0.659, v * 0.584) + vec2(0.94 * lot, 0.137);
	runoff = vec2(u * 2.136 + lot, v * 0.29 + 0.627 * lot);
	float sky = smoothstep(-0.55, 0.885, dot(n, vec3(-0.386, 0.824, 0.413)));
	float fade = 1.0 - smoothstep(-1.21, -0.36, p.y);
	wear = vec4(clamp(UV.y, 0.0, 1.0), smoothstep(1.0, 1.17, UV.y), sky, fade);
	ridges = vec2((u + mix(1.0715, 2.869, side)) * 2.79, step(9.5, grade) * (1.0 - above));
	finish = vec4(0.034, 0.047, 0.06, 0.17);
	if (grade >= 8.5 || grade == 5.0) {
		finish = vec4(enamel.rgb * (0.935 + 0.109 * lot), 0.424);
	} else if (grade == 8.0) {
		finish = vec4(0.68, 0.573, 0.402, 0.26);
	} else if (grade == 7.0) {
		finish = vec4(0.584, 0.438, 0.263, 0.754);
	} else if (grade == 6.0) {
		finish = vec4(mix(enamel.rgb, vec3(0.667, 0.588, 0.489), 0.391), 0.671);
	} else if (grade == 4.0) {
		finish = vec4(0.488, 0.274, 0.124, 0.724);
	} else if (grade == 3.0) {
		finish = vec4(0.448, 0.501, 0.526, 0.835);
	} else if (grade == 2.0) {
		finish = vec4(0.141, 0.177, 0.21, 0.572);
	} else if (grade == 1.0) {
		finish = vec4(0.103, 0.131, 0.145, 0.683);
	}
}

void fragment() {
	vec3 flakes = texture(surface_texture, mill).rgb;
	float pit = texture(rough, mill).r;
	vec2 scratch = 2.0 * texture(cut, mill).rg - 1.0;
	vec3 drips = texture(surface_texture, runoff).rgb;
	float crisp = 1.0 - smoothstep(0.006, 0.048, length(fwidth(mill)));
	float scratch_depth = clamp((flakes.g - 0.271) * 2.15 - (pit - 0.51) * 0.55, -0.33, 0.372);
	float oxide = smoothstep(0.042, 0.167, flakes.r - flakes.b + (drips.r - drips.g) * 0.58);
	vec4 decay = texture(scale_map, mill*.44);
	float bleed = smoothstep(.46,.73,.55*decay.g + .37*decay.r + .15*wear.w + .08*decay.a);
	oxide = max(oxide, bleed);
	float exposed = smoothstep(0.219, 0.367, scratch_depth + 0.064 * wear.y);
	vec3 pigment = mix(finish.rgb, vec3(0.325, 0.139, 0.076), oxide * 0.68);
	pigment = mix(pigment, vec3(0.527, 0.492, 0.445), exposed * 0.383 * crisp);
	pigment *= (0.936 + 0.47 * scratch_depth + 0.23 * wear.y) * (0.93 + 0.31 * drips.b);
	pigment *= 1.0 - (0.106 + 0.18 * (1.0 - drips.g)) * wear.w;
	// Preserve a faint rhythm at distance once the pressed side resolves
	// to less than a pixel. Filter the bars before they become subpixel.
	float blur = 1.0 - smoothstep(0.15, 0.451, fwidth(ridges.x));
	float raised = 1.0 - smoothstep(0.134, 0.321, abs(fract(ridges.x) - 0.5));
	pigment *= 1.0 - ridges.y * blur * (0.31 - 0.424 * raised);
	vec3 n = normalize(NORMAL + (scratch.x * TANGENT + scratch.y * BINORMAL) * 0.178 * crisp);
	vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, n);
	float cold = 1.0 - smoothstep(0.03, 0.243, abs(ray.y - ray.z * 0.187 - 0.37));
	float warm = 1.0 - smoothstep(0.057, 0.277, abs(ray.y + ray.x * 0.14 + 0.326));
	float rim = 1.0 - clamp(dot(n, VIEW), 0.0, 1.0);
	vec3 glint = vec3(0.177, 0.245, 0.313) * cold + vec3(0.231, 0.136, 0.066) * warm;
	glint = (glint + vec3(0.082, 0.125, 0.163) * rim * rim) * (0.287 + 0.536 * crisp) * finish.a;
	vec3 bounce = mix(vec3(0.196, 0.174, 0.144), vec3(0.219, 0.309, 0.388), wear.z);
	NORMAL = n;
	ALBEDO = pigment * wear.x;
	ROUGHNESS = clamp(0.592 + 0.211 * pit - 0.33 * finish.a + 0.245 * oxide - 0.13 * wear.y, 0.292, 0.839);
	METALLIC = finish.a * (1.0 - oxide * 0.81);
	EMISSION = (glint * (1.-.66*oxide) + pigment * (bounce + 0.101 * wear.y)) * wear.x;
}
