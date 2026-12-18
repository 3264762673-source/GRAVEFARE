shader_type spatial;
// Shared toon body shader for squad heroes, enemies and hero weapons (D-35).
// Lighting lives in toon_light.gdshaderinc (owner: SQ-LOOK); per-instance combat feedback
// (hit flash, death dissolve, wind-up glow) lives in toon_fx.gdshaderinc (owner: SQ-VFX2).
// One ShaderMaterial per model texture is shared by every instance; per-enemy state goes through
// instance uniforms set with GeometryInstance3D.set_instance_shader_parameter (see SquadToonFx).
render_mode blend_mix, depth_draw_opaque, cull_back;

#include "res://effects/squad/toon/toon_light.gdshaderinc"
#include "res://effects/squad/toon/toon_fx.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform sampler2D emission_texture : source_color, hint_default_black, filter_linear_mipmap;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy : hint_range(0.0, 16.0) = 1.0;

// Mesh position in metres relative to the node origin (world orientation), so the stepped
// dissolve noise has the same cell size on every model whatever its import scale.
varying vec3 v_local;

void vertex() {
	v_local = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - NODE_POSITION_WORLD;
}

void fragment() {
	if (toon_fx_keep(v_local) < 0.5 || toon_fx_camera_keep(FRAGCOORD.xy) < 0.5) {
		discard;
	}
	vec3 base = texture(albedo_texture, UV).rgb * albedo_tint.rgb;
	ALBEDO = toon_fx_albedo(base);
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	EMISSION = texture(emission_texture, UV).rgb * emission_color.rgb * emission_energy
			+ toon_fx_emission(v_local, NORMAL, VIEW);
}
