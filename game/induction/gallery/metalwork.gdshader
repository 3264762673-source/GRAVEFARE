shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D surface_texture : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D hammer_marks : repeat_enable, filter_linear_mipmap;
uniform vec3 inlay : source_color = vec3(1.0, 0.68, 0.24);
uniform float light_level : hint_range(0.0, 1.8) = 0.8;
varying vec2 stamped;

void vertex() {
	stamped = VERTEX.xy + vec2(0.61, 0.82) * VERTEX.z;
}

void fragment() {
	// Four flat material indices share one opaque pass per fixture.
	float copper = step(0.2, UV.x);
	float polished = step(0.4, UV.x);
	float strip = step(0.6, UV.x);
	float marks = texture(hammer_marks, stamped * 0.61).r;
	vec3 metal = mix(vec3(0.029, 0.037, 0.042), vec3(0.52, 0.206, 0.059), copper);
	metal = mix(metal, vec3(0.95, 0.61, 0.25), polished);
	vec3 grain = texture(surface_texture, stamped * 0.61).rgb;
	metal *= (0.6 + marks * 0.7) * (0.88 + 0.48 * grain);
	ALBEDO = mix(metal, inlay * 0.46, strip);
	METALLIC = mix(0.64, 0.08, strip);
	ROUGHNESS = 0.27 + 0.47 * marks - 0.12 * polished;
	EMISSION = mix(metal * (0.10 + 0.07 * polished), inlay * light_level, strip);
}
