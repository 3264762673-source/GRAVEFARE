shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://game/seven/alloy/coating.gdshaderinc"
#include "res://game/seven/alloy/room.gdshaderinc"

uniform sampler2D glove_base : source_color, filter_linear_mipmap, repeat_disable;
// The relay rig carries its own paint and roughness in the vertex colours.
// The title prepares the vertex colour variant before the first lift.
uniform bool vertex_paint = false;
uniform float brushing : hint_range(0.0, 0.1) = 0.036;
varying vec4 room_light;

void vertex() {
	Z_CLIP_SCALE = vertex_paint ? 1.0 : 0.6;
	room_light = alloy_sample((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	float seam;
	float edge;
	float rub;
	float ao;
	vec3 pigment;
	AlloyFinish finish;
	if (vertex_paint) {
		// Only the two smoothest bands belong to bare metal. Keep the
		// rubber folds dull and filter brush marks below one pixel.
		pigment = OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2));
		float grain = sin(UV.x * 3.17 + UV.y * 22.31) * sin(UV.y * 13.5 - UV.x * 2.6);
		vec2 pitch = fwidth(UV);
		float wear = brushing * grain * (1.0 - smoothstep(0.03, 0.11, max(pitch.x, pitch.y)));
		finish.rough = clamp(COLOR.a + wear, 0.28, 0.90);
		finish.metal = 1.0 - smoothstep(0.34, 0.40, COLOR.a);
		finish.chip = 0.0;
		seam = smoothstep(0.63, 0.8, COLOR.a);
		ao = 1.0 - 0.34 * seam;
		edge = finish.metal;
		rub = 0.0;
	} else {
		// The original glove atlas has separate dyed and charcoal panels.
		// Its pale nicks and dark accordion folds follow the skinned UVs.
		vec3 atlas = texture(glove_base, UV).rgb;
		vec3 ink = OUTPUT_IS_SRGB ? atlas : pow(max(atlas, vec3(0.0)), vec3(0.45455));
		float value = max(ink.r, max(ink.g, ink.b));
		float panel = smoothstep(0.036, 0.136, ink.r - max(ink.g, ink.b));
		seam = 1.0 - smoothstep(0.070, 0.183, value);
		edge = smoothstep(0.228, 0.418, value);
		rub = smoothstep(0.256, 0.389, min(ink.g, ink.b));
		ao = 0.62 + 0.38 * smoothstep(0.03, 0.285, value);
		float grain = (ink.g - 0.195) * 3.2;
		finish = alloy_finish(vec3(0.0, 0.0, seam), vec3(edge, rub, 0.0), grain);
		vec3 charcoal = mix(alloy_seal.rgb, alloy_steel.rgb, 0.202);
		vec3 dye = mix(charcoal, finish.base, max(seam, max(panel, finish.chip)));
		pigment = dye * (0.73 + 0.73 * value);
	}
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	ALBEDO = pigment * ao;
	ROUGHNESS = finish.rough;
	METALLIC = finish.metal;
	SPECULAR = mix(0.42, 0.19, seam);
	AO = ao;
	EMISSION = alloy_return(room_light, n, v, pigment, finish.metal, finish.rough) * ao;
	if (alloy_preview != 0) {
		float mask = alloy_debug(alloy_preview, finish.chip, 0.0, 0.0, finish.metal, finish.rough);
		if (alloy_preview == 6) { mask = edge; }
		if (alloy_preview == 7) { mask = rub; }
		if (alloy_preview == 8) { mask = room_light.w; }
		if (alloy_preview == 9) { mask = ao; }
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		METALLIC = 0.0;
		ROUGHNESS = 1.0;
		EMISSION = vec3(mask);
	}
}
