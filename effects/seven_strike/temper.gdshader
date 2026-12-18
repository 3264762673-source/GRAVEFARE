shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, fog_disabled, shadows_disabled;

// Project in the tangent plane of the hit on this instance only. The wide
// depth taper accommodates contacts reported at the torso's centre.
uniform vec3 anchor;
uniform vec3 face;
uniform vec3 tangent;
uniform vec4 pulse; // normalised age, radius, weight, metal
uniform bool mask_only = false;

void fragment() {
	vec3 axis = mat3(VIEW_MATRIX) * face;
	vec3 edge = mat3(VIEW_MATRIX) * tangent;
	vec3 stamp = (VIEW_MATRIX * vec4(anchor, 1.0)).xyz;
	vec3 delta = VERTEX - stamp;
	float depth = dot(delta, axis);
	vec2 p = vec2(dot(delta, edge), dot(delta, cross(axis, edge))) / max(pulse.y, 0.01);
	float extent = 1.0 - smoothstep(0.22, 0.62 + pulse.w * 0.22, abs(depth));
	float shape = extent * smoothstep(-0.32, 0.32, dot(NORMAL, axis));
	float r2 = dot(p, p);
	// A visor or plate can sit in front of its damage proxy. At a grazing
	// angle retain a small patch on the nearest visible surface along the
	// ray, especially at reduced flash. Depth and facing reject the far side.
	vec2 sight = (VERTEX.xy * (stamp.z / min(VERTEX.z, -0.01)) - stamp.xy) / max(pulse.y, 0.01);
	float pad = 1.0 - smoothstep(0.024, 0.89, dot(sight, sight));
	float near_side = (1.0 - smoothstep(0.38, 0.88, abs(depth))) * smoothstep(-0.12, 0.30, dot(NORMAL, VIEW));
	float seat = pad * near_side * (0.66 + 0.14 * pulse.w);
	float heat = max((1.0 - smoothstep(0.01, 1.0, r2)) * shape, seat);
	float age = pulse.x;
	float seam = (1.0 - smoothstep(0.015, 0.085, abs(p.y + p.x * 0.25))) * (1.0 - smoothstep(0.04, 0.74, abs(p.x)));
	float gain = (0.38 + 0.44 * pulse.w) * heat * (0.52 + 0.48 * heat);
	gain += shape * (1.0 - smoothstep(0.0, 0.52, age)) * seam;
	// Let the nearest raised edges pick up a short highlight. Keep it on
	// the actual receiving surface and out of the centre of the reticle.
	float rim = 1.0 - abs(dot(NORMAL, VIEW));
	float turn = 0.5 + 0.5 * dot(NORMAL, edge);
	float shine = smoothstep(0.18, 0.79, rim + 0.30 * turn);
	float flare = (1.0 - smoothstep(0.025, 0.58, age)) * pulse.w;
	gain += flare * shine * heat * (0.33 + 0.49 * turn);
	vec3 fill = mix(vec3(0.81, 0.21, 0.07), vec3(1.0, 0.74, 0.41), pulse.w);
	ALBEDO = mask_only ? vec3(heat) : fill * gain * pulse.z;
	ALPHA = 1.0;
}
