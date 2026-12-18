shader_type spatial;
// D54-VFX surface blood residue (GoreDecals MultiMesh; the Compatibility renderer has no Decal).
// INSTANCE_CUSTOM: r = atlas cell (0..7), g = brightness, b = reveal (0..1), a = birth time on the
// GoreDecals clock. Unshaded (a lit variant compiles per light combination in gl_compatibility and
// stalled first frames); the wet highlights are painted into the PNG atlas, `wet_boost` lifts them.
// Alpha scissor keeps it in the opaque pass. After `lifetime` seconds the stain erodes away.
render_mode unshaded, cull_back, depth_draw_opaque, shadows_disabled;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec2 grid = vec2(4.0, 2.0);
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.35;
// Overall darkening so the stain sits in the dim hall, and a lift for the painted highlights.
uniform float shade = 0.72;
uniform float wet_boost = 1.35;
uniform float now = 0.0;
uniform float lifetime = 40.0;
uniform float fade_seconds = 4.0;

varying float v_cell;
varying float v_shade;
varying float v_reveal;
varying float v_birth;

void vertex() {
	v_cell = INSTANCE_CUSTOM.r;
	v_shade = INSTANCE_CUSTOM.g;
	v_reveal = INSTANCE_CUSTOM.b;
	v_birth = INSTANCE_CUSTOM.a;
}

void fragment() {
	float cell = floor(v_cell + 0.5);
	vec2 cell_xy = vec2(mod(cell, grid.x), floor(cell / grid.x));
	vec2 uv = (cell_xy + clamp(UV, vec2(0.004), vec2(0.996))) / grid;
	vec4 t = texture(atlas, uv);
	float r = length(UV - vec2(0.5)) * 2.0;
	float shown = step(r, v_reveal * 1.5);
	float age = now - v_birth;
	float life = 1.0 - smoothstep(lifetime - fade_seconds, lifetime, age);
	float luma = dot(t.rgb, vec3(0.299, 0.587, 0.114));
	float hi = smoothstep(0.35, 0.75, luma);
	ALBEDO = t.rgb * tint.rgb * v_shade * mix(shade, wet_boost, hi);
	ALPHA = t.a * shown * life;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
}
