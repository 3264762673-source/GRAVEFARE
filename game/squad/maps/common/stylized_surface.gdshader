shader_type spatial;
// Stylised replacement for the scanned PBR wall / cliff / prop materials (SQ-MAT, D-35 board §2.1).
// - `surface_texture` is the base colour map (the surface gate samples it). It is read with a mip
//   bias and its value is compressed toward the texture mean and softly banded: the material keeps
//   its readable structure (strata, plates, corrugation, mortar) but loses photo grain.
// - Top-down hue gradient in world Y (warm and light at the top, cool and dark at the bottom). Every
//   large object of a map shares one gradient so volumes read the same way.
// - Upward-facing faces catch a painted sky light, so the top edges of walls, pillars and crates
//   pop against their sides (convex-edge highlight approximation).
// - Map dust colour (10-15 %) and an optional accent emission slot.
// Lighting is the shared toon function used by heroes and enemies.

uniform sampler2D surface_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D emission_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform vec2 uv_scale = vec2(1.0);
// 0 = mesh UV * uv_scale, 1 = world triplanar (uv_scale = repeats per metre).
uniform float world_triplanar : hint_range(0.0, 1.0, 1.0) = 0.0;
uniform float use_normal : hint_range(0.0, 1.0, 1.0) = 1.0;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.5;
uniform float roughness : hint_range(0.0, 1.0) = 0.85;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.35;

group_uniforms stylize;
uniform float detail_bias : hint_range(0.0, 4.0) = 1.5;
uniform float value_contrast : hint_range(0.0, 1.5) = 0.8;
uniform float value_steps : hint_range(2.0, 8.0) = 4.0;
uniform float posterize : hint_range(0.0, 1.0) = 0.5;
// Brightness of the normalised base (the texture is rescaled to its own mean, then multiplied).
uniform float base_value : hint_range(0.1, 1.5) = 0.72;
group_uniforms gradient;
uniform float grad_bottom_y = -18.0;
uniform float grad_top_y = 4.0;
uniform vec4 grad_top : source_color = vec4(1.0, 0.96, 0.88, 1.0);
uniform vec4 grad_bottom : source_color = vec4(0.52, 0.54, 0.8, 1.0);
uniform float grad_amount : hint_range(0.0, 1.0) = 0.8;
uniform float top_light : hint_range(0.0, 1.0) = 0.22;
uniform vec4 top_light_color : source_color = vec4(1.0, 0.96, 0.86, 1.0);
group_uniforms mood;
uniform vec4 dust_color : source_color = vec4(0.86, 0.7, 0.9, 1.0);
uniform float dust_amount : hint_range(0.0, 0.3) = 0.12;
group_uniforms accent;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy : hint_range(0.0, 8.0) = 0.0;
uniform float emission_from_texture : hint_range(0.0, 1.0, 1.0) = 0.0;
group_uniforms;

#include "res://effects/squad/toon/toon_light.gdshaderinc"

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec4 sample_tex(sampler2D tex, vec2 uv, float bias) {
	if (world_triplanar < 0.5) {
		return texture(tex, uv, bias);
	}
	vec3 w = pow(abs(world_nrm), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.0001);
	vec3 p = world_pos * vec3(uv_scale.x, uv_scale.y, uv_scale.x);
	return texture(tex, p.zy, bias) * w.x + texture(tex, p.xz, bias) * w.y + texture(tex, p.xy, bias) * w.z;
}

void fragment() {
	vec2 uv = UV * uv_scale;
	vec3 c = sample_tex(surface_texture, uv, detail_bias).rgb;
	vec3 mean_c = textureLod(surface_texture, vec2(0.5), 10.0).rgb;
	float lum = max(dot(c, vec3(0.299, 0.587, 0.114)), 0.001);
	float mean_l = max(dot(mean_c, vec3(0.299, 0.587, 0.114)), 0.001);
	float rel = 1.0 + (lum / mean_l - 1.0) * value_contrast;
	float q = floor(rel * value_steps * 0.5 + 0.5) / (value_steps * 0.5);
	rel = mix(rel, q, posterize);
	vec3 hue = mix(c / lum, mean_c / mean_l, 0.5);
	vec3 col = clamp(hue * rel * base_value, 0.0, 1.2) * albedo_color.rgb;
	float t = clamp((world_pos.y - grad_bottom_y) / max(grad_top_y - grad_bottom_y, 0.01), 0.0, 1.0);
	t = smoothstep(0.0, 1.0, t);
	vec3 grad = mix(grad_bottom.rgb, grad_top.rgb, t);
	col = mix(col, col * grad, grad_amount);
	float up = smoothstep(0.55, 0.9, world_nrm.y);
	col = mix(col, col * 1.35 + top_light_color.rgb * 0.06, up * top_light);
	col = mix(col, dust_color.rgb * dot(col, vec3(0.333)) * 1.15, dust_amount);
	ALBEDO = clamp(col, 0.0, 1.0);
	if (use_normal > 0.5) {
		NORMAL_MAP = sample_tex(normal_texture, uv, detail_bias + 0.5).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
	}
	ROUGHNESS = roughness;
	METALLIC = metallic;
	SPECULAR = specular_amount;
	vec3 em = emission_color.rgb;
	if (emission_from_texture > 0.5) {
		em *= sample_tex(emission_texture, uv, 0.0).rgb;
	}
	EMISSION = em * emission_energy;
}
