shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled, skip_vertex_transform;

// The existing posts and the wire canopy share one batch of light shafts.
// A view-space flank turns about true vertical. Depth test keeps the shafts
// behind the cart and walls. Fade fully before crossing the player's eyes.
uniform sampler2D billow : filter_linear_mipmap, repeat_enable;
varying float fade;
varying vec2 drift;
varying vec3 tint;

void vertex() {
	bool tall = UV.x > 2.0;
	UV.x -= tall ? 4.0 : 0.0;
	float width = tall ? 3.52 : 2.21;
	float lift = tall ? 5.56 : 2.63;
	vec3 source = VERTEX - vec3(width * UV.x, 0.0, 0.0);
	bool warm = tall && abs(source.x) > 5.9 && abs(source.x) < 6.1;
	tint = warm ? vec3(.88, .49, .23) : vec3(.48, .745, .85);
	vec3 eye = (MODELVIEW_MATRIX * vec4(source, 1.0)).xyz;
	vec3 axis = MODELVIEW_MATRIX[1].xyz;
	vec3 edge = cross(axis, vec3(0.0, 0.0, 1.0));
	float range_m = -(eye.z - axis.z * lift * UV.y);
	drift = UV * vec2(.53, .71) + source.xz * .111;
	eye.xy += edge.xy * width * UV.x * (0.61 - 0.39 * UV.y);
	float reach = smoothstep(1.4, 4.6, range_m);
	fade = reach * (1.0 - smoothstep(26.0, 51.0, range_m));
	if (tall) {
		fade *= .68 * smoothstep(4.0, 8.5, range_m);
	}
	VERTEX = fade > 0.001 ? eye : vec3(0.0, 0.0, -1.0);
}

void fragment() {
	float noise = texture(billow, drift + vec2(TIME * .012, 0.0)).r;
	float band = 1.0 - smoothstep(.0, .96, abs(UV.x));
	float beam = smoothstep(-.99, .54, UV.y) * (1.0 - smoothstep(.77, 1.0, UV.y));
	float lip = 1.0 - smoothstep(.0, .068, dot(vec2(UV.x, UV.y - .86), vec2(UV.x, UV.y - .86)));
	ALBEDO = tint;
	ALPHA = fade * band * (.42 * lip + .21 * beam * (.33 + .84 * noise));
}
