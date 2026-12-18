shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

// Opaque. COLOR.rgb is baked sRGB paint, COLOR.a is roughness (0 for a lamp).
uniform float signal_energy : hint_range(0.0, 2.0) = 0.83;
uniform float brushing : hint_range(0.0, 0.1) = 0.036;
uniform float enamel_lift : hint_range(0.0, 0.4) = 0.11;

void fragment() {
	float lamp = 1.0 - step(0.05, COLOR.a);
	float ivory = step(0.89, COLOR.r) * step(0.68, COLOR.b);
	float rim = 1.0 - max(dot(NORMAL, VIEW), 0.0);
	float polish = smoothstep(0.36, 0.74, rim);
	// Centimetre-space brush marks fade out before their pitch reaches a pixel.
	float grain = sin(UV.x * 3.17 + UV.y * 22.31) * sin(UV.y * 13.5 - UV.x * 2.6);
	vec2 pitch = fwidth(UV);
	float wear = brushing * grain * (1.0 - smoothstep(0.03, 0.11, max(pitch.x, pitch.y)));
	vec3 paint = OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2));
	ALBEDO = paint * (1.0 - lamp * 0.39);
	ROUGHNESS = mix(COLOR.a + wear, 0.2, lamp);
	METALLIC = (1.0 - lamp) * clamp(0.95 - COLOR.a, 0.17, 0.63);
	float bounce = 0.082 + 0.13 * polish + ivory * enamel_lift;
	EMISSION = paint * mix(bounce, signal_energy * (1.0 - 0.48 * rim), lamp);
}
