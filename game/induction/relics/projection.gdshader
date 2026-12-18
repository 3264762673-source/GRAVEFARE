shader_type spatial;
render_mode unshaded;

// Opaque projected glass keeps small silhouettes legible against a dark
// aisle. The world-space bands and sky reflection survive a batch change.
uniform float body_gain : hint_range(0.5, 1.3, 0.01) = 1.0;

varying float altitude;
varying vec3 enamel;
varying vec2 panel;

void vertex() {
	altitude = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	float cut = step(7.5, UV.x) * step(UV.x, 10.5);
	// Three fractional bits locate each corner. Imported UVs remain
	// untouched and already describe the plate in local coordinates.
	float index = fract(UV.x) * 8.0;
	float row = floor(index * 0.5);
	vec2 corner = vec2(index - row * 2.0, row);
	panel = mix(UV * vec2(2.12, 4.4) + vec2(0.06, 0.55), corner, cut);
	float tone = mix(0.52, UV.y, cut);
	enamel = vec3(tone, cut * step(8.5, UV.x), step(0.9, tone));
}

// Remove the inner bevel entirely once a panel is under 6.4 pixels.
float etch(vec2 plate) {
	vec2 width = max(fwidth(plate), vec2(0.0001));
	vec2 gap = (0.5 - abs(fract(plate) - 0.5)) / width;
	float d = min(gap.x, gap.y);
	float exposure = 1.0 - smoothstep(0.046, 0.157, max(width.x, width.y));
	float groove = 1.0 - smoothstep(0.20, 1.15, abs(d - 1.30));
	float lip = 1.0 - smoothstep(0.18, 1.13, abs(d - 2.27));
	return exposure * (0.29 * lip - 0.31 * groove);
}

void fragment() {
	vec3 outward = mat3(INV_VIEW_MATRIX) * NORMAL;
	vec3 sky = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
	float rim = 1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0);
	float height = smoothstep(-0.82, 0.93, outward.y);
	float wash = clamp(0.5 + dot(outward, vec3(-0.31, 0.21, 0.35)), 0.0, 1.0);
	vec3 face = mix(vec3(0.034, 0.099, 0.152), vec3(0.145, 0.52, 0.57),
			height * 0.55 + wash * 0.45);
	face *= body_gain * (0.61 + 0.82 * enamel.x);
	float arch = abs(sky.y + sky.z * 0.17 - 0.52);
	float glint = 1.0 - smoothstep(0.014, 0.24, arch);
	float pitch = max(fwidth(altitude), 0.0001);
	float slice = abs(fract(altitude * 34.0) - 0.5);
	float grating = (1.0 - smoothstep(0.05, 0.22, slice)) * (1.0 - smoothstep(0.004, 0.016, pitch));
	float line = abs(fract(altitude * 0.86 - TIME * 0.43) - 0.5);
	float sweep = 1.0 - smoothstep(0.005, 0.031 + min(pitch, 0.04), line);
	float ridge = enamel.y * (0.29 + 0.28 * wash + 0.21 * glint);
	vec3 edge = vec3(0.49, 0.86, 0.89) * (ridge + rim * rim * 0.32);
	vec3 reflection = vec3(0.27, 0.247, 0.156) * glint * (0.52 + enamel.x);
	vec3 signal = vec3(0.27, 0.78, 0.95) * (0.47 * enamel.z + sweep * 0.33 + 0.1 * grating);
	float bevel = etch(panel) * (1.0 - enamel.y);
	ALBEDO = (face + reflection) * (1.0 + bevel) + edge + signal;
}
