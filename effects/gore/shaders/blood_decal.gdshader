shader_type spatial;
// Surface-aligned blood splats and pools drawn from one MultiMesh (Compatibility has no Decal).
// INSTANCE_CUSTOM: r = atlas cell (0..7), g = brightness variation, b = reveal (0..1).
// Alpha scissor keeps pixel edges crisp and stays in the opaque pass (no sorting).
render_mode unshaded, cull_back, depth_draw_opaque;

uniform sampler2D atlas : source_color, filter_nearest_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec2 grid = vec2(4.0, 2.0);
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.5;

varying float v_cell;
varying float v_shade;
varying float v_reveal;

void vertex() {
	v_cell = INSTANCE_CUSTOM.r;
	v_shade = INSTANCE_CUSTOM.g;
	v_reveal = INSTANCE_CUSTOM.b;
}

void fragment() {
	float cell = floor(v_cell + 0.5);
	vec2 cell_xy = vec2(mod(cell, grid.x), floor(cell / grid.x));
	vec2 uv = (cell_xy + clamp(UV, vec2(0.004), vec2(0.996))) / grid;
	vec4 t = texture(atlas, uv);
	// Reveal grows the splat outward from its centre while it lands.
	float r = length(UV - vec2(0.5)) * 2.0;
	float visible = step(r, v_reveal * 1.5);
	ALBEDO = t.rgb * tint.rgb * v_shade;
	ALPHA = t.a * visible;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
}
