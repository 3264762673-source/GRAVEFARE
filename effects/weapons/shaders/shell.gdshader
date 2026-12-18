shader_type spatial;
// FX-03 casing: flat faceted vertex colour with a fixed key light and a metal glint, unshaded so
// brass and red shells stay readable in dark rooms.
render_mode unshaded, cull_back, depth_draw_opaque;

uniform vec3 key_direction = vec3(-0.3, 0.85, 0.45);
uniform float shade_min : hint_range(0.0, 1.0) = 0.35;
uniform float glint : hint_range(0.0, 3.0) = 1.2;
uniform float brightness : hint_range(0.0, 3.0) = 0.9;

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 k = normalize((VIEW_MATRIX * vec4(key_direction, 0.0)).xyz);
	float facing = clamp(dot(n, k) * 0.5 + 0.5, 0.0, 1.0);
	float g = pow(clamp(dot(reflect(-k, n), normalize(VIEW)), 0.0, 1.0), 12.0) * glint;
	ALBEDO = COLOR.rgb * mix(shade_min, 1.0, facing) * brightness + vec3(1.0, 0.9, 0.7) * g * 0.6;
}
