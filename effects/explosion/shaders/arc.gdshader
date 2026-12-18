shader_type spatial;
// FX-03 electric arc: jagged crossed ribbon along local +Y. Displacement re-randomises every
// `rate` steps per second so the arc crackles. Unshaded, blue-white.
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;

uniform vec4 color_core : source_color = vec4(0.95, 0.98, 1.0, 1.0);
uniform vec4 color_edge : source_color = vec4(0.35, 0.65, 1.0, 1.0);
uniform float energy : hint_range(0.0, 8.0) = 3.5;
uniform float jag : hint_range(0.0, 1.0) = 0.12;
uniform float rate : hint_range(1.0, 60.0) = 24.0;
uniform float seed = 0.0;
uniform float width : hint_range(0.001, 0.2) = 0.03;
uniform float z_clip_scale : hint_range(0.05, 1.0) = 1.0;

float h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	float y = VERTEX.y;
	float step_t = floor(TIME * rate) + seed * 100.0;
	float seg = floor(y * 14.0 + 0.5);
	float env = sin(clamp(y, 0.0, 1.0) * 3.1416);
	vec2 off = vec2(h11(seg * 3.1 + step_t), h11(seg * 7.7 + step_t * 1.3)) - 0.5;
	// The node is scaled along Y only (arc length); x/z stay in metres.
	VERTEX.xz = VERTEX.xz * width * 2.0 + off * jag * env * 2.0;
	Z_CLIP_SCALE = z_clip_scale;
}

void fragment() {
	float x = abs(UV.x - 0.5) * 2.0;
	ALBEDO = mix(color_core.rgb, color_edge.rgb, step(0.45, x)) * energy;
}
