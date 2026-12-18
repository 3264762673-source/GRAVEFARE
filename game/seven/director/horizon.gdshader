shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;

uniform sampler2D skyline : source_color, filter_linear_mipmap, repeat_disable;
uniform float haze : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	// A painted infinity plane. All parallax is from the walk and the physical camera.
	vec3 paint = texture(skyline, UV, haze).rgb;
	ALBEDO = paint;
}
