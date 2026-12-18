shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled, blend_mix;

uniform bool evade = false;
uniform float radius : hint_range(0.48, 1.2) = 0.66;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec4 cool : source_color = vec4(0.25, 0.76, 1.0, 1.0);
uniform vec4 hot : source_color = vec4(1.0, 0.37, 0.11, 1.0);
varying float bearing;

void vertex() {
	// Reuse the source torus but isolate its tube from the shared pulse.
	// Camera-relative cuts keep the chest clear from every azimuth.
	vec2 spoke = normalize(VERTEX.xz);
	vec3 eye = -MODELVIEW_MATRIX[3].xyz;
	vec2 flat_eye = vec2(dot(eye, MODELVIEW_MATRIX[0].xyz), dot(eye, MODELVIEW_MATRIX[2].xyz));
	bearing = dot(spoke, flat_eye / max(length(flat_eye), 0.001));
	float t = smoothstep(0.0, 1.0, progress);
	float flare = smoothstep(0.75, 0.96, progress);
	float orbit = radius * (1.09 - 0.17 * t + 0.08 * flare);
	vec3 axis = vec3(spoke.x, 0.0, spoke.y);
	vec3 tube = VERTEX - axis * 0.57;
	VERTEX = (axis * orbit + tube * (0.30 + 0.09 * flare)) / max(length(MODELVIEW_MATRIX[0].xyz), 0.01);
}

void fragment() {
	float t = smoothstep(0.0, 1.0, progress);
	float front = mix(0.14, 0.62, t);
	float aa = clamp(fwidth(bearing), 0.014, 0.07);
	float span = smoothstep(-0.49, -0.38, bearing) * (1.0 - smoothstep(front - aa, front + aa, bearing));
	float glint = smoothstep(front - 0.16, front - 0.024, bearing);
	float dash = 1.0 - smoothstep(0.036, 0.036 + aa, abs(bearing + 0.61));
	if (evade) {
		dash += 1.0 - smoothstep(0.028, 0.028 + aa, abs(bearing + 0.75));
	}
	vec3 tint = evade ? hot.rgb : cool.rgb;
	ALBEDO = mix(tint, vec3(1.0, 0.95, 0.84), glint * (0.26 + 0.52 * t));
	ALPHA = max(span * (0.51 + 0.15 * t + 0.28 * glint), dash * 0.72);
}
