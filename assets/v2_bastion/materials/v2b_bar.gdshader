shader_type spatial;
// World-space billboard bar for the M3 terminal (upload / durability): framed, unshaded, filled to
// `ratio`. With `ratio_tint` the fill blends low_color -> fill_color by the ratio (durability).
render_mode unshaded, cull_disabled, shadows_disabled;

uniform float ratio : hint_range(0.0, 1.0) = 1.0;
uniform vec4 fill_color : source_color = vec4(0.3, 1.0, 0.4, 1.0);
uniform vec4 low_color : source_color = vec4(1.0, 0.2, 0.1, 1.0);
uniform vec4 back_color : source_color = vec4(0.03, 0.04, 0.05, 0.8);
uniform vec4 frame_color : source_color = vec4(0.85, 0.88, 0.9, 1.0);
uniform bool ratio_tint = false;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec4 fill = ratio_tint ? mix(low_color, fill_color, smoothstep(0.15, 0.7, ratio)) : fill_color;
	vec4 col = UV.x <= ratio ? fill : back_color;
	bool frame = UV.x < 0.012 || UV.x > 0.988 || UV.y < 0.12 || UV.y > 0.88;
	col = frame ? frame_color : col;
	ALBEDO = col.rgb * (frame ? 1.0 : 1.6);
	ALPHA = col.a;
}
