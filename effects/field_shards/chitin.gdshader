shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque;

// A single, opaque pass with a cool key and warm broken edges. U runs from
// dark undershell to the crest. V runs along the ridge, away from the crack.
uniform vec4 root_tint : source_color = vec4(0.11, 0.057, 0.085, 1.0);
uniform vec4 shell_tint : source_color = vec4(0.71, 0.32, 0.13, 1.0);
uniform vec4 fracture_tint : source_color = vec4(1.0, 0.72, 0.32, 1.0);
uniform float angular_scale : hint_range(0.1, 1.0) = 0.53;

varying vec3 sky_key;
varying float floor_fill;

void vertex() {
	// Round the light across the crest of each plate. Keep the silhouettes
	// and collision shapes intact. Both returns stay fixed in the station.
	vec3 bevel = VERTEX * inversesqrt(max(dot(VERTEX, VERTEX), 0.000001));
	NORMAL = normalize(mix(NORMAL, bevel, 0.46));
	sky_key = mat3(VIEW_MATRIX) * vec3(-0.42, 0.795, 0.438);
	floor_fill = max(-normalize(MODEL_NORMAL_MATRIX * NORMAL).y, 0.0);

	// A ballistic piece can pass the lens or rest under the player's feet.
	// Limit its apparent size in projection, then close it down completely
	// before it crosses the near plane. No alpha pass or depth read.
	float depth = max(-MODELVIEW_MATRIX[3].z, 0.0);
	float scale = min(1.0, depth * angular_scale / max(1.0, PROJECTION_MATRIX[1][1]));
	VERTEX *= scale * smoothstep(0.18, 0.69, depth);
}

void fragment() {
	vec3 light_dir = sky_key;
	float key = clamp(dot(NORMAL, light_dir), 0.0, 1.0);
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float grain = UV.y * 6.0 - 0.58 * UV.x;
	float band = 1.0 - smoothstep(0.012, 0.084, abs(fract(grain) - 0.5));
	float wear = band * (1.0 - smoothstep(0.08, 0.32, fwidth(grain)));
	float dye = smoothstep(0.09, 0.66, UV.x - 0.055 * wear);
	// A rolled seam around the crest. Fade the cut before it falls below a pixel.
	float span = fwidth(UV.x);
	float fold = UV.x + 0.014 * wear;
	float ridge = smoothstep(0.47, 0.63, fold) * (1.0 - smoothstep(0.63, 0.68, fold));
	float groove = smoothstep(0.36, 0.44, fold) * (1.0 - smoothstep(0.44, 0.56, fold));
	float detail = 1.0 - smoothstep(0.035, 0.16, span);
	float crust = smoothstep(0.7, 0.95, UV.x);
	float fissure = 1.0 - smoothstep(0.0, 0.11, UV.y);
	vec3 colour = mix(root_tint.rgb, shell_tint.rgb, dye);
	colour = mix(colour, fracture_tint.rgb, crust * 0.76);
	// A worn coat, a narrow cold glint and a broad reflection from below.
	float spec = clamp(dot(reflect(-VIEW, NORMAL), light_dir), 0.0, 1.0);
	float lobe = spec * spec;
	lobe *= lobe;
	float gloss = lobe * lobe * (0.23 + 0.58 * lobe * lobe);
	vec3 lit = colour * (0.32 + key * 0.72 + 0.10 * wear);
	lit += vec3(0.03, 0.064, 0.095) * (1.0 - key) * (1.0 - floor_fill);
	lit += vec3(0.139, 0.063, 0.026) * floor_fill * floor_fill;
	lit += vec3(0.84, 0.93, 1.0) * gloss * (0.66 + 0.34 * dye);
	lit += vec3(0.38, 0.62, 0.95) * rim * rim * (0.22 + 0.14 * crust);
	lit *= 1.0 - groove * detail * 0.38;
	lit += fracture_tint.rgb * (0.16 + key * 0.25) * ridge * detail;
	// Roll the strongest glints off together to keep the enamel hue.
	float peak = max(lit.r, max(lit.g, lit.b));
	lit /= 1.0 + max(peak - 0.86, 0.0);
	ALBEDO = mix(lit, fracture_tint.rgb, fissure * (0.45 + 0.40 * key));
}
