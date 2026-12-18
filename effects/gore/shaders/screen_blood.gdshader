shader_type canvas_item;
// Screen splash sprites: the atlas already holds blood colors; modulate carries tint and fade.
// Alpha is cut at 0.5 so the pixel shapes stay hard-edged; the fade dissolves the splash
// in its own texel blocks (pixel-art breakup instead of a smooth alpha fade).

uniform float dissolve_strength : hint_range(0.0, 1.0) = 1.0;

varying vec4 v_modulate;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	v_modulate = COLOR;
}

void fragment() {
	vec4 t = texture(TEXTURE, UV);
	float fade = v_modulate.a;
	vec2 texel = floor(UV * vec2(textureSize(TEXTURE, 0)));
	// Edge texels (darker, thinner) go first; clumps of 2x2 texels share a threshold.
	float n = hash(floor(texel / 2.0)) * 0.7 + hash(texel) * 0.3;
	float threshold = mix(0.0, n * 0.98 + 0.01, dissolve_strength);
	float keep = step(0.5, t.a) * step(threshold, fade);
	COLOR = vec4(t.rgb * v_modulate.rgb, keep);
}
