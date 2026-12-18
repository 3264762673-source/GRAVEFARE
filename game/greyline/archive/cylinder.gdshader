shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// The sleeve is stamped with 47 channels. Etching softens with distance so
// a moving first-person camera never samples an unresolved line pattern.
varying vec3 point;

void vertex() {
	point = VERTEX;
}

void fragment() {
	float turns = UV.x * 47.0;
	float tooth = floor(turns);
	float u = abs(fract(turns) - 0.5);
	float y = abs(point.y);
	float edge = clamp(fwidth(turns), 0.025, 0.28);
	float close = 1.0 - smoothstep(0.24, 1.0, fwidth(turns));
	float width = 0.04 + 0.14 * abs(sin(tooth * 1.273 + sin(tooth * 0.51)));
	float reed = (1.0 - smoothstep(0.235 - edge, 0.235 + edge, u)) * (1.0 - smoothstep(width, width + 0.009, y));
	float border = smoothstep(0.216, 0.220, y);
	float rib = 0.5 + 0.5 * cos(252.0 * point.y);
	float grain = 0.5 + 0.5 * sin(77.0 * point.y + sin(28.0 * point.x));
	vec3 enamel = mix(vec3(0.047, 0.072, 0.081), vec3(0.135, 0.165, 0.165), grain);
	vec3 brass = vec3(0.61, 0.306, 0.096) * (0.82 + 0.18 * rib);
	float plated = max(border, reed * close);
	ALBEDO = mix(enamel, brass, plated);
	METALLIC = mix(0.22, 0.78, plated);
	ROUGHNESS = mix(0.38, 0.30, plated) + 0.13 * grain;
	EMISSION = vec3(1.0, 0.49, 0.125) * (0.10 + reed * close * 1.24) * (1.0 - border);
}
