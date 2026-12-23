shader_type spatial;
render_mode cull_disabled;

uniform sampler2D wear : repeat_enable, filter_linear_mipmap;
uniform bool clearance = false;
varying vec3 rest;
varying float finish;

void vertex() {
	// Short pedestal for the abutment. The iron cage and its glazing
	// share the same stretch, including the original retaining bands.
	rest = VERTEX;
	finish = UV.y;
	float y = rest.y;
	VERTEX.y = min(y, 1.54) * 0.66 + clamp(y - 1.54, 0.0, 0.48) * 1.72
		+ max(y - 2.02, 0.0);
}

void fragment() {
	float grain = texture(wear, 2.6 * rest.xz + rest.y * vec2(1.2, 2.6)).r;
	float face = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float edge = pow(1.0 - face, 3.0);
	float y = rest.y - 1.78;
	float dy = abs(y - (clearance ? -0.119 : 0.119));
	vec3 tint = clearance ? vec3(0.065, 0.96, 0.435) : vec3(1.0, 0.092, 0.033);
	float lip = 1.0 - COLOR.a;
	vec3 alloy = mix(COLOR.rgb * (0.62 + 0.64 * grain), vec3(0.38, 0.245, 0.126), lip * grain);
	ALBEDO = alloy;
	METALLIC = 0.58;
	ROUGHNESS = 0.23 + 0.39 * grain;
	EMISSION = 0.29 * alloy + edge * vec3(0.077, 0.128, 0.17);
	// Keep a brass separator even at grazing angles. The inactive lens
	// reflects the nave, never a second lit aspect.
	if (abs(finish - 1.0) < 0.1) {
		float ring = 1.0 - smoothstep(0.014, 0.027, abs(y));
		float ribs = 0.5 + 0.5 * cos(156.0 * y);
		float live = (1.0 - ring) * (1.0 - smoothstep(0.096, 0.125, dy));
		float glass = (0.82 + 0.14 * grain + 0.085 * ribs) * (0.77 + 0.23 * face);
		float heart = 1.0 - smoothstep(0.018, 0.089, dy);
		ALBEDO = mix(vec3(0.032, 0.055, 0.066) + 0.09 * tint * live, vec3(0.3, 0.18, 0.085), ring);
		EMISSION = vec3(0.042, 0.074, 0.091) * (edge + 0.45)
			+ (tint * glass + vec3(0.135, 0.1, 0.035) * heart * face) * live;
		METALLIC = 0.09 + ring * 0.55;
		ROUGHNESS = 0.145 + 0.1 * ribs + 0.13 * ring;
	} else {
		EMISSION += tint * (1.0 - smoothstep(0.01, 0.21, dy)) * (0.11 + 0.11 * grain);
	}
}
