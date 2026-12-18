shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

#include "res://game/seven/alloy/hide.gdshaderinc"
#include "res://game/induction/creatures/deep/deep_shape.gdshaderinc"

uniform bool gill = false;
uniform vec4 base_tint : source_color = vec4(0.072, 0.062, 0.085, 1.0);
uniform vec4 plate_tint : source_color = vec4(0.228, 0.318, 0.372, 1.0);
uniform vec4 rust_tint : source_color = vec4(0.683, 0.489, 0.321, 1.0);
uniform vec4 salt_tint : source_color = vec4(0.982, 0.922, 0.775, 1.0);

void vertex() {
	rest = VERTEX;
	if (gill) {
		open_gill(VERTEX, NORMAL, UV.y, UV2.y, 0.0);
	} else {
		hinge_plate(VERTEX, NORMAL, vec3(0.39, 0.24, 0.05), UV.y);
		float side = sign(rest.x);
		float flex = UV2.y;
		// The lower scales slide under their neighbours when the guard
		// braces, leaving room for the side cue and the raised forearms.
		float brace = max(smoothstep(0.045, 0.19, -hinge.x), smoothstep(0.032, 0.162, -hinge.z));
		float shingle = (1.0 - smoothstep(0.16, 0.49, rest.y));
		float outer = smoothstep(0.54, 0.93, abs(rest.x));
		VERTEX += brace * shingle * vec3(
			-side * outer * 0.17, 0.095 + 0.091 * flex, 0.032 * outer
		);
		// Flex the free ends around the shoulder instead of moving the
		// rigid sockets. A spent guard's spurs droop towards the hands.
		vec3 drag = vec3(
			0.22 * (side * wake.x + wake.y),
			-0.27 * (wake.x + side * wake.y) + 0.052 * wake.w,
			0.24 * wake.z
		);
		VERTEX += flex * drag;
	}
	shell_light = alloy_sample((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

// Band-limited mineral patches. Reuse the four corners for pits and salt.
float patina(vec2 p) {
	vec2 cell = floor(p);
	vec2 sub = fract(p);
	vec2 blend = sub * sub * (3.0 - 2.0 * sub);
	vec4 h = dot(cell, vec2(0.1031, 0.1737)) + vec4(0.0, 0.1031, 0.1737, 0.2768);
	h = fract(h);
	h = fract(h * h * (h + 61.2));
	return mix(mix(h.x, h.y, blend.x), mix(h.z, h.w, blend.x), blend.y);
}

void fragment() {
	vec3 p = vec3(abs(rest.x) + rest.x * 0.064, rest.yz);
	vec3 footprint = fwidth(rest);
	float pixel = max(max(footprint.x, footprint.y), footprint.z);
	float detail = 1.0 - smoothstep(0.006, 0.029, pixel);
	float grazing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float edge = grazing * grazing;
	float fluting = sin(dot(p, vec3(19.0, -11.0, 26.0)));
	vec2 grain = vec2(p.x - 0.39 * p.z, p.y + 0.45 * p.z);
	float crust = patina(grain * 18.0);
	float chips = patina(grain * 84.0 + crust);
	float small = 1.0 - smoothstep(0.0028, 0.012, pixel);
	float saltline = sin(dot(p, vec3(39.0, 56.0, -33.0)) + 3.0 * crust + fluting);
	float scratch = smoothstep(0.78, 0.96, saltline + 0.2 * chips) * detail;
	float wear = (crust - 0.5) * detail + (chips - 0.5) * small;
	float shell = UV.x + 0.13 * wear;
	float ridge = smoothstep(0.36, 0.56, shell);
	float salt = smoothstep(0.6, 0.81, shell);
	float pit = smoothstep(0.68, 0.92, chips) * small;
	float polish = smoothstep(0.26, 0.4, shell);
	vec3 color = mix(base_tint.rgb, plate_tint.rgb, smoothstep(0.13, 0.32, shell));
	color = mix(color, rust_tint.rgb, ridge);
	color = mix(color, salt_tint.rgb, salt);
	color *= 1.0 - pit * 0.6 + 0.21 * wear;
	color = mix(color, salt_tint.rgb, 0.23 * scratch * polish);
	ALBEDO = color;
	ROUGHNESS = 0.43 - 0.16 * ridge + 0.21 * salt + 0.12 * wear;
	SPECULAR = 0.5;
	EMISSION = alloy_carapace(0.20 + edge * 0.21, ALBEDO,
			ROUGHNESS, mat3(INV_VIEW_MATRIX), NORMAL, VIEW);
	EMISSION += ALBEDO * (hinge.w * 0.33 * ridge);
	// Drops are solid amber at their centre with a thin wet meniscus.
	if (UV2.x > 1.5) {
		ALBEDO = mix(vec3(0.845, 0.416, 0.096), rust_tint.rgb, edge);
		EMISSION = ALBEDO * (0.20 + 0.48 * hinge.w);
		ROUGHNESS = 0.21;
	}
	EMISSION += shell_rim(grazing);
	alloy_trace(ALBEDO, EMISSION, SPECULAR);
}
