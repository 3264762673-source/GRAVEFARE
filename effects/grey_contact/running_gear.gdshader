shader_type spatial;
render_mode unshaded, blend_mix, cull_front, depth_test_disabled, depth_draw_never, fog_disabled;

// A single closed volume under the cart. Only the receiving surface
// already present in the depth buffer is darkened. The rail tops, sleepers
// and road receive different penumbras at their actual distances.
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform float contact_strength : hint_range(0., 1.) = .78;
uniform float chassis_strength : hint_range(0., .65) = .38;

varying vec3 origin;
varying vec3 lateral;
varying vec3 lengthwise;
varying float fade;

void vertex() {
	origin = MODEL_MATRIX[3].xyz;
	lateral = MODEL_MATRIX[0].xyz;
	lengthwise = MODEL_MATRIX[2].xyz;
	fade = 1. - smoothstep(15., 24., length(CAMERA_POSITION_WORLD - origin));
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
	vec3 delta = surface - origin;
	vec3 area = cross(dFdx(surface), dFdy(surface));
	float support = area.y * area.y / max(1.e-14, dot(area, area));
	if (delta.y > .013 || delta.y < -.31 || support < .41) discard;
	vec2 p = abs(vec2(dot(lateral, delta), dot(lengthwise, delta)));
	float h = max(0., -delta.y);
	float weight = smoothstep(.43, .86, support) * (1. - smoothstep(.235, .304, h));
	// Fold four equally spaced axles onto a single tread. A small blue
	// reflection remains between pairs even in deep station shade.
	float z = abs(abs(p.y - 1.6) - .8);
	float outside = max(.33 - p.x, p.x - 1.18);
	float width = .155 + h * 1.09;
	vec2 contact_delta = vec2(max(outside, 0.), z);
	float sole = max(0., 1. - dot(contact_delta, contact_delta) / (width * width));
	sole *= sole * (1. - h * 1.67);
	vec2 edge = max(p - vec2(1.10, 3.04), vec2(0.));
	float base = 1. - smoothstep(.0, .78, length(edge));
	float rad = 1. - smoothstep(.0, .78, z);
	float shade = chassis_strength * base * (.67 + .33 * rad);
	ALBEDO = vec3(.001, .002, .004);
	ALPHA = (shade + (1. - shade) * sole * contact_strength) * weight * fade;
}
