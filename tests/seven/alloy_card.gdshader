shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://game/seven/alloy/room.gdshaderinc"

uniform vec4 card_color : source_color = vec4(0.46, 0.46, 0.46, 1.0);
uniform float metal = 0.0;
uniform float rough = 0.71;
varying vec4 room_light;

void vertex() {
	room_light = alloy_sample((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	ALBEDO = card_color.rgb;
	METALLIC = metal;
	ROUGHNESS = rough;
	EMISSION = alloy_return(room_light, n, v, ALBEDO, METALLIC, ROUGHNESS);
	if (alloy_preview == 8) {
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		METALLIC = 0.0;
		ROUGHNESS = 1.0;
		EMISSION = vec3(room_light.w);
	}
}
