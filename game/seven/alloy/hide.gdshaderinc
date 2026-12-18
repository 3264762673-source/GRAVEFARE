#include "res://game/seven/alloy/room.gdshaderinc"

varying vec4 shell_light;

// Replace part of the constant rim with light from the room. Wind-up,
// pressure and finisher cues are added separately at their original gains.
vec3 alloy_carapace(float idle, vec3 pigment, float rough, mat3 to_world, vec3 n, vec3 v) {
	if (alloy_region == 0) {
		return pigment * idle;
	}
	return pigment * (0.31 * idle) + alloy_shell(shell_light, to_world * n, to_world * v, pigment, rough);
}

// White silhouette and direct illumination passes share exactly the same
// transformed vertices as the live material, including the distal lag.
void alloy_trace(inout vec3 base, inout vec3 light, inout float spec) {
	if (alloy_preview == 8 || alloy_preview == 9) {
		base = vec3(0.0);
		light = vec3(alloy_preview == 8 ? shell_light.w : 1.0);
		spec = 0.0;
	}
}
