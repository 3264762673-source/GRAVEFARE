shader_type spatial;
render_mode unshaded, blend_mix, cull_front, depth_test_disabled, depth_draw_never, fog_disabled;

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform float width : hint_range(0.6, 1.8) = 1.0;
uniform float contact_range : hint_range(1.0, 18.0) = 13.0;
uniform float spread : hint_range(.12, .8) = .55;
uniform vec4 feet;
uniform vec2 height;
uniform vec4 heels;
uniform vec2 heel_height;
uniform vec3 torso;
varying vec3 centre;

void vertex() {
	centre = MODEL_MATRIX[3].xyz;
}

float shade(vec2 v, float radius) {
	float value = max(0., 1. - dot(v, v) / (radius * radius));
	return value * value;
}

// Each fragment sees its own patch of the support. Toe-off leaves the
// front patch close to the floor whilst the back softens and lifts.
float contact(vec3 p, vec2 back, vec2 front, float low, float high) {
	vec2 stride = front - back;
	float at = clamp(dot(p.xz - back, stride) / max(.0001, dot(stride, stride)), 0., 1.);
	vec2 delta = p.xz - (back + at * stride);
	float gap = abs(mix(low, high, at) - p.y);
	float lift = smoothstep(.018, .31, gap);
	float pad = width * (.107 + .026 * at + .087 * lift);
	float core = shade(delta, pad);
	float edge = shade(delta, pad * 2.12);
	return (1. - lift) * mix(edge, core, .48 * (1. - lift));
}

void fragment() {
	float raw = textureLod(scene_depth, SCREEN_UV, 0.).r;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec3 ndc = vec3(SCREEN_UV, raw) * 2. - 1.;
	#else
		vec3 ndc = vec3(SCREEN_UV * 2. - 1., raw);
	#endif
	vec4 eye = INV_PROJECTION_MATRIX * vec4(ndc, 1.);
	vec3 surface = (INV_VIEW_MATRIX * vec4(eye.xyz / max(eye.w, .00001), 1.)).xyz;
	vec3 p = surface - centre;
	vec3 area = cross(dFdx(surface), dFdy(surface));
	// Reject vertical faces, sky and the walkable deck on another storey.
	float side = area.y * area.y / max(1.e-14, dot(area, area));
	if (abs(p.y) > .60 || side < .27 || dot(p.xz, p.xz) > 2.52) discard;
	float dist = length(CAMERA_POSITION_WORLD - centre);
	float near = 1. - smoothstep(contact_range * .72, contact_range, dist);
	vec2 base = (feet.xy + feet.zw + heels.xy + heels.zw) * (.25 * near);
	// Diffuse contact below the chest follows the lean. Preserve the
	// renderer's directional shadow rather than projecting a second sun.
	vec2 chest = mix(base, torso.xz * near, .64);
	float bounce = shade(p.xz - base, .67 * width);
	float soft = shade(p.xz - chest, .89 * width);
	float left = contact(p, heels.xy, feet.xy, heel_height.x, height.x);
	float right = contact(p, heels.zw, feet.zw, heel_height.y, height.y);
	float weight = (1. - smoothstep(.19, .59, abs(p.y))) * smoothstep(.29, .77, side);
	float penumbra = min(.55, .30 * bounce + soft * spread * .48);
	float occlusion = penumbra + (1. - penumbra) * .84 * max(left, right) * near;
	ALBEDO = vec3(.002, .004, .009);
	ALPHA = occlusion * weight * (1. - smoothstep(16., 23.8, dist));
}
