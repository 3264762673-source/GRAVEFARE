shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Opaque porcelain and glass. Keep the tiny lamps inside their copper
// seats and soften the image of the filament before it reaches the rim.
uniform float amber_gain : hint_range(0.0, 2.0, 0.01) = 1.26;
uniform float signal_gain : hint_range(0.0, 2.0, 0.01) = 1.38;

varying vec2 aperture;
varying float signal_lamp;
varying float pendant;

void vertex() {
	// Keep glass attached to each moving part. The collar and drops have
	// signed vertical coordinates. Buttons use the local ellipse instead.
	signal_lamp = step(1.5, UV.x);
	pendant = step(0.5, UV.x) - signal_lamp;
	aperture = mix(vec2(UV.y, 0.0), VERTEX.xy / vec2(0.116, 0.093), signal_lamp);
}

void fragment() {
	// Sample the projected width of each band, including the derivative
	// either side of its centre. Do not sharpen a subpixel edge at grazing.
	float radius = length(aperture);
	float pixel = length(fwidth(aperture));
	float blur = clamp(pixel * 0.57, 0.055, 0.68);
	float hot = 1.0 - smoothstep(0.22 + 0.13 * signal_lamp - blur,
			0.8 + 0.115 * signal_lamp + blur, radius);
	float veil = 1.0 - smoothstep(0.62 - blur, 1.05 + blur, radius);
	float edge = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float depth = smoothstep(0.0, 0.83, edge);
	float brilliance = (0.72 * hot + 0.28 * veil) * mix(0.42, 1.0, depth);
	brilliance *= 1.0 - 0.38 * smoothstep(0.74, 2.0, pixel);
	vec3 amber = mix(vec3(0.96, 0.382, 0.103), vec3(1.0, 0.716, 0.351), hot);
	vec3 cyan = mix(vec3(0.073, 0.618, 0.707), vec3(0.61, 0.966, 1.0), hot);
	vec3 glass = mix(amber, cyan, signal_lamp);
	vec3 seat = mix(vec3(0.234, 0.112, 0.056), vec3(0.056, 0.12, 0.14), signal_lamp);
	vec3 shine = vec3(0.067, 0.091, 0.115) * (1.0 - depth);
	ALBEDO = mix(seat, glass * 0.67, brilliance);
	METALLIC = mix(0.57, 0.155, veil);
	ROUGHNESS = 0.234 + 0.16 * min(1.0, pixel) + 0.079 * (1.0 - veil);
	EMISSION = glass * brilliance * mix(amber_gain + 0.08 * pendant, signal_gain, signal_lamp) + shine;
}
