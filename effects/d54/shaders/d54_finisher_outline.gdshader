shader_type spatial;
// D54-VFX finisher-ready outline (inverted hull drawn as GeometryInstance3D.material_overlay).
// Only enemies in the finisher_ready state get it; ordinary hits never touch the body material.
// A slow violet pulse, distinct from the white hit flash and the blue / red / yellow defence cues.
render_mode unshaded, cull_front, depth_draw_never, shadows_disabled, blend_mix;

uniform vec4 outline_color : source_color = vec4(0.72, 0.32, 1.0, 1.0);
uniform float width = 0.028;
uniform float pulse_hz = 2.2;
uniform float energy = 1.6;

void vertex() {
	VERTEX += normalize(NORMAL) * width;
}

void fragment() {
	float p = 0.5 + 0.5 * sin(TIME * 6.2831853 * pulse_hz);
	ALBEDO = outline_color.rgb * energy * (0.8 + 0.6 * p);
	ALPHA = outline_color.a * (0.55 + 0.45 * p);
}
