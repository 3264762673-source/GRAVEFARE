shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/scale.gdshaderinc"
// One batch holds dark iron, enamel, brass wire and illuminated inlay. Face
// wear narrows to the end of the bar, never wider than a projected pixel.
varying vec4 finish;
varying float age;
varying vec2 face;
uniform bool gate = false;

void vertex() {
	finish = INSTANCE_CUSTOM;
	age = fract(float(INSTANCE_ID) * 0.38197);
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	vec3 n = abs(MODEL_NORMAL_MATRIX * NORMAL);
	if (gate) {
		// The grille retracts. Scale each rib in its own frame and stamp it
		// at a stable offset, independent of the gate's vertical translation.
		p = VERTEX * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
		p += vec3(age * 4.1, age * 1.7, age * 3.2);
		n = abs(NORMAL);
	}
	face = n.y > .65 ? p.xz : vec2(n.x > n.z ? p.z : p.x, p.y);
}

void fragment() {
	vec2 edge = min(UV, vec2(1.0) - UV);
	vec2 px = clamp(fwidth(UV), vec2(0.0001), vec2(0.24));
	vec2 wear = 1.0 - smoothstep(vec2(0.0), min(0.024 + 0.6 * px, vec2(0.083)), edge);
	float seam = max(wear.x, wear.y);
	float tarnish = 0.91 + 0.06 * sin(11.0 * UV.x + age * 12.0 + 2.8 * sin(39.0 * UV.y));
	tarnish += 0.050 * sin(UV.y * 57.0 + UV.x * 14.0 + age * 17.0);
	vec4 corrosion = weather_at(face * 1.82);
	float rot = smoothstep(.37,.74,.56*corrosion.r + .27*corrosion.g + .17*corrosion.a) * (1.-.72*seam);
	float chips = smoothstep(.4, .74, corrosion.b + .44 * seam * corrosion.a);
	vec3 body = mix(finish.rgb, vec3(.352,.158,.077) * (.51 + .78 * corrosion.a), .77 * rot);
	ALBEDO = mix(body,vec3(.54,.51,.422), chips) * (tarnish + 0.24 * seam);
	NORMAL = pitted(VERTEX, NORMAL, .003 * corrosion.w - .004 * corrosion.z);
	METALLIC = (.52 + .16 * age) * (1.-.84*rot);
	ROUGHNESS = .54 - .18 * age - .11 * seam + .31*rot;
	EMISSION = finish.rgb * (finish.a * 1.42 + seam * 0.051);
}
