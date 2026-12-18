shader_type spatial;
// Static toon shader for squad props (chests, shrines, supply, teleporter, jump pads, coins,
// push cores): the same lighting and material contract as toon_body.gdshader (toon_light include,
// albedo / emission uniforms), without the per-instance combat feedback of toon_fx.gdshaderinc.
// Why: every geometry instance whose material declares instance uniforms reserves a block in the
// global shader uniform buffer, and the Compatibility renderer on the Web (and most mobile GPUs)
// caps that buffer at 1024 items. With ~300 chest / prop meshes on a map the exported Web build
// logged "Too many instances using shader instance variables" (D-36 Web probe, 2026-11-29).
// Props never hit-flash, dissolve or wind up, so they do not need those instance uniforms.
render_mode blend_mix, depth_draw_opaque, cull_back;

#include "res://effects/squad/toon/toon_light.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform sampler2D emission_texture : source_color, hint_default_black, filter_linear_mipmap;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy : hint_range(0.0, 16.0) = 1.0;

void fragment() {
	ALBEDO = texture(albedo_texture, UV).rgb * albedo_tint.rgb;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	EMISSION = texture(emission_texture, UV).rgb * emission_color.rgb * emission_energy;
}
