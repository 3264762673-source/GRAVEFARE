shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Opaque enamel over each segment. One material follows the physical car.
uniform float fraction : hint_range(0.0, 1.0) = 1.0;
varying vec3 glass;
varying float glow;

void vertex() {
	float level_lit = smoothstep(0.0, 0.87, 10.0 * fraction - UV.x);
	float resting = 1.0 - smoothstep(0.0, 0.045, min(fraction, 1.0 - fraction));
	vec3 colour = mix(vec3(1.0, 0.384, 0.073), vec3(0.24, 0.84, 0.95), resting);
	float edge = clamp(UV.y, 0.0, 1.0);
	float held = max(level_lit, resting * (1.0 - step(0.5, UV.x)));
	glow = held * edge * 0.84;
	glass = mix(vec3(0.04, 0.072, 0.085), colour, 0.04 + 0.94 * held) * edge;
}

void fragment() {
	ALBEDO = glass;
	ROUGHNESS = 0.26;
	METALLIC = 0.21;
	EMISSION = glass * glow;
}
