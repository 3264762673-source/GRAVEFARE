shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/scale.gdshaderinc"

// A hard edge keeps the finish of its own face. Windows and enamel share
// one batch with the frame. Reflect the cool sky on the exposed lips.
uniform sampler2D tooth : filter_linear_mipmap, repeat_enable;
varying vec2 scuff;
varying vec2 plate;
varying vec4 coat;
varying vec3 interior;
varying vec2 recess;

void vertex() {
	float zone = floor(UV.x);
	recess = vec2(fract(UV.x) * 4.0, UV.y - 2.0);
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
	plate = abs(normal.y) > .66 ? p.xz : vec2(abs(normal.x) > abs(normal.z) ? p.z : p.x, p.y);
	scuff = vec2(p.x + 0.63 * p.z, p.y - p.z * 0.31) * 0.32;
	coat = vec4(0.12, 0.148, 0.18, 0.68);
	interior = vec3(0.0);
	if (zone > 11.5) {
		interior = vec3(1.0, 0.17, 0.06);
	} else if (zone > 10.5) {
		interior = vec3(0.32, 0.65, 0.72);
	} else if (zone > 9.5) {
		interior = vec3(0.83, 0.455, 0.185);
	} else if (zone > 8.5) {
		interior = vec3(1.14, 0.78, 0.36);
	} else if (zone > 7.5) {
		interior = vec3(0.59, 0.925, 1.11);
	} else if (zone > 6.5) {
		coat = vec4(0.035, 0.039, 0.042, 0.24);
	} else if (zone > 2.5) {
		coat = vec4(0.082, 0.226, 0.235, 0.41);
	} else if (zone > 1.5) {
		coat = vec4(0.30, 0.32, 0.34, 0.09);
	} else if (zone > 0.5) {
		coat = vec4(0.588, 0.36, 0.16, 0.55);
	}
	float sky = max(0.0, dot(normal, vec3(-0.37, 0.82, -0.427)));
	interior += coat.rgb * (0.08 + 0.25 * sky);
}

void fragment() {
	vec3 flake = texture(tooth, scuff).rgb;
	float scratch = flake.r;
	float scale = smoothstep(0.05, 0.18, flake.r - flake.b);
	vec4 runoff = texture(scale_map, plate * .307);
	float drip = .48*runoff.g+.37*runoff.r+.15*runoff.a;
	float rust = smoothstep(0.38, 0.69, drip + 0.19 * scale) * step(recess.y, -0.5);
	NORMAL = pitted(VERTEX, NORMAL, 0.006 * flake.g - 0.002 * rust);
	vec3 light = interior;
	if (recess.y > -0.5) {
		// Lead ribs, soot and a darker hood over a recessed window.
		vec2 pane = abs(recess * 2.0 - 1.0);
		float lintel = 1.0 - smoothstep(.41, .97, pane.y);
		float jamb = 1.0 - smoothstep(.20, 1.0, pane.x);
		float bar = smoothstep(.028, .11, abs(recess.y - .66));
		float light_gain = (.40 + .66 * lintel * jamb) * (.42 + bar * .58);
		light *= light_gain * (.83 + .31 * scratch);
	}
	float grazing = 1.0 - max(0.0, dot(NORMAL, VIEW));
	ALBEDO = mix(coat.rgb, vec3(0.36, 0.137, 0.062), rust * 0.81) * (0.68 + 0.62 * scratch);
	METALLIC = coat.w * (1.0 - 0.92 * rust);
	ROUGHNESS = min(0.93, 0.48 + 0.31 * scratch - coat.w * 0.44 + 0.42 * rust);
	EMISSION = light * (1.0 - .52*rust) + vec3(0.064, 0.112, 0.13) * (0.53 + coat.w) * grazing * grazing;
}
