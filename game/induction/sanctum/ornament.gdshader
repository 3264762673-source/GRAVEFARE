shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// The mesh packs a single finish ID in U for each solid. Keep one opaque
// material and one draw per assembly even on the stained-glass tracery.
uniform float charge : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D wear : filter_linear_mipmap, repeat_enable;
varying vec3 pos;

void vertex() {
	pos = VERTEX;
}

void fragment() {
	float finish = floor(UV.x * 6.0);
	float scuff = texture(wear, (pos.xy + pos.z * vec2(0.61, 0.46)) * 0.78).r;
	float patina = smoothstep(0.42, 0.70, scuff);
	vec3 metal = mix(vec3(0.61, 0.30, 0.087), vec3(0.089, 0.148, 0.135), patina);
	ALBEDO = metal;
	METALLIC = 0.68;
	ROUGHNESS = 0.21 + 0.51 * scuff;
	EMISSION = metal * 0.15;
	if (finish < 0.5) {
		ALBEDO = vec3(0.026, 0.044, 0.062) * (0.71 + scuff);
		EMISSION = vec3(0.002, 0.005, 0.009);
	} else if (finish > 2.5) {
		vec3 pane = mix(vec3(0.018, 0.069, 0.18), vec3(0.054, 0.24, 0.40), step(3.5, finish));
		pane = mix(pane, vec3(0.34, 0.45, 0.50), step(4.5, finish));
		ALBEDO = pane * 0.44;
		EMISSION = pane * (0.46 + 0.52 * scuff) * (0.64 + charge * 0.36);
		METALLIC = 0.1;
		ROUGHNESS = 0.31;
	} else if (finish > 1.5) {
		vec3 enamel = vec3(1.0, 0.52, 0.13);
		ALBEDO = enamel * 0.53;
		METALLIC = 0.19;
		EMISSION = enamel * (0.20 + charge * 0.69);
	}
}
