shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;

uniform sampler2D skyline : source_color, filter_linear_mipmap, repeat_disable;
uniform float haze : hint_range(0.0, 1.0) = 0.0;
uniform float overscan = 1.0;

void fragment() {
	// The helmet can roll past the original plate. Ease into the margins
	// while keeping the central skyline fixed against the bridge.
	vec2 uv = UV;
	if (overscan > 1.0) {
		vec2 d = (UV - 0.5) * overscan;
		vec2 outside = max(abs(d) - 0.29, vec2(0.0));
		uv = 0.5 + d - sign(d) * outside * outside / (outside + 0.21);
	}
	ALBEDO = texture(skyline, uv, haze).rgb;
}
