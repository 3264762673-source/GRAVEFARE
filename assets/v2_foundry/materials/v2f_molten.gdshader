shader_type spatial;
// Molten-iron channel for the M4 forge troughs: a crust texture (the hall iron plate) breaks into
// slow-flowing glowing cracks along the trough (+X in local UV). Small emissive area only: the
// channels are narrow; the room light comes from the omni lights the builder places beside them.
render_mode cull_back;

uniform sampler2D surface_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 crust_tint : source_color = vec4(0.18, 0.12, 0.1, 1.0);
uniform vec4 hot_color : source_color = vec4(1.0, 0.42, 0.08, 1.0);
uniform vec4 core_color : source_color = vec4(1.0, 0.85, 0.45, 1.0);
uniform float flow_speed = 0.06;
uniform float tile_m = 1.5;
uniform float glow_energy = 3.0;

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x), mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = world_pos.xz / tile_m;
	vec2 flow = uv + vec2(TIME * flow_speed, TIME * flow_speed * 0.4);
	float n = noise2d(flow * 2.0) * 0.6 + noise2d(flow * 5.3 + 7.1) * 0.4;
	float cracks = smoothstep(0.42, 0.62, n);
	float core = smoothstep(0.7, 0.86, n);
	vec3 crust = texture(surface_texture, uv).rgb * crust_tint.rgb * 2.0;
	vec3 glow = mix(hot_color.rgb, core_color.rgb, core);
	ALBEDO = mix(crust, glow, cracks);
	ROUGHNESS = mix(0.9, 0.5, cracks);
	EMISSION = glow * cracks * glow_energy * (0.85 + 0.15 * sin(TIME * 1.7 + n * 6.0));
}
