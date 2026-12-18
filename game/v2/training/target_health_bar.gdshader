shader_type spatial;
// D40-AIMREAD drill-target health bar: a fixed-pixel-size billboard bar drawn `offset_px` below its
// node (under the "训练靶" label). A 1x1 QuadMesh; `fill` (0..1) is set by training_xeno.gd.
render_mode unshaded, cull_disabled, shadows_disabled, skip_vertex_transform, fog_disabled;

uniform float fill : hint_range(0.0, 1.0) = 1.0;
uniform vec2 size_px = vec2(66.0, 8.0);
uniform float offset_px = 24.0;
uniform float border_px = 1.5;
uniform vec4 fill_color : source_color = vec4(1.0, 0.27, 0.18, 1.0);
uniform vec4 back_color : source_color = vec4(0.08, 0.06, 0.05, 0.85);
uniform vec4 border_color : source_color = vec4(0.02, 0.015, 0.01, 0.95);

void vertex() {
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0));
	vec2 px = VERTEX.xy * size_px - vec2(0.0, offset_px);
	clip.xy += px * 2.0 / VIEWPORT_SIZE * clip.w;
	POSITION = clip;
}

void fragment() {
	vec2 px = UV * size_px;
	bool edge = px.x < border_px || px.y < border_px || px.x > size_px.x - border_px || px.y > size_px.y - border_px;
	vec4 c = UV.x <= fill ? fill_color : back_color;
	if (edge) {
		c = border_color;
	}
	ALBEDO = c.rgb;
	ALPHA = c.a;
}
