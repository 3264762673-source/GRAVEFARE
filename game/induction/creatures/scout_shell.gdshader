shader_type spatial;
render_mode cull_back, specular_schlick_ggx;

#include "res://game/seven/alloy/hide.gdshaderinc"
#include "res://game/induction/creatures/shell_hinge.gdshaderinc"

// The OBJ carries a continuous pigment mask across the ridges of each plate.
uniform vec4 joint : source_color = vec4(0.20, 0.065, 0.045, 1.0);
uniform vec4 shell : source_color = vec4(0.72, 0.39, 0.18, 1.0);
// Avoid the helper-local `edge` name in the shared room projection. Metal
// otherwise binds the helper's smoothstep argument to this vec4 uniform.
uniform vec4 edge_tint : source_color = vec4(1.0, 0.92, 0.69, 1.0);
uniform float glow : hint_range(0.0, 0.5) = 0.12;
uniform float growth_bands : hint_range(2.0, 10.0, 1.0) = 5.0;

void vertex() {
	// The base of each tooth stays tucked into the shoulder socket.
	float reach = 1.0 - UV.y;
	hinge_plate(VERTEX, NORMAL, vec3(0.12, 0.02, -0.03), smoothstep(0.0, 0.83, reach));
	shell_light = alloy_sample((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	float pigment = clamp(UV.x, 0.0, 1.0);
	vec3 base = mix(joint.rgb, shell.rgb, smoothstep(0.15, 0.66, pigment));
	base = mix(base, edge_tint.rgb, smoothstep(0.59, 0.98, pigment));
	// The second UV coordinate follows each growing tooth. Suppress the
	// narrow ridges before their spacing drops below four screen pixels.
	float growth = UV.y * growth_bands + pigment * 0.72;
	float detail = (1.0 - smoothstep(0.10, 0.25, fwidth(growth))) * smoothstep(0.12, 0.42, pigment);
	float arc = abs(fract(growth) - 0.5);
	float groove = (1.0 - smoothstep(0.01, 0.13, arc)) * detail;
	float lip = (1.0 - smoothstep(0.0, 0.12, abs(arc - 0.17))) * detail;
	base = mix(base, joint.rgb, 0.36 * groove);
	base = mix(base, edge_tint.rgb, 0.12 * lip);
	float grazing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = base;
	ROUGHNESS = mix(0.30, 0.63, pigment) + 0.16 * groove - 0.11 * lip;
	// Warmth travels from the joint into the pale tips as the pose loads.
	float rim = smoothstep(0.45, 0.90, pigment);
	float tide = hinge.w * smoothstep(0.0, 0.38, hinge.w + UV.y - 0.7);
	EMISSION = alloy_carapace(glow + 0.19 * grazing * grazing, base,
			ROUGHNESS, mat3(INV_VIEW_MATRIX), NORMAL, VIEW);
	EMISSION += base * (0.34 * tide * rim);
	EMISSION += shell_rim(grazing);
	alloy_trace(ALBEDO, EMISSION, SPECULAR);
}
