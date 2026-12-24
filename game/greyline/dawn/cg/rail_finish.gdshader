shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D salt : repeat_enable, filter_linear_mipmap;
uniform float warmth = 0.0;
uniform float age = -1.0;
uniform vec2 point;
varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	vec2 p = local.xz;
	float edge = min(0.111 - abs(p.x), 0.124 - abs(p.y));
	float lip = 1.0 - smoothstep(0.001, 0.003, abs(edge - 0.008));
	float tide = texture(salt, p * 4.0).r;
	vec3 grain_color = texture(grain, p * 1.64 + vec2(0.24, 0.28)).rgb;
	vec3 tint = mix(vec3(0.42, 0.62, 0.73), vec3(0.96, 0.635, 0.34), warmth);
	float seam = smoothstep(0.002, 0.004, edge) * (1.0 - lip);
	vec3 metal = mix(vec3(0.574, 0.344, 0.189), tint, seam);
	float r = distance(p, point);
	float spread = max(0.0, age) * 0.307;
	float ring = 1.0 - smoothstep(0.0, 0.0025, abs(r - spread));
	float wet = step(0.005, local.y) * (1.0 - smoothstep(0.028, 0.056, r));
	float wave = ring * wet * step(0.0, age) * (1.0 - smoothstep(0.025, 0.158, age));
	ALBEDO = metal * (0.59 + grain_color * 0.64 + tide * 0.19) + vec3(0.17 * wave);
	ROUGHNESS = clamp(0.52 - 0.22 * tide - 0.15 * wet - 0.17 * wave, 0.17, 0.58);
	METALLIC = 0.63 - 0.15 * wet;
	SPECULAR = 0.54;
	EMISSION = tint * (0.045 + 0.064 * warmth) * seam;
}
