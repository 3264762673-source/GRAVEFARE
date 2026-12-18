shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// One batch holds dark iron, enamel, brass wire and illuminated inlay. Face
// wear narrows to the end of the bar, never wider than a projected pixel.
varying vec4 finish;
varying float age;

void vertex() {
	finish = INSTANCE_CUSTOM;
	age = fract(float(INSTANCE_ID) * 0.38197);
}

void fragment() {
	vec2 edge = min(UV, vec2(1.0) - UV);
	vec2 px = clamp(fwidth(UV), vec2(0.0001), vec2(0.24));
	vec2 wear = 1.0 - smoothstep(vec2(0.0), min(0.024 + 0.6 * px, vec2(0.083)), edge);
	float seam = max(wear.x, wear.y);
	float tarnish = 0.91 + 0.06 * sin(11.0 * UV.x + age * 12.0 + 2.8 * sin(39.0 * UV.y));
	tarnish += 0.050 * sin(UV.y * 57.0 + UV.x * 14.0 + age * 17.0);
	ALBEDO = finish.rgb * (tarnish + 0.24 * seam);
	METALLIC = 0.52 + 0.16 * age;
	ROUGHNESS = 0.54 - 0.18 * age - 0.11 * seam;
	EMISSION = finish.rgb * (finish.a * 1.42 + seam * 0.051);
}
