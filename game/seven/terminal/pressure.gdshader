shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://game/seven/alloy/surface.gdshaderinc"

group_uniforms Coating;
uniform vec3 paint : source_color = vec3(0.29, 0.38, 0.41);
uniform vec3 steel : source_color = vec3(0.64, 0.69, 0.69);
uniform vec3 copper : source_color = vec3(0.72, 0.48, 0.29);
uniform vec3 seal : source_color = vec3(0.078, 0.111, 0.135);
uniform sampler2D oxide : filter_linear_mipmap, repeat_disable;

group_uniforms Indicators;
uniform int indicator : hint_enum("Standby", "Available", "Started") = 0;
uniform float convergence : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float progress : hint_range(0.0, 1.0, 0.001) = 0.0;
uniform vec3 amber : source_color = vec3(1.0, 0.62, 0.21);
uniform vec3 ivory : source_color = vec3(1.0, 0.84, 0.51);
uniform float intensity : hint_range(0.3, 2.0, 0.05) = 1.12;

group_uniforms Inspection;
uniform int alloy_preview : hint_range(0, 5, 1) = 0;

varying vec2 casting;
varying float return_light;

void vertex() {
	casting = VERTEX.xy + VERTEX.z * vec2(0.19, -0.11);
	// Overhead steel and the warm deck reflect into opposite facets.
	// Keep the return on the raised metal, away from sockets and recesses.
	return_light = (0.108 + 0.17 * max(-NORMAL.y, 0.0) + 0.084 * abs(NORMAL.x))
			* smoothstep(0.05, 0.116, VERTEX.z);
}

// UV2.x is one face ID per triangle. UV2.y and UV.y contain separate,
// mesh-locked edge and paint masks. No screen sampling or moving wear.
void fragment() {
	int face = int(UV2.x + 0.5);
	// Use the first cell of the hall iron atlas. The chipped enamel and
	// the serviced fasteners stay anchored when the dial turns in view.
	float grain = texture(oxide, casting * vec2(0.215, 0.33) + vec2(0.25)).r;
	float patina = smoothstep(0.39, 0.75, grain);
	float wear = face == 1 ? alloy_wear(UV2.y, UV.y * (1.28 - 0.54 * patina)) : 0.0;
	float slot = face == 7 ? 1.0 : 0.0;
	vec3 pigment = seal;
	float metal = 0.05;
	float rough = 0.67;
	vec3 lit = vec3(0.0);
	if (face == 1) {
		pigment = mix(paint * (1.13 - 0.38 * patina), steel, wear);
		metal = wear;
		rough = mix(0.52, 0.31, wear);
	} else if (face == 2 || face == 3) {
		pigment = face == 3 ? mix(copper, vec3(0.21, 0.35, 0.33), patina * 0.72) : steel * (0.80 - 0.18 * patina);
		metal = face == 3 ? 0.67 : 0.81;
		rough = (face == 3 ? 0.405 : 0.44) + 0.15 * patina;
	} else if (face == 4 && indicator == 0) {
		lit = amber * 0.83;
	} else if (face == 5 && indicator == 1) {
		// Both vanes run from the outside to the latch. Keep the full shape
		// legible even during the gap between sweeps.
		float front = convergence * 1.68 - 0.34;
		float sweep = 1.0 - smoothstep(0.04, 0.34, abs(UV.x - front));
		lit = mix(amber * 0.70, ivory, sweep);
	} else if (face == 6 && indicator == 2) {
		lit = ivory;
	} else if (face == 7) {
		pigment = seal * 1.7;
		lit = alloy_slot(slot, UV.x, progress, amber, 1.0);
	}
	if (face >= 4 && face <= 6) {
		lit *= 1.035 - 0.095 * patina;
	}
	ALBEDO = pigment;
	METALLIC = metal;
	ROUGHNESS = rough;
	SPECULAR = face < 4 ? 0.45 : 0.07;
	EMISSION = lit * intensity;
	if (face >= 1 && face <= 3) {
		EMISSION += (pigment + vec3(0.065)) * vec3(0.79, 0.91, 1.0) * return_light;
	}
	if (alloy_preview > 0) {
		float filled = slot * alloy_fill(UV.x, progress);
		ALBEDO = vec3(0.0);
		METALLIC = 0.0;
		SPECULAR = 0.0;
		EMISSION = vec3(alloy_debug(alloy_preview, wear, slot, filled, metal, rough));
	}
}
