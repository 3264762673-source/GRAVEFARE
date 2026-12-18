shader_type spatial;
// Flat, lighting-independent shading for blood particles and gibs (low-poly look).
// Unshaded so gore stays readable in dark neon rooms and costs no per-light passes;
// a fixed view-space key direction gives each face its own tone.
// Vertex/particle color alpha selects the coloring:
//   > 0.75 vertex color (flesh, bone, particle color), 0.25..0.75 cloth_top, < 0.25 cloth_bottom.
render_mode unshaded, cull_back, depth_draw_opaque;

uniform vec4 tint : source_color = vec4(1.0);
uniform float brightness : hint_range(0.0, 4.0) = 1.0;
uniform vec4 cloth_top : source_color = vec4(0.16, 0.16, 0.19, 1.0);
uniform vec4 cloth_bottom : source_color = vec4(0.08, 0.08, 0.1, 1.0);
uniform vec3 key_direction = vec3(-0.35, 0.8, 0.5);
uniform float shade_min : hint_range(0.0, 1.0) = 0.42;
uniform float gloss : hint_range(0.0, 2.0) = 0.35;
uniform vec4 gloss_color : source_color = vec4(1.0, 0.62, 0.6, 1.0);
uniform float emission_floor : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec3 base = COLOR.rgb;
	float mask = COLOR.a;
	float lum = dot(base, vec3(0.3333));
	vec3 cloth = mask < 0.25 ? cloth_bottom.rgb : cloth_top.rgb;
	vec3 albedo = mask > 0.75 ? base : cloth * (0.55 + 0.9 * lum);
	vec3 n = normalize(NORMAL);
	vec3 k = normalize(key_direction);
	float facing = clamp(dot(n, k) * 0.5 + 0.5, 0.0, 1.0);
	float shade = mix(shade_min, 1.0, facing);
	float glint = pow(clamp(dot(n, normalize(k + vec3(0.0, 0.0, 1.0))), 0.0, 1.0), 18.0) * gloss;
	vec3 color = albedo * tint.rgb * shade * brightness;
	color += gloss_color.rgb * glint * (mask > 0.75 ? 1.0 : 0.25);
	ALBEDO = max(color, albedo * emission_floor);
}
