shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

uniform vec4 iris : source_color = vec4(0.43, 0.9, 1.0, 1.0);
uniform vec4 gilt : source_color = vec4(0.894, 0.851, 0.749, 1.0);
uniform vec4 bronze : source_color = vec4(0.286, 0.251, 0.314, 1.0);
uniform vec4 steel : source_color = vec4(0.090, 0.275, 0.286, 1.0);
uniform float signal_energy : hint_range(0.0, 3.0) = 1.24;

void fragment() {
	float metal = step(0.22, UV.x);
	float rim = step(0.5, UV.x);
	float glass = step(0.84, UV.x);
	vec3 pigment = mix(mix(steel.rgb, bronze.rgb, metal), gilt.rgb, rim);
	float edge = 1.0 - max(dot(NORMAL, VIEW), 0.0);
	ALBEDO = mix(pigment, iris.rgb, glass);
	ROUGHNESS = mix(0.51, 0.28, rim);
	METALLIC = mix(0.36, 0.05, glass);
	EMISSION = mix(pigment * (0.055 + 0.11 * edge * edge), iris.rgb * signal_energy * (1.0 - 0.47 * edge), glass);
}
