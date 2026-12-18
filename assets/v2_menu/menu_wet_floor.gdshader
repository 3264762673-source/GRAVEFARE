shader_type spatial;
// D40-MENUBG: wet flagstone of the main-menu chapel set with a planar reflection.
// Same flagstone / puddle mask as the hall floor (v2_wet_stone.gdshader), plus a mirrored render
// of the set (menu_backdrop.gd renders it from a camera mirrored about this floor into a
// SubViewport and assigns `reflection_texture`). The Compatibility renderer has no SSR, so the
// reflection is sampled in screen space with the vertical axis flipped and nudged by the slab
// normals; wet patches and the puddle around `puddle_center` show it strongly, dry stone faintly.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D surface_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_texture : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D wet_mask : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D reflection_texture : source_color, hint_default_black, filter_linear, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float tile_m = 3.0;
uniform float wet_tile_m = 16.0;
uniform float wet_threshold : hint_range(0.0, 1.0) = 0.5;
uniform float wet_softness : hint_range(0.01, 0.5) = 0.12;
uniform float wet_darken : hint_range(0.0, 1.0) = 0.55;
uniform float wet_roughness : hint_range(0.0, 1.0) = 0.06;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.5;
// Puddle in floor-local XZ (metres): fully wet inside `puddle_radius`, fading over `puddle_fade`.
uniform vec2 puddle_center = vec2(0.8, -4.5);
uniform float puddle_radius = 2.6;
uniform float puddle_fade = 2.2;
// Reflection strength on wet and dry stone, Fresnel shaping and the normal-map distortion.
uniform float reflection_wet : hint_range(0.0, 1.5) = 0.9;
uniform float reflection_dry : hint_range(0.0, 1.0) = 0.1;
uniform float fresnel_power = 2.5;
uniform float fresnel_floor : hint_range(0.0, 1.0) = 0.35;
uniform float ripple_distort = 0.01;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec2 uv = local_pos.xz / tile_m;
	vec3 base = texture(surface_texture, uv).rgb * tint.rgb;
	float rough = texture(roughness_texture, uv).r;
	float mask = texture(wet_mask, local_pos.xz / wet_tile_m).r;
	float wet = smoothstep(wet_threshold - wet_softness, wet_threshold + wet_softness, mask + (rough - 0.6) * 0.15);
	float puddle = 1.0 - smoothstep(puddle_radius, puddle_radius + puddle_fade, distance(local_pos.xz, puddle_center));
	wet = max(wet, puddle);
	vec3 n = texture(normal_texture, uv).rgb * 2.0 - 1.0;
	vec2 ruv = vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y) + n.xy * ripple_distort * mix(1.0, 0.25, wet);
	vec3 reflected = texture(reflection_texture, clamp(ruv, vec2(0.001), vec2(0.999))).rgb;
	float fresnel = mix(fresnel_floor, 1.0, pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), fresnel_power));
	float k = mix(reflection_dry, reflection_wet, wet) * fresnel;
	ALBEDO = base * mix(1.0, wet_darken, wet) * (1.0 - 0.6 * clamp(k, 0.0, 1.0));
	ROUGHNESS = mix(rough, wet_roughness, wet);
	SPECULAR = specular_amount;
	EMISSION = reflected * k;
	NORMAL_MAP = texture(normal_texture, uv).rgb;
	NORMAL_MAP_DEPTH = normal_strength * mix(1.0, 0.15, wet);
}
