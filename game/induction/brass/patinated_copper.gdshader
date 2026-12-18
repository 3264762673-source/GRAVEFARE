shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// The geometry is one metre across before its parent scales it. Keep the
// engraved scale in the part's coordinate system so it never slides in motion.
uniform sampler2D abrasion : filter_linear_mipmap, repeat_enable;
uniform float charge : hint_range(0.0, 1.0) = 0.0;
uniform vec3 copper : source_color = vec3(0.78, 0.46, 0.21);
uniform vec3 burnished : source_color = vec3(0.98, 0.77, 0.45);
uniform vec3 verdigris : source_color = vec3(0.15, 0.26, 0.24);

varying vec3 dial;
varying float return_light;

void vertex() {
	dial = VERTEX;
	// The floor catches the lower bevel even when the key is behind the dial.
	return_light = 0.14 * max(0.0, -(MODEL_NORMAL_MATRIX * NORMAL).y);
}

void fragment() {
	float r = length(dial.xy);
	float aa = max(0.0006, 0.5 * fwidth(r));
	float face = smoothstep(0.028, 0.038, dial.z);
	float bolt = step(0.060, dial.z);
	float band = 1.0 - smoothstep(0.021 - aa, 0.021 + aa, abs(r - 0.392));
	float rim = smoothstep(0.480 - aa, 0.480 + aa, r)
			+ (1.0 - smoothstep(0.331 - aa, 0.331 + aa, r));

	// Three long, descending incisions at each terminal, finer marks elsewhere.
	float turn = atan(abs(dial.x), dial.y);
	float angle_aa = max(0.001, 0.5 * fwidth(turn));
	float terminal = 1.0 - smoothstep(0.57, 0.79, turn);
	float index = abs(fract((turn - 0.570) * 7.63944 + 0.5) - 0.5);
	float width = 0.085 + 0.095 * terminal;
	float d = 7.63944 * angle_aa;
	float cuts = 1.0 - smoothstep(width - d, width + d, index);
	cuts *= smoothstep(0.456 - 0.033 * terminal - aa, 0.456 - 0.033 * terminal + aa, r);
	cuts *= 1.0 - smoothstep(0.477 - aa, 0.477 + aa, r);
	cuts *= (1.0 - smoothstep(0.14, 0.5, d)) * face * (1.0 - bolt);

	float wear = texture(abrasion, dial.xy * 0.92 + vec2(0.5) + dial.z * 0.35).r;
	float age = smoothstep(0.40, 0.66, wear);
	vec3 brass = mix(copper, verdigris, 0.73 * age);
	brass = mix(brass, burnished, rim * (0.86 - 0.33 * age));
	brass = mix(brass, vec3(0.055, 0.034, 0.021), bolt * 0.95 + cuts * 0.94);
	vec3 line = vec3(1.0, 0.49 + charge * 0.17, 0.11 + charge * 0.09);
	float inlay = band * face;
	ALBEDO = mix(brass, line * 0.55, inlay);
	METALLIC = mix(0.69 - age * 0.35, 0.12, inlay);
	ROUGHNESS = clamp(0.16 + wear * 0.55 - rim * 0.08, 0.21, 0.80);
	EMISSION = brass * (0.10 + rim * 0.085 + return_light) + line * inlay * (0.25 + charge * 1.26);
}
