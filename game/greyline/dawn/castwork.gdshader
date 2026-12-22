shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/scale.gdshaderinc"

// Each beam carries its own enamel, oxide, copper or glass finish. Keep
// the worn lip proportional to the actual casting, down to one pixel.
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
varying vec2 face;
varying vec2 sample_at;
varying vec4 finish;
varying float age;

void vertex() {
	finish = INSTANCE_CUSTOM;
	age = fract(0.38197 * float(INSTANCE_ID));
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	face = abs(NORMAL.y) > 0.5 ? size.xz : (abs(NORMAL.x) > 0.5 ? size.zy : size.xy);
	sample_at = UV * face * 0.61 + vec2(age, 0.121 * age);
}

void fragment() {
	float tooth = texture(grain, sample_at).r;
	vec4 scale = texture(scale_map, sample_at * .56);
	vec2 rim = min(UV, 1.0 - UV) * face;
	vec2 width = min(face * 0.073, vec2(0.025));
	vec2 edge = 1.0 - smoothstep(vec2(0.0), width + min(fwidth(sample_at), width), rim);
	float worn = max(edge.x, edge.y) * (0.38 + tooth);
	float gloss = 1.0 - max(dot(NORMAL, VIEW), 0.0);
	vec3 enamel = finish.rgb * (0.63 + 0.15 * age + 0.48 * tooth);
	float rust = smoothstep(.42, .67, .33*scale.g + .5*scale.r + tooth*.17 + age*.06) * (1.0-clamp(worn,0.,1.));
	enamel = mix(enamel, vec3(0.34, 0.122, 0.046), rust * 0.64);
	NORMAL = pitted(VERTEX, NORMAL, 0.005 * tooth - 0.002 * rust);
	ALBEDO = mix(enamel, vec3(0.6, 0.47, 0.31), worn * 0.39);
	METALLIC = (0.54 + 0.21 * age) * (1.0 - 0.84 * rust);
	ROUGHNESS = clamp(0.43 + 0.15 * tooth + 0.38 * rust - 0.21 * worn, 0.28, 0.83);
	EMISSION = finish.rgb * (finish.a + (0.085 + gloss * gloss * 0.155) * (1.-.63*rust)) + vec3(0.11, 0.072, 0.035) * worn;
}
