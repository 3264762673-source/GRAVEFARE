shader_type spatial;
render_mode blend_add, depth_draw_never, unshaded, fog_disabled;

// Small additive scatter in the damp air in front of the lamp. The opaque
// optical housing still tests depth, and the keeper can occlude the beam.
uniform float brightness : hint_range(0.0, 1.0) = 0.38;

void fragment() {
	vec2 p = UV - vec2(0.5);
	float d = length(p);
	float radial = max(1.0 - d * 2.0, 0.0);
	float film = radial * radial * (0.35 + 0.34 * radial);
	float glint = max(1.0 - abs(p.y) * 59.0, 0.0) * radial * radial;
	vec3 glow = vec3(1.0, 0.43, 0.075);
	ALBEDO = OUTPUT_IS_SRGB ? glow : pow(glow, vec3(2.2));
	ALPHA = (film + 0.29 * glint) * brightness;
}
