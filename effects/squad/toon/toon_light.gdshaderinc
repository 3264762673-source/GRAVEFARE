// Toon lighting function for toon_body.gdshader (owner: SQ-LOOK, D-35 reference board §2.2).
// Two hard bands with a cool tinted shadow (shadows are pushed toward the light's complement,
// not toward black), a rim light on the lit side only and a small stepped highlight.
// Uniform names are part of the D-35 contract; tune values in the per-model materials.

uniform vec4 shadow_tint : source_color = vec4(0.46, 0.48, 0.72, 1.0);
// Share of the sun that still reaches the shadow band, tinted by shadow_tint.
uniform float shadow_fill : hint_range(0.0, 1.0) = 0.35;
uniform float band_threshold : hint_range(-1.0, 1.0) = 0.02;
uniform float band_softness : hint_range(0.001, 0.5) = 0.02;
uniform vec4 rim_color : source_color = vec4(1.0, 0.96, 0.88, 1.0);
uniform float rim_amount : hint_range(0.0, 2.0) = 0.55;
uniform float rim_width : hint_range(0.0, 1.0) = 0.3;
uniform float spec_amount : hint_range(0.0, 2.0) = 0.18;
uniform float spec_glossiness : hint_range(1.0, 256.0) = 40.0;

void light() {
	float ndl = dot(NORMAL, LIGHT);
	vec3 radiance = LIGHT_COLOR / PI;
	if (LIGHT_IS_DIRECTIONAL) {
		float shadow = smoothstep(0.35, 0.65, ATTENUATION);
		float lit = smoothstep(band_threshold - band_softness, band_threshold + band_softness, ndl) * shadow;
		DIFFUSE_LIGHT += radiance * mix(shadow_tint.rgb * shadow_fill, vec3(1.0), lit);
		float rim = 1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0);
		rim = smoothstep(1.0 - rim_width - 0.02, 1.0 - rim_width + 0.02, rim) * lit;
		vec3 half_v = normalize(LIGHT + VIEW);
		float spec = pow(max(dot(NORMAL, half_v), 0.0), spec_glossiness);
		spec = smoothstep(0.48, 0.52, spec) * lit;
		SPECULAR_LIGHT += radiance * (rim_color.rgb * rim * rim_amount + vec3(spec * spec_amount));
	} else {
		float lit = smoothstep(band_threshold - band_softness, band_threshold + band_softness, ndl);
		DIFFUSE_LIGHT += radiance * ATTENUATION * lit;
	}
}
