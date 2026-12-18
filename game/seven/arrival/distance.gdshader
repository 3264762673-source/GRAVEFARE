shader_type canvas_item;
render_mode unshaded;

uniform sampler2D quay : source_color, filter_linear_mipmap, repeat_disable;
uniform float group_center : hint_range(0.0, 1.0) = 0.76;
uniform float stacked : hint_range(0.0, 1.0) = 0.0;
uniform float aspect : hint_range(0.2, 4.0) = 2.0;

void fragment() {
	vec2 coords = UV;
	float height = mix(1.0, 0.43, stacked);
	coords.y /= height;
	float crop = aspect / (height * 2.3333);
	coords.x = (coords.x - group_center) * min(1.0, crop) + mix(0.67, 0.49, stacked);
	coords.y = (coords.y - 0.5) / max(1.0, crop) + 0.5;
	vec3 harbour = texture(quay, coords, 1.4).rgb;
	float weight = mix(smoothstep(0.14, 0.87, UV.x), 0.85, stacked);
	weight *= smoothstep(0.0, 0.28, coords.y) * (1.0 - smoothstep(0.46, 0.98, UV.y / height));
	float grey = dot(harbour, vec3(0.2126, 0.7152, 0.0722));
	COLOR = vec4(mix(harbour, vec3(grey), 0.24), weight * 0.67);
}
