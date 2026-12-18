shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform float gain = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float lobe = 1.0 - smoothstep(0.05, 1.0, dot(p, p));
	ALBEDO = vec3(1.0, 0.57, 0.245) * (lobe * lobe * gain);
	ALPHA = 1.0;
}
