shader_type spatial;
render_mode cull_back, specular_schlick_ggx;
#include "res://assets/client/greyline/armory/patina.gdshaderinc"

uniform vec4 blue_steel : source_color = vec4(0.17, 0.26, 0.33, 1.0);
uniform vec4 bronze : source_color = vec4(0.47, 0.31, 0.21, 1.0);
uniform vec4 gilt : source_color = vec4(0.91, 0.65, 0.36, 1.0);
uniform vec4 crystal : source_color = vec4(0.14, 0.83, 0.98, 1.0);
uniform float pulse : hint_range(0.0, 1.0) = 0.0;
uniform float charge : hint_range(0.0, 1.0) = 1.0;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
varying float polish;
varying float edge_age;
varying float crown;

void vertex() {
	// Apply the same view-model depth compression as the sleeve.
	Z_CLIP_SCALE = 0.6;
	// Large-scale wear is fixed to the metal and interpolated over each
	// plate. The ring carries it around the pivot as it turns.
	polish = 0.5 + 0.5 * sin(dot(VERTEX, vec3(32.0, 54.0, 28.0)));
	edge_age = 0.5 + 0.5 * cos(dot(VERTEX, vec3(92.0, -19.0, 14.0)));
	crown = smoothstep(0.085, 0.115, VERTEX.y) * smoothstep(0.043, 0.055, abs(VERTEX.x));
}

void fragment() {
	float pigment = UV.x;
	float trim = step(0.47, pigment);
	float gold = step(0.60, pigment);
	float lit = step(0.77, pigment);
	float gem = step(0.91, pigment);
	float wear = clamp(0.68 * polish + 0.32 * edge_age, 0.0, 1.0);
	vec3 brass = mix(bronze.rgb, gilt.rgb, gold) * (0.43 + 0.45 * wear);
	vec3 steel = blue_steel.rgb * (0.10 + 3.38 * pigment) * (0.75 + 0.30 * wear);
	vec3 metal = mix(steel, brass, trim) * (1.0 - 0.77 * crown);
	float rim = 1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0);
	vec3 reflected = reflect(-VIEW, NORMAL);
	float sheen = smoothstep(0.52, 0.78, reflected.y) + 0.20 * smoothstep(0.86, 0.98, -reflected.y);
	float cut = UV.y * 99.0;
	float brushed = sin(cut * 6.283185) * (1.0 - smoothstep(0.12, 0.45, fwidth(cut)));
	float crest = max(0.0, 1.0 - 14.0 * abs(fract(UV.y + phase) - 0.5));
	vec3 crystal_light = mix(crystal.rgb, vec3(0.71, 0.97, 1.0), min(1.0, rim + 0.58 * pulse));
	float facets = mix(1.0, 0.43 + 0.47 * abs(reflected.z) + 0.45 * max(0.0, reflected.x), gem);
	ALBEDO = mix(metal * (1.0 + brushed * 0.09), crystal.rgb * (0.13 + gem * 0.12), lit);
	METALLIC = mix(0.48, 0.62, trim) * (1.0 - lit);
	SPECULAR = 0.28;
	ROUGHNESS = mix(0.58, 0.55, trim) - 0.21 * wear + brushed * 0.08 + 0.23 * crown;
	vec3 steel_light = metal * (0.045 + 0.20 * sheen + rim * rim * 0.20);
	float energy = 0.075 + (0.31 + 0.44 * gem) * charge + 0.27 * crest + pulse;
	EMISSION = mix(steel_light, crystal_light * facets * energy, lit);
	// The two original orbital meshes have no UV2. Keep their facet
	// animation while the contact-coded case uses the gauntlet finish.
	if (UV2.x > 0.5) {
		ironworks(COLOR, UV, UV2, VERTEX, VIEW, NORMAL, ALBEDO, METALLIC, ROUGHNESS, SPECULAR, EMISSION);
		if (abs(UV2.x - 6.) < .1) {
			EMISSION *= .21 + .62 * charge + .49 * pulse;
		}
	}
}
