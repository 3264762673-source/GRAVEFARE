shader_type spatial;
// V2 monastery hall floor: dark flagstone with puddles (V2-HALLFIX).
// World-space XZ mapping keeps the 3 m slab pattern continuous across the 3 m floor tiles; a
// second, large-scale mask lowers roughness and darkens albedo where water collects. The
// Compatibility renderer has no screen-space reflections, so "wet" reads through tight lamp
// and candle highlights on the low-roughness patches.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D surface_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_texture : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D wet_mask : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float tile_m = 3.0;
uniform float wet_tile_m = 24.0;
uniform float wet_threshold : hint_range(0.0, 1.0) = 0.55;
uniform float wet_softness : hint_range(0.01, 0.5) = 0.1;
uniform float wet_darken : hint_range(0.0, 1.0) = 0.6;
uniform float wet_roughness : hint_range(0.0, 1.0) = 0.08;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.5;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = world_pos.xz / tile_m;
	vec3 base = texture(surface_texture, uv).rgb * tint.rgb;
	float rough = texture(roughness_texture, uv).r;
	float mask = texture(wet_mask, world_pos.xz / wet_tile_m).r;
	// Joints (high roughness, low albedo) hold water slightly before the slab faces.
	float wet = smoothstep(wet_threshold - wet_softness, wet_threshold + wet_softness, mask + (rough - 0.6) * 0.15);
	ALBEDO = base * mix(1.0, wet_darken, wet);
	ROUGHNESS = mix(rough, wet_roughness, wet);
	SPECULAR = specular_amount;
	NORMAL_MAP = texture(normal_texture, uv).rgb;
	NORMAL_MAP_DEPTH = normal_strength * mix(1.0, 0.2, wet);
}
