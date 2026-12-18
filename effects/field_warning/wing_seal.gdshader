shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_disabled, skip_vertex_transform, depth_draw_never;

// The inherited marker rotates. Keep its translation but draw both wings
// facing the lens. The outside height stays within 5.4–7.8% of the view,
// even during a fast approach or a change in camera FOV.
uniform vec4 bronze : source_color = vec4(0.93, 0.37, 0.075, 1.0);
uniform vec4 gold : source_color = vec4(1.0, 0.79, 0.32, 1.0);
uniform vec4 ivory : source_color = vec4(1.0, 0.96, 0.79, 1.0);
instance uniform vec2 seal_shift = vec2(0.0);
varying float beat;

void vertex() {
	vec3 anchor = MODELVIEW_MATRIX[3].xyz;
	float reach = max(-anchor.z, 0.01) / abs(PROJECTION_MATRIX[1][1]);
	float height = clamp(0.125, 0.054 * reach, 0.078 * reach);
	// Keep a small gap below the objective strip on a point-blank offer.
	anchor.y -= min(0.13, 0.095 * reach) * smoothstep(0.58, 0.78, anchor.y / reach);
	// A displacement in screen heights, confined to the original depth plane.
	anchor.xy += seal_shift * vec2(1.0, -1.0) * (2.0 * reach);
	vec2 local = (UV * 2.0 - 1.0) * vec2(1.4, -1.0);
	beat = 0.5 + 0.5 * sin(TIME * 6.2831853 * 2.2);
	VERTEX = anchor + vec3(local * height, 0.0);
}

// One side of a mirrored stamp. The upper and lower feathers converge
// on a hollow lozenge. A separate notch points down at the live target.
float stroke(vec2 point, vec2 from, vec2 to) {
	vec2 d = to - from;
	vec2 q = point - from;
	return length(q - d * clamp(dot(q, d) / dot(d, d), 0.0, 1.0));
}

void fragment() {
	vec2 p = (UV * 2.0 - 1.0) * vec2(1.4, 1.0);
	p.x = abs(p.x);
	float ring = abs(p.x + abs(p.y + 0.22) - 0.40) * 0.7071 - 0.096;
	float crest = stroke(p, vec2(0.59, -0.26), vec2(1.16, -0.51)) - 0.103;
	float quill = stroke(p, vec2(0.50, 0.11), vec2(0.91, -0.065)) - 0.071;
	float barb = stroke(p, vec2(0.0, 0.68), vec2(0.62, 0.35)) - 0.117;
	float edge = min(min(crest, quill), min(ring, barb));
	float aa = clamp(fwidth(p.y) * 0.53, 0.01, 0.09);
	float ink = 1.0 - smoothstep(-aa, aa, edge);
	float metal = smoothstep(-0.82, 0.38, 0.12 - p.y);
	vec3 color = mix(bronze.rgb, gold.rgb, metal);
	float glint = smoothstep(0.01, 0.088, -edge);
	color = mix(color, ivory.rgb, glint * (0.52 + 0.44 * beat));
	ALBEDO = mix(vec3(0.047, 0.019, 0.011), color, ink);
	ALPHA = 1.0 - smoothstep(0.09 - aa, 0.09 + aa, edge);
}
