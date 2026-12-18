shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;

// A soft fold through a sheet in the glove skeleton's centimetre units.
// Keep the pinched corner on the fingertips while the free edge catches air.
uniform sampler2D crayon : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 page; // fold, flutter, warmth

void vertex() {
	float side = VERTEX.x;
	float distance_cm = min(side, 0.0);
	float tip = distance_cm / 12.0;
	float wave = (0.54 - UV.y) * page.y;
	float fold = 0.10 + page.x * 2.86;
	float curvature = (0.04 + wave * 0.44) * (1.0 - page.x);
	float angle = fold + tip * curvature;
	// Fold about a real crease. The half under the fingers always stays
	// flat. The leading edge of the open half lifts in the moving air.
	VERTEX.x += distance_cm * (cos(angle) - 1.0);
	VERTEX.z += distance_cm * sin(angle);
	float slope = (angle + tip * curvature) * (1.0 - smoothstep(-0.12, 0.12, side));
	NORMAL = normalize(vec3(-sin(slope), -page.y * tip * tip * 0.22, cos(slope)));
}

void fragment() {
	vec2 uv = UV;
	if (!FRONT_FACING) {
		uv.x = 1.0 - uv.x;
		NORMAL = -NORMAL;
	}
	vec3 wax = texture(crayon, uv).rgb;
	float valley = smoothstep(0.0, 0.029, abs(0.5 - uv.x));
	vec2 rim = min(uv, 1.0 - uv);
	float border = 1.0 - smoothstep(0.004, 0.023, min(rim.x, rim.y));
	vec3 paper = wax * (0.95 + 0.05 * valley) * mix(vec3(1.0), vec3(0.78, 0.54, 0.38), border);
	ALBEDO = paper * 0.72;
	ROUGHNESS = 0.83;
	EMISSION = paper * mix(vec3(0.37, 0.38, 0.46), vec3(0.59, 0.51, 0.43), page.z);
}
