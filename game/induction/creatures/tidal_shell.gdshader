shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform sampler2D hide_map : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : filter_linear_mipmap;
uniform vec3 organ;
uniform float charge = 1.0;

void fragment() {
	vec3 skin = texture(hide_map, UV).rgb;
	vec4 packed_skin = texture(relief, UV);
	vec2 slope = (packed_skin.rg - .5) * 2.;
	ALBEDO = skin * vec3(1.07, 1.1, 1.13);
	NORMAL_MAP = vec3(packed_skin.rg, .5 + .5 * sqrt(max(.0, 1. - dot(slope,slope))));
	NORMAL_MAP_DEPTH = .84;
	METALLIC = 0.;
	ROUGHNESS = clamp(packed_skin.b - .09 * packed_skin.a, .23, .64);
	SPECULAR = .49;
	EMISSION = organ * packed_skin.a * charge;
}
