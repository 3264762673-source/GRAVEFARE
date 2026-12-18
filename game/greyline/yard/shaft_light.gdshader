shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled, skip_vertex_transform;

// A narrow cone between a real source and its pool. The visible chord turns
// around the beam, with a soft end when looking straight down its axis.
uniform sampler2D dust : filter_linear_mipmap, repeat_enable;
uniform bool on_concrete = false;
uniform vec3 fall = vec3(-5.8, -1.76, 0.83);
uniform vec2 radius = vec2(0.98, 1.39);
uniform vec4 glow : source_color = vec4(0.54, 0.82, 1.0, 0.125);
varying vec2 flow;
varying float fade;

void vertex() {
	if (on_concrete) {
		// Follow the YardPad material's 3 m grain without a screen read.
		// The quad lies on the slab. Its transverse slope follows the ray.
		flow = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz / 3.0;
		UV = vec2(0.5 - VERTEX.x / 10.7, VERTEX.z);
		VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		fade = 1.0 - smoothstep(13.0, 21.0, -MODELVIEW_MATRIX[3].z);
	} else {
		vec3 origin = MODELVIEW_MATRIX[3].xyz;
		vec3 ray = mat3(MODELVIEW_MATRIX) * fall;
		float breadth = length(ray.xy);
		vec2 edge = vec2(-ray.y, ray.x) / max(breadth, 0.001);
		vec3 p = origin + ray * UV.x;
		p.xy += edge * (2.0 * UV.y - 1.0) * mix(radius.x, radius.y, UV.x);
		float scale = breadth / max(length(ray), 0.001);
		fade = smoothstep(0.10, 0.58, scale);
		fade *= 1.0 - smoothstep(16.0, 24.0, -origin.z);
		flow = UV * vec2(0.51, 0.78) + MODEL_MATRIX[3].xz * 0.39;
		VERTEX = p;
	}
}

void fragment() {
	ALBEDO = glow.rgb;
	if (on_concrete) {
		float stone = texture(dust, flow).r;
		float width = mix(1.48, 2.53, UV.x);
		float side = abs(UV.y - (UV.x - 0.5) * 1.68) / width;
		float trace = 1.0 - smoothstep(0.51, 1.0, side + (stone - 0.5) * 0.15);
		trace *= smoothstep(0.0, 0.16, UV.x) * (1.0 - smoothstep(0.47, 0.97, UV.x));
		ALPHA = glow.a * fade * trace * (0.38 + 0.91 * stone) * smoothstep(0.6, 1.7, -VERTEX.z);
	} else {
		float flank = 1.0 - smoothstep(0.02, 0.49, abs(UV.y - 0.5));
		float reach = smoothstep(0.0, 0.06, UV.x) * (1.0 - smoothstep(0.13, 1.0, UV.x));
		float grain = texture(dust, flow + vec2(TIME * 0.007, TIME * -0.013)).r;
		ALPHA = glow.a * fade * flank * reach * (0.52 + 0.78 * grain) * smoothstep(1.3, 3.8, -VERTEX.z);
	}
}
