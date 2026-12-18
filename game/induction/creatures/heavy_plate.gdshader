shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

#include "res://game/seven/alloy/hide.gdshaderinc"
#include "res://game/induction/creatures/shell_hinge.gdshaderinc"

// Pigment runs from umber to a worn bone edge. U above .72 marks the
// glossier tissue beneath the rib arches. Both share a single opaque draw.
uniform vec4 root_tint : source_color = vec4(0.17, 0.10, 0.132, 1.0);
uniform vec4 tip_tint : source_color = vec4(0.91, 0.797, 0.605, 1.0);
uniform vec4 sac_tint : source_color = vec4(1.0, 0.55, 0.135, 1.0);
uniform vec4 vein_tint : source_color = vec4(0.235, 0.067, 0.052, 1.0);
uniform bool membrane = false;
varying vec3 rest;

void vertex() {
	// Keep pigment anchored to the uninflated skin as the ribs spread.
	rest = VERTEX;
	if (membrane) {
		// The full body already swells. Open the front of each rib, keeping
		// the spine fixed and the amber sacs tucked behind the moving tips.
		float tissue = step(0.72, UV.x);
		float tip = UV.y * (1.0 - tissue);
		float side = sign(VERTEX.x);
		float expansion = hinge.x + side * hinge.y;
		vec3 gain = vec3(
			1.0 + expansion * (0.39 + 0.50 * tip),
			1.0 + hinge.z * (0.5 + 1.3 * tip),
			1.0 + expansion * (0.24 + 0.32 * tip)
		);
		VERTEX = (VERTEX + vec3(0.0, 0.04, 0.0)) * gain - vec3(0.0, 0.04, 0.0);
		NORMAL = normalize(NORMAL / gain);
	} else {
		hinge_plate(VERTEX, NORMAL, vec3(0.39, 0.24, 0.05), UV.y);
	}
	shell_light = alloy_sample((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	float fresnel = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	vec3 footprint = fwidth(rest);
	float pixel = max(max(footprint.x, footprint.y), footprint.z);
	vec3 p = vec3(abs(rest.x) + 0.07 * rest.x, rest.yz);
	float fold = sin(dot(p, vec3(16.0, 28.0, -11.0)));
	if (UV.x > 0.72) {
		// Uneven forks in a darker dermis. Fade the detail on distant sacs.
		float ripple = sin(dot(p, vec3(-35.0, 42.0, 37.0)) + fold);
		float strand = dot(p, vec3(6.2, 1.5, 3.3)) + 0.12 * fold + 0.044 * ripple;
		float fork = 0.4 * smoothstep(-0.45, 1.0, fold + 0.36 * ripple);
		vec2 distance_to_vein = abs(fract(vec2(strand, strand - fork)) - 0.5);
		float vein = min(distance_to_vein.x, distance_to_vein.y * 1.65);
		float detail = 1.0 - smoothstep(0.007, 0.038, pixel);
		float vessels = (1.0 - smoothstep(0.012, 0.083 + pixel * 2.5, vein)) * detail;
		// A deeper red edge surrounds the amber core. The original swell
		// drives transmission without screen reads or transparent sorting.
		float depth = smoothstep(0.758, 0.92, UV.x + 0.016 * fold);
		float core = (1.0 - fresnel * fresnel) * (0.43 + 0.57 * depth);
		vec3 skin = mix(vein_tint.rgb, sac_tint.rgb, core);
		ALBEDO = mix(skin, vein_tint.rgb, vessels * 0.84);
		ROUGHNESS = 0.34 + 0.17 * vessels + 0.048 * ripple * detail;
		SPECULAR = 0.45;
		EMISSION = ALBEDO * (0.23 + 0.19 * core + hinge.w * 1.12);
	} else {
		// Short, worn growth lines run across each chitin plate.
		float grain = sin(dot(p, vec3(104.0, -32.0, 66.0)) + fold * 1.4);
		float wear = smoothstep(0.15, 1.0, grain) * (1.0 - smoothstep(0.006, 0.025, pixel));
		float pale = smoothstep(0.08, 0.65, UV.x + 0.032 * fold - 0.055 * wear);
		ALBEDO = mix(root_tint.rgb, tip_tint.rgb, pale);
		ROUGHNESS = 0.41 + 0.18 * pale + 0.09 * wear;
		SPECULAR = 0.32;
		float raised = smoothstep(0.40, 0.65, UV.x);
		EMISSION = alloy_carapace(0.115 + 0.22 * fresnel * fresnel, ALBEDO,
				ROUGHNESS, mat3(INV_VIEW_MATRIX), NORMAL, VIEW);
		EMISSION += ALBEDO * (0.26 * raised * hinge.w);
	}
	EMISSION += shell_rim(fresnel);
	alloy_trace(ALBEDO, EMISSION, SPECULAR);
}
