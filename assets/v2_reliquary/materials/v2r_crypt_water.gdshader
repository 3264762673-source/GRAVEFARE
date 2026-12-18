shader_type spatial;
// Shallow crypt pool surface (water vault): a thin transparent sheet over the pebble bed. Two
// scrolling copies of the lake normal map make slow ripples; the cold tint deepens with the view
// angle (Fresnel) so the bed stays readable from above and the sheet reads as water at grazing
// angles. Lit (not unshaded) so the vault's blue and warm lights glint on it.
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;

uniform sampler2D wave_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 shallow_color : source_color = vec4(0.10, 0.20, 0.24, 1.0);
uniform vec4 deep_color : source_color = vec4(0.02, 0.06, 0.09, 1.0);
uniform float tile_m = 2.5;
uniform float flow_speed = 0.035;
uniform float normal_strength = 0.55;
uniform float clear_alpha = 0.32;
uniform float grazing_alpha = 0.88;

varying vec3 world_point;

void vertex() {
	world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = world_point.xz / tile_m;
	vec2 a = uv + vec2(TIME * flow_speed, TIME * flow_speed * 0.4);
	vec2 b = uv * 1.37 + vec2(-TIME * flow_speed * 0.6, TIME * flow_speed * 0.8);
	vec3 n = normalize(texture(wave_normal, a).rgb * 2.0 - 1.0 + texture(wave_normal, b).rgb * 2.0 - 1.0);
	NORMAL_MAP = vec3(n.xy * normal_strength * 0.5 + 0.5, 1.0);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(shallow_color.rgb, deep_color.rgb, fresnel);
	ROUGHNESS = 0.06;
	METALLIC = 0.0;
	SPECULAR = 0.7;
	ALPHA = mix(clear_alpha, grazing_alpha, fresnel);
}
