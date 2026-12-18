shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://game/seven/alloy/hide.gdshaderinc"
#include "res://game/induction/creatures/deep/deep_shape.gdshaderinc"

uniform sampler2D tooth : filter_linear_mipmap, repeat_enable;
uniform vec4 brass : source_color = vec4(0.625, 0.396, 0.179, 1.0);
uniform vec4 gold : source_color = vec4(0.896, 0.668, 0.362, 1.0);
uniform vec4 crimson : source_color = vec4(0.413, 0.079, 0.051, 1.0);
varying vec3 pigment;
varying vec3 polish;

void vertex() {
	rest = VERTEX;
	float grade = mod(UV.x, 16.0);
	float side = sign(VERTEX.x);
	// The striker and folded sheets trail the same impulse as the
	// mantle's free tips. They hold still when the player freezes a hit.
	if (UV.x > 31.5) {
		float free_tip = smoothstep(0.968, 1.368, rest.y);
		VERTEX.z += free_tip * (0.39 * wake.z + side * 0.17 * wake.y);
		VERTEX.x += free_tip * 0.21 * wake.y;
	} else if (UV.x > 15.5) {
		float swing = clamp(wake.y + wake.z * side, -0.43, 0.43);
		float c = cos(swing);
		float s = sin(swing);
		mat2 pendulum = mat2(vec2(c, s), vec2(-s, c));
		vec2 pin = vec2(side * 0.747, 0.946);
		VERTEX.xy = pin + pendulum * (VERTEX.xy - pin);
		NORMAL.xy = pendulum * NORMAL.xy;
	}
	hinge_plate(VERTEX, NORMAL, vec3(0.39, 0.24, 0.05), 1.0);
	shell_light = alloy_sample((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);

	// Metalness, roughness, emitted light. Hard edges duplicate their
	// vertices so all finishes share one surface without blending seams.
	pigment = vec3(0.081, 0.094, 0.119);
	polish = vec3(0.64, 0.37, 0.0);
	if (grade > 13.5) {
		pigment = vec3(0.60, 0.448, 0.252);
		polish = vec3(0.0, 0.77, 0.0);
	} else if (grade > 12.5) {
		pigment = crimson.rgb;
		polish = vec3(0.08, 0.34, 0.09);
	} else if (grade > 11.5) {
		pigment = vec3(0.672, 0.055, 0.035);
		polish = vec3(0.266, 0.213, 0.32);
	} else if (grade > 10.5) {
		pigment = vec3(0.98, 0.429, 0.139);
		polish = vec3(0.17, 0.21, 0.77);
	} else if (grade > 9.5) {
		pigment = vec3(0.73, 0.646, 0.499);
		polish = vec3(0.16, 0.4, 0.0);
	} else if (grade > 8.5) {
		pigment = vec3(0.23, 0.13, 0.087);
		polish = vec3(0.02, 0.64, 0.0);
	} else if (grade > 7.5) {
		pigment = crimson.rgb;
		polish = vec3(0.18, 0.28, 0.0);
	} else if (grade > 4.5) {
		pigment = gold.rgb;
		polish.xy = vec2(0.83, 0.24);
	} else if (grade > 3.5) {
		pigment = vec3(0.72, 0.75, 0.78);
	} else if (grade > 2.5) {
		pigment = brass.rgb;
		polish.xy = vec2(0.76, 0.29);
	} else if (grade > 1.5) {
		pigment = vec3(0.053, 0.273, 0.266);
		polish.xy = vec2(0.23, 0.31);
	} else if (grade > 0.5) {
		pigment = vec3(0.239, 0.294, 0.333);
	}
}

void fragment() {
	vec2 stamp = rest.xy + vec2(0.529, -0.72) * rest.z;
	float patina = texture(tooth, stamp * 0.73).r;
	// Scrape the paint on planished rims and leave the sockets grimy.
	float scoring = texture(tooth, stamp * vec2(0.84, 3.8)).r;
	float age = smoothstep(0.4, 0.77, patina);
	float worn = smoothstep(0.56, 0.82, scoring) * smoothstep(0.86, 1.12, UV.y);
	float sheen = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float edge = sheen * sheen;
	vec3 enamel = mix(pigment, pigment * vec3(0.48, 0.53, 0.51), age);
	enamel = mix(enamel, vec3(0.661, 0.579, 0.498), worn * 0.71);
	ALBEDO = enamel * (0.96 + 0.16 * (scoring - 0.4)) * UV.y;
	METALLIC = polish.x;
	ROUGHNESS = polish.y + 0.19 * age + 0.045 * scoring;
	SPECULAR = 0.5;
	EMISSION = alloy_carapace(0.23 + 0.26 * edge, ALBEDO, ROUGHNESS,
			mat3(INV_VIEW_MATRIX), NORMAL, VIEW);
	EMISSION += ALBEDO * polish.z * (0.8 + 0.6 * hinge.w);
	EMISSION += shell_rim(sheen);
	alloy_trace(ALBEDO, EMISSION, SPECULAR);
}
