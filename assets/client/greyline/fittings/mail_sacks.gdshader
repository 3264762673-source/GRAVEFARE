shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Each bag carries its own cloth coordinates. Stitches and the carrier
// stripes follow the fold through the neck, the heel and each pressed side.
uniform sampler2D jute : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D pores : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D fibre : filter_linear_mipmap, repeat_enable;

varying vec2 cloth_uv;
varying vec2 panel;
varying vec3 denim;
varying vec3 band;
varying vec3 finish;

void vertex() {
	float grade = floor(UV.x);
	float lot = fract(grade * 0.4338 + 0.092);
	float roll = fract(grade * 0.7234);
	float u = (fract(UV.x) - 0.04) / 0.92;
	float across = UV.y;
	// The interior dark cloth and the waxed ties have separate lots.
	float canvas = step(1.5, grade);
	float cord = step(0.5, grade) - canvas;
	float heel = smoothstep(0.0, 0.164, min(u, 1.0 - u));
	float pinch = 1.0 - smoothstep(0.16, 0.432, abs(across - 0.5));
	float shade = 0.56 + 0.44 * heel;
	shade *= 0.67 + 0.33 * max(pinch, max(NORMAL.y, 0.0));
	denim = mix(vec3(0.386, 0.349, 0.24), vec3(0.577, 0.474, 0.342), lot);
	if (lot > 0.817) {
		denim = vec3(0.301, 0.351, 0.308);
	}
	band = roll > 0.36 ? vec3(0.07, 0.153, 0.155) : vec3(0.349, 0.136, 0.082);
	if (grade < 1.5) {
		denim = mix(vec3(0.198, 0.145, 0.092), vec3(0.677, 0.528, 0.346), cord);
		shade = 0.791 + 0.165 * NORMAL.y;
	}
	finish = vec3(canvas, shade, roll);
	panel = vec2(u, across);
	// An oblique cut holds grain density across both upright edges and
	// flattened tops. It remains registered as the silhouette simplifies.
	cloth_uv = vec2(VERTEX.x + 0.832 * VERTEX.z,
			VERTEX.y + 0.443 * VERTEX.x - 0.711 * VERTEX.z) * 1.69 + vec2(lot, roll);
}

void fragment() {
	vec3 cotton = texture(jute, cloth_uv).rgb;
	vec2 thread = texture(pores, cloth_uv).rg * 2.0 - 1.0;
	float lint = texture(fibre, cloth_uv).r - 0.598;
	float clarity = 1.0 - smoothstep(0.012, 0.073, length(fwidth(cloth_uv)));
	float u = panel.x;
	float v = panel.y - 0.5;
	// A double woven band identifies sacks assigned to the postal line.
	float line = 1.0 - smoothstep(0.019, 0.027, abs(u - 0.187));
	line += 1.0 - smoothstep(0.004, 0.012, abs(u - 0.141));
	float fray = clamp(0.79 + lint * 2.97 + thread.y * 0.68, 0.11, 0.98);
	float ink = clarity * finish.x * fray * (0.72 + finish.z * 0.28);
	vec3 tint = mix(denim, band, line * ink);
	// Faded cross grain, creased stitching and the narrow raised seam.
	float edge = abs(v + 0.019 * sin(u * 6.283 + 9.0 * finish.z) + 0.014 * thread.x);
	float seam = smoothstep(0.009, 0.025, edge) * (1.0 - smoothstep(0.025, 0.055, edge));
	float stitches = smoothstep(0.13, 0.18, abs(fract(u * 33.0) - 0.5));
	float piping = (1.0 - smoothstep(0.009, 0.023, edge)) * (0.128 + 0.256 * stitches);
	float fold = (1.0 - smoothstep(0.01, 0.238, min(u, 1.0 - u)));
	fold *= 0.107 * sin(16.0 * v + finish.z * 8.0 + 6.0 * u) + 0.074 * sin(27.0 * v - u * 5.0);
	tint *= 1.0 + clarity * finish.x * (piping - seam * 0.24 + fold);
	vec3 albedo = tint * cotton * finish.y * clamp(1.0 + lint * 2.8, 0.61, 1.21);
	float face = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	vec3 n = normalize(NORMAL + (TANGENT * thread.x + BINORMAL * thread.y) * clarity * 0.539);
	float sky = smoothstep(-0.26, 0.89, (mat3(INV_VIEW_MATRIX) * n).y);
	vec3 ambient = mix(vec3(0.181, 0.153, 0.138), vec3(0.196, 0.227, 0.251), sky);
	NORMAL = n;
	ALBEDO = albedo;
	ROUGHNESS = clamp(0.814 + lint * 0.725, 0.619, 0.984);
	SPECULAR = 0.173;
	EMISSION = albedo * (ambient + vec3(0.077) * (1.0 - face) * (1.0 - face));
}
