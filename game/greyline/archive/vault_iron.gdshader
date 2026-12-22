shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
// One batch holds dark iron, enamel, brass wire and illuminated inlay. Face
// wear narrows to the end of the bar, never wider than a projected pixel.
varying vec4 finish;
varying float age;
varying vec2 face;

void vertex() {
	finish = INSTANCE_CUSTOM;
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	vec3 n = abs(MODEL_NORMAL_MATRIX * NORMAL);
	face = n.y > .65 ? p.xz : vec2(n.x > n.z ? p.z : p.x, p.y);
	age = fract(float(INSTANCE_ID) * 0.38197);
}

void fragment() {
	vec2 edge = min(UV, vec2(1.0) - UV);
	vec2 px = clamp(fwidth(UV), vec2(0.0001), vec2(0.24));
	vec2 wear = 1.0 - smoothstep(vec2(0.0), min(0.024 + 0.6 * px, vec2(0.083)), edge);
	float seam = max(wear.x, wear.y);
	float tarnish = 0.91 + 0.06 * sin(11.0 * UV.x + age * 12.0 + 2.8 * sin(39.0 * UV.y));
	tarnish += 0.050 * sin(UV.y * 57.0 + UV.x * 14.0 + age * 17.0);
	vec4 corrosion = texture(scale_map, face * .31);
	float rot = smoothstep(.45,.74,.61*corrosion.r + .39*corrosion.g) * (1.-.6*seam);
	ALBEDO = mix(finish.rgb,vec3(.32,.159,.087),.72*rot) * (tarnish + 0.24 * seam);
	METALLIC = (.52 + .16 * age) * (1.-.84*rot);
	ROUGHNESS = .54 - .18 * age - .11 * seam + .31*rot;
	EMISSION = finish.rgb * (finish.a * 1.42 + seam * 0.051);
}
