shader_type spatial;
// Island top: main material blended with paving by vertex colour R (paths, plazas). UV is world XZ (m).
// `surface_texture` is the base colour map the surface gate samples.
// SQ-MAT stylisation (D-35 board §2.1): the scanned maps are sampled with a mip bias and their
// luminance is compressed and banded into 2-3 broad value steps (no high-frequency grain); a
// low-frequency patch tint adds large colour blocks; the main/path seam is a hard, noise-driven
// jagged edge with a painted lip (lit on the path side, cool contact shade on the main side);
// slopes fall off to a cool dark; a 10-15 % map dust colour unifies everything. Lighting uses the
// shared toon function so the ground answers the sun the same way heroes and props do.

uniform sampler2D surface_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D surface_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D path_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D path_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float surface_tile = 1.6667;
uniform float path_tile = 1.2;
uniform vec4 surface_tint : source_color = vec4(1.0);
uniform vec4 path_tint : source_color = vec4(1.0);
uniform float normal_strength = 0.6;
uniform float edge_break = 0.6;
uniform float specular_amount = 0.25;

group_uniforms stylize;
// Mip bias for the albedo/normal samples: removes photo grain, keeps the medium-scale structure.
uniform float detail_bias : hint_range(0.0, 6.0) = 3.4;
// Paving keeps more of its block structure (stone outlines), so it uses a smaller bias.
uniform float path_detail_bias : hint_range(0.0, 6.0) = 1.4;
// How far each texel's value is pulled toward the texture mean (1 = untouched, 0 = flat).
uniform float value_contrast : hint_range(0.0, 1.5) = 0.6;
uniform float value_steps : hint_range(2.0, 8.0) = 3.0;
uniform float posterize : hint_range(0.0, 1.0) = 0.25;
// Medium-scale painted strokes (generated painted_base, metres per tile) multiplied over the main material.
uniform sampler2D stroke_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform float stroke_tile = 2.6;
uniform float stroke_amount : hint_range(0.0, 1.5) = 0.9;
// Large colour blocks: world-metre period of the patch noise and the alternate tint it mixes in.
uniform float patch_size = 9.0;
uniform vec4 patch_tint : source_color = vec4(1.08, 1.04, 0.9, 1.0);
uniform float patch_amount : hint_range(0.0, 1.0) = 0.45;
group_uniforms seam;
// Period (m) of the jagged-edge noise and the half width of the (hard) transition.
uniform float seam_scale = 1.3;
uniform float seam_softness : hint_range(0.001, 0.2) = 0.025;
uniform float seam_steps : hint_range(2.0, 12.0) = 5.0;
uniform float lip_width : hint_range(0.0, 0.3) = 0.09;
uniform float lip_light : hint_range(0.0, 1.0) = 0.14;
uniform vec4 contact_shade : source_color = vec4(0.42, 0.42, 0.66, 1.0);
uniform float contact_amount : hint_range(0.0, 1.0) = 0.35;
group_uniforms mood;
uniform vec4 dust_color : source_color = vec4(0.86, 0.7, 0.9, 1.0);
uniform float dust_amount : hint_range(0.0, 0.3) = 0.13;
uniform vec4 slope_shade : source_color = vec4(0.5, 0.5, 0.74, 1.0);
uniform float slope_amount : hint_range(0.0, 1.0) = 0.45;
group_uniforms;

#include "res://effects/squad/toon/toon_light.gdshaderinc"

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Stylised albedo: biased sample, value compressed toward the texture mean, softly banded.
vec3 painted(sampler2D tex, vec2 uv, vec3 tint, float bias) {
	vec3 c = texture(tex, uv, bias).rgb;
	vec3 mean_c = textureLod(tex, vec2(0.5), 10.0).rgb;
	float lum = max(dot(c, vec3(0.299, 0.587, 0.114)), 0.001);
	float mean_l = max(dot(mean_c, vec3(0.299, 0.587, 0.114)), 0.001);
	float rel = 1.0 + (lum / mean_l - 1.0) * value_contrast;
	float q = (floor(rel * value_steps * 0.5 + 0.5)) / (value_steps * 0.5);
	rel = mix(rel, q, posterize);
	// Keep the texture's own hue but lean its chroma toward the mean (less speckled colour).
	vec3 hue = mix(c / lum, mean_c / mean_l, 0.5);
	return clamp(hue * mean_l * rel, 0.0, 1.0) * tint;
}

void fragment() {
	vec3 g = painted(surface_texture, UV / surface_tile, surface_tint.rgb, detail_bias);
	vec3 p = painted(path_texture, UV / path_tile, path_tint.rgb, path_detail_bias);
	// painted_base is mid grey (~0.56); dividing re-centres it on 1.0 so strokes only modulate value.
	float stroke = texture(stroke_texture, UV / stroke_tile).r / 0.56;
	g *= mix(1.0, stroke, stroke_amount);
	// Large, low-frequency colour blocks on the main material.
	float patch_n = value_noise(UV / patch_size) * 0.65 + value_noise(UV / (patch_size * 0.37) + 7.1) * 0.35;
	float patch_m = smoothstep(0.42, 0.58, patch_n) * patch_amount;
	g = mix(g, g * patch_tint.rgb, patch_m);
	p = mix(p, p * mix(vec3(1.0), patch_tint.rgb, 0.4), patch_m);
	// Jagged hand-painted seam: stepped noise offsets the paving mask, then a near-hard threshold.
	float sn = value_noise(UV / seam_scale) * 0.6 + value_noise(UV / (seam_scale * 0.43) + 3.7) * 0.4;
	sn = floor(sn * seam_steps) / seam_steps;
	float field = COLOR.r + (sn - 0.5) * edge_break;
	float m = smoothstep(0.5 - seam_softness, 0.5 + seam_softness, field);
	vec3 col = mix(g, p, m);
	// Painted lip: a light bevel just inside the paving, a cool contact shade just outside it.
	float inner = m * (1.0 - smoothstep(0.5, 0.5 + lip_width, field));
	float outer = (1.0 - m) * smoothstep(0.5 - lip_width * 1.6, 0.5, field);
	col = mix(col, col + vec3(lip_light), inner);
	col = mix(col, col * contact_shade.rgb, outer * contact_amount);
	// Slopes (island droop, ramps) fall off to a cool dark instead of black.
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float slope = smoothstep(0.88, 0.55, wn.y);
	col = mix(col, col * slope_shade.rgb, slope * slope_amount);
	// Map-wide dust layer.
	col = mix(col, dust_color.rgb * dot(col, vec3(0.333)) * 1.15, dust_amount);
	ALBEDO = clamp(col, 0.0, 1.0);
	vec3 n_g = texture(surface_normal, UV / surface_tile, detail_bias + 0.5).rgb;
	vec3 n_p = texture(path_normal, UV / path_tile, path_detail_bias + 0.5).rgb;
	NORMAL_MAP = mix(n_g, n_p, m);
	NORMAL_MAP_DEPTH = normal_strength;
	ROUGHNESS = mix(0.92, 0.78, m);
	SPECULAR = specular_amount;
}
