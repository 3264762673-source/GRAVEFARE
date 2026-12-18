shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

uniform sampler2D source_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D skin_mask : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D mouth_mask : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform vec3 skin_color = vec3(1.0);
uniform vec3 skin_reference = vec3(1.0);
uniform vec3 hair_color = vec3(1.0);
uniform vec3 hair_reference = vec3(1.0);
uniform float mouth_strength : hint_range(0.0, 1.0) = 0.0;

vec3 linear_rgb(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
vec3 srgb(vec3 c) {
	return mix(c * 12.92, 1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

void fragment() {
	vec3 source = texture(source_texture, UV).rgb;
	vec3 skin_gain = OUTPUT_IS_SRGB ? skin_color / max(skin_reference, vec3(0.000001))
		: linear_rgb(skin_color) / max(linear_rgb(skin_reference), vec3(0.000001));
	vec3 encoded = OUTPUT_IS_SRGB ? source : srgb(source);
	encoded = clamp(encoded * hair_color / max(hair_reference, vec3(0.000001)), vec3(0.0), vec3(1.0));
	vec3 color = OUTPUT_IS_SRGB ? encoded : linear_rgb(encoded);
	color = mix(color, color * skin_gain, texture(skin_mask, UV).r);
	ALBEDO = color * (1.0 - texture(mouth_mask, UV).r * mouth_strength * 0.4914);
	ROUGHNESS = 0.8;
}
