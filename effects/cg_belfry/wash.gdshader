shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform sampler2D wear : repeat_enable, filter_linear_mipmap;
uniform bool clearance = false;
uniform vec2 passage = vec2(0.0); // elapsed seconds, allowed transient strength
varying vec2 at;

void vertex() {
	at = VERTEX.xz;
}

void fragment() {
	float coarse = texture(wear, at * vec2(0.77, 1.45)).r;
	float wet = 1.0 - smoothstep(0.62, 0.94, length(at * vec2(0.71, 1.05)) + 0.24 * (coarse - 0.45));
	vec3 eye = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
	float line = at.x - 0.41 * at.y + clamp(eye.x, -0.62, 0.62) * 0.45;
	float trail = 0.0;
	if (passage.y > 0.0) {
		float t = passage.x;
		float ripple = cos(29.0 * at.y - 9.6 * t + 4.0 * coarse);
		line += 0.073 * passage.y * ripple;
		// Warm, oblique return crossing from the east, then out west.
		float d = at.x + 0.4 * at.y + 0.17 * coarse + 1.24 * t - 1.79;
		trail = (1.0 - smoothstep(0.09, 0.63, abs(d)))
			* smoothstep(0.22, 0.73, t) * passage.y;
	}
	float fine = texture(wear, at * vec2(1.1, 4.85) + 0.18 * coarse).r;
	float broken = smoothstep(0.24, 0.68, fine + 0.12 * coarse);
	float streak = 1.0 - smoothstep(0.064, 0.56, abs(line + 0.42 * (fine - 0.48)));
	vec3 tint = clearance ? vec3(0.063, 0.69, 0.385) : vec3(0.67, 0.109, 0.036);
	vec3 steel = vec3(0.055, 0.122, 0.152) * (1.06 - abs(eye.y));
	ALBEDO = steel + tint * streak * (0.35 + 0.62 * broken)
		+ vec3(0.83, 0.415, 0.15) * trail * broken;
	ALPHA = wet * (0.25 + 0.44 * broken);
}
