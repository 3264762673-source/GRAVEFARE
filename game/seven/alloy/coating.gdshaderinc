#include "res://game/seven/alloy/surface.gdshaderinc"

// Four finishes on the same opaque casting. Keep these inputs colour-managed,
// separate from masks stored as linear vertex attributes.
uniform vec4 alloy_paint : source_color = vec4(0.128, 0.298, 0.318, 1.0);
uniform vec4 alloy_steel : source_color = vec4(0.66, 0.698, 0.72, 1.0);
uniform vec4 alloy_copper : source_color = vec4(0.765, 0.465, 0.258, 1.0);
uniform vec4 alloy_oxide : source_color = vec4(0.158, 0.242, 0.226, 1.0);
uniform vec4 alloy_seal : source_color = vec4(0.088, 0.094, 0.102, 1.0);
uniform bool alloy_gray = false;
uniform float wear_gain : hint_range(0.0, 1.5) = 1.0;
uniform float finish_detail : hint_range(0.0, 1.0) = 1.0;
uniform float steel_roughness : hint_range(0.25, 0.40) = 0.31;
uniform float copper_roughness : hint_range(0.38, 0.55) = 0.442;

struct AlloyFinish {
	vec3 base;
	float metal;
	float rough;
	float chip;
};

// parts selects steel, copper and rubber, in that order. The remainder is
// enamel. A nick only exposes bare steel through enamel. The copper oxide
// is a separate deposited layer, so its surface behaves as a dielectric.
AlloyFinish alloy_finish(vec3 parts, vec3 marks, float grain) {
	float chip = alloy_wear(marks.r, marks.g * wear_gain);
	chip *= clamp(1.0 - parts.r - parts.g - parts.b, 0.0, 1.0);
	float steel = max(chip, parts.r);
	float oxide = smoothstep(0.5, 0.84, marks.b);
	vec3 gilding = mix(alloy_copper.rgb, alloy_oxide.rgb, oxide);
	vec3 pigment = mix(alloy_paint.rgb, alloy_steel.rgb, steel);
	pigment = mix(pigment, gilding, parts.g);
	pigment = mix(pigment, alloy_seal.rgb, parts.b);
	float rough = mix(0.52, steel_roughness, steel);
	rough = mix(rough, mix(copper_roughness, 0.784, oxide), parts.g);
	rough = mix(rough, 0.776, parts.b);
	rough += 0.046 * clamp(grain, -1.0, 1.0) * finish_detail;
	float metal = max(steel, (1.0 - oxide) * parts.g);
	vec3 grey = vec3(OUTPUT_IS_SRGB ? 0.42 : 0.147);
	return AlloyFinish(alloy_gray ? grey : pigment, metal, rough, chip);
}
