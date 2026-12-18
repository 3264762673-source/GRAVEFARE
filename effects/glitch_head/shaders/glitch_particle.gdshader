shader_type spatial;
// Billboard particles for GlitchShards: solid pixel squares or mojibake glyphs from the atlas.
// Glyph cell comes from the particle animation offset (INSTANCE_CUSTOM.z, CPUParticles3D
// anim_offset), colour and fade from the particle colour.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_opaque, shadows_disabled, fog_disabled;

uniform sampler2D atlas : filter_linear_mipmap, repeat_disable;
uniform bool use_glyph = false;
uniform float atlas_cols = 16.0;
uniform float atlas_rows = 10.0;
uniform float brightness : hint_range(0.5, 4.0) = 1.6;

varying vec4 v_color;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	v_color = COLOR;
	if (use_glyph) {
		float total = atlas_cols * atlas_rows;
		float frame = clamp(floor(INSTANCE_CUSTOM.z * total), 1.0, total - 1.0);
		vec2 cell = vec2(mod(frame, atlas_cols), floor(frame / atlas_cols));
		UV = (cell + UV) / vec2(atlas_cols, atlas_rows);
	}
}

void fragment() {
	if (use_glyph) {
		vec2 t = texture(atlas, UV).rg;
		ALBEDO = v_color.rgb * (t.x * brightness + t.y * 0.7);
		ALPHA = clamp(max(t.x, t.y * 0.7), 0.0, 1.0) * v_color.a;
	} else {
		ALBEDO = v_color.rgb * brightness;
		ALPHA = v_color.a;
	}
}
