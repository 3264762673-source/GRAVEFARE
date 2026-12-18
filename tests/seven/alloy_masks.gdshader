shader_type canvas_item;
render_mode unshaded;
#include "res://game/seven/alloy/surface.gdshaderinc"

uniform float progress = 0.50;
uniform float strength = 1.0;

void fragment() {
	// The RGB channels independently sample wear, fill and masked energy.
	float slot = step(0.5, UV.y);
	float chip = alloy_wear(UV.x, strength);
	float front = alloy_fill(UV.x, progress);
	vec3 glow = alloy_slot(slot, UV.x, progress, vec3(1.0), 1.0);
	float inspected = alloy_debug(1, chip, slot, front * slot, 0.0, 0.0);
	COLOR = vec4(inspected, front, glow.b, 1.0);
}
