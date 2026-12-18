shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
#include "res://game/seven/alloy/hide.gdshaderinc"

uniform sampler2D pigment : source_color, filter_linear_mipmap, repeat_enable;
uniform float roughness : hint_range(0.1, 1.0) = 0.5527864;
uniform float nave_return : hint_range(0.0, 1.0) = 0.43;
uniform float mill_return : hint_range(0.0, 1.0) = 0.79;

void vertex() {
	shell_light = alloy_sample((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	float gain = alloy_region == 2 ? mill_return : nave_return;
	vec3 hide = texture(pigment, UV).rgb;
	ALBEDO = hide;
	ROUGHNESS = roughness;
	mat3 world = mat3(INV_VIEW_MATRIX);
	vec3 n = normalize(world * NORMAL);
	vec3 v = world * VIEW;
	// Dark mottling retains its contact value. The broader, stretched
	// membranes carry a cool reflection from the opposite wall.
	float facing = clamp(dot(n, v), 0.0, 1.0);
	float open = smoothstep(0.038, 0.49, max(hide.r, max(hide.g, hide.b)));
	float dome = smoothstep(-0.38, 0.78, n.y);
	float gloss = smoothstep(0.23, 0.96, reflect(-v, n).y);
	float rim = 1.0 - facing;
	vec3 diffuse = hide * (0.84 + 0.61 * dome) * (shell_light.rgb + vec3(0.067, 0.062, 0.04));
	vec3 sheen = vec3(0.108, 0.164, 0.217) * (gloss * 0.81 + rim * rim * 0.62);
	vec3 lamp = max(0.0, dot(n, alloy_direction())) * vec3(0.21, 0.25, 0.31) * shell_light.w * hide;
	EMISSION = (diffuse + lamp + sheen) * (0.16 + 0.84 * open) * gain;
	alloy_trace(ALBEDO, EMISSION, SPECULAR);
}
