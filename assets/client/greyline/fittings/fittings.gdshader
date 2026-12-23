shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://game/greyline/paving/scale.gdshaderinc"
#include "res://assets/client/greyline/breakage/age.gdshaderinc"

// Baked iron profiles. UV.x chooses the casting finish, UV.y shades its
// recesses. Keep grime stationary across joints at any viewing distance.
uniform sampler2D tooth : filter_linear_mipmap, repeat_enable;
uniform float skylight : hint_range(0.0, 1.0, 0.01) = 0.21;
uniform float room_light : hint_range(0.0, 1.0, 0.01) = 0.12;
uniform float track_return : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform bool archive_wear = false;
varying vec2 scuff;
varying vec4 coat;
varying vec3 bounce;
varying float exposure;

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	vec3 axis = abs(n);
	vec2 plane = axis.y > max(axis.x, axis.z) ? p.xz : (axis.x > axis.z ? p.zy : p.xy);
	// Set the mill's stamped seam between panes, with a small registration
	// shift at the join between two different castings.
	scuff = plane * 0.5 + vec2(0.25, 0.0) + vec2(0.009, -0.006) * (UV.x - 4.0);
	exposure = UV.y;
	// Black gasket, gunmetal, petrol enamel, bronze, steel, brass,
	// green porcelain and the smoked glass of a blind transom.
	coat = vec4(0.055, 0.064, 0.079, 0.29);
	if (UV.x > 6.5) {
		coat = vec4(0.074, 0.17, 0.205, 0.24);
	} else if (UV.x > 5.5) {
		coat = vec4(0.245, 0.375, 0.365, 0.38);
	} else if (UV.x > 4.5) {
		coat = vec4(0.72, 0.478, 0.245, 0.67);
	} else if (UV.x > 3.5) {
		coat = vec4(0.39, 0.46, 0.503, 0.72);
	} else if (UV.x > 2.5) {
		coat = vec4(0.472, 0.253, 0.135, 0.53);
	} else if (UV.x > 1.5) {
		coat = vec4(0.091, 0.221, 0.236, 0.38);
	} else if (UV.x > 0.5) {
		coat = vec4(0.165, 0.195, 0.228, 0.61);
	}
	float sky = max(0.0, dot(n, vec3(-0.394, 0.818, 0.418)));
	float floor_light = max(0.0, -n.y);
	vec3 indirect = vec3(0.73, 0.867, 0.988) * (room_light + skylight * sky);
	indirect += vec3(0.109, 0.068, 0.042) * floor_light;
	// On the night shift the blue rail bed reflects into otherwise black
	// window recesses. This value is zero on all other castings.
	float rail = track_return * max(0.0, n.x) * (1.0 - smoothstep(2.9, 4.3, p.y));
	indirect += vec3(0.57, 0.88, 1.0) * rail * (0.61 + 0.39 * smoothstep(0.37, 2.72, p.y));
	// A rolled edge receives a narrow sky reflection from the metal's
	// exposed shoulder. Flat enamel stays quiet in each recessed panel.
	float roll = clamp((1.0 - max(axis.x, max(axis.y, axis.z))) * 3.75, 0.0, 1.0);
	indirect += vec3(0.084, 0.113, 0.132) * roll * (0.35 + coat.w);
	bounce = coat.rgb * indirect;
	if (UV.x > 6.5) {
		bounce += vec3(0.057, 0.134, 0.156) * (0.64 + 0.36 * sky);
	}
}

void fragment() {
	// Iron samples at two scales supply roughness variation and the
	// oxide mask. Rust has a much weaker blue channel than bare steel.
	vec3 iron = texture(tooth, scuff).rgb;
	float wear = clamp(iron.r * 2.12 + iron.g * 0.82 - 0.18, 0.0, 1.0);
	float patina = smoothstep(0.033, 0.194, iron.r - iron.b);
	float runoff = texture(tooth, scuff * vec2(2.14, 0.28)).r;
	float rust = smoothstep(0.42, 0.72, patina * 0.46 + runoff + iron.r * 0.23);
	NORMAL = pitted(VERTEX, NORMAL, 0.004 * iron.g - 0.002 * rust);
	float grazing = 1.0 - max(0.0, dot(NORMAL, VIEW));
	vec3 reflected = vec3(0.087, 0.134, 0.161) * grazing * grazing * (0.3 + coat.w);
	vec3 finish = mix(coat.rgb, vec3(0.312, 0.161, 0.113), 0.25 * patina + 0.62 * rust);
	ALBEDO = finish * (0.61 + 0.46 * wear) * exposure;
	METALLIC = coat.w * (1.0 - 0.24 * patina + 0.67 * rust);
	ROUGHNESS = clamp(0.51 + 0.23 * wear + 0.11 * patina + 0.34 * rust - 0.448 * coat.w, 0.27, 0.84);
	EMISSION = (bounce + reflected * (1.0 - rust * 0.78)) * (0.61 + 0.55 * wear) * exposure;
	if (archive_wear) {
		// The guard's smoked inserts and brass braces are cast in the
		// same batch. Carry runoff across both, and pit only the frame.
		vec4 s = weather_at(scuff * 5.6);
		float runoff_mark = smoothstep(.34, .78, .67 * s.y + .33 * s.x);
		float bloom = smoothstep(.52, .82, .53 * s.x + .31 * s.w + .16 * s.y);
		if (UV.x > 6.5) {
			float film = .53 * runoff_mark + .29 * bloom;
			ALBEDO = mix(ALBEDO, vec3(.19, .22, .2) * exposure, .58 * bloom);
			ROUGHNESS = mix(ROUGHNESS, .8, film);
			EMISSION *= 1. - film;
		} else {
			float oxide = smoothstep(.37, .69, .48 * s.x + .32 * s.w + .2 * runoff_mark + .19 * s.z);
			vec3 patina_tint = UV.x > 4.5 ? vec3(.09, .205, .159) : vec3(.31, .117, .057);
			ALBEDO = mix(ALBEDO, patina_tint * (.32 + .7 * s.w) * exposure, .8 * oxide);
			METALLIC *= 1. - .78 * oxide;
			ROUGHNESS = mix(ROUGHNESS, .86, oxide);
			EMISSION *= 1. - .5 * oxide - .23 * runoff_mark;
		}
	}
}
