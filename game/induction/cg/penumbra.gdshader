shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never;

uniform float density : hint_range(0.0, 1.0) = 0.68;

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	ALBEDO = vec3(0.017, 0.019, 0.026);
	ALPHA = density * (1.0 - smoothstep(0.17, 1.0, r));
}
