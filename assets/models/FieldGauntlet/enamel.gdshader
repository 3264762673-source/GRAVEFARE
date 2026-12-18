shader_type spatial;
render_mode cull_back, specular_schlick_ggx;

uniform vec4 enamel : source_color;
uniform vec4 bronze : source_color;
uniform vec4 ember : source_color;

void vertex(){
	// Match the view rig's depth bias without affecting projected size.
	Z_CLIP_SCALE = 0.6;
}

void fragment(){
	float ink = UV.x;
	float trim = step(0.48, ink);
	float diode = step(0.88, ink);
	float line = UV.y * 86.0;
	float brushed = sin(line * 6.283) * (1.0 - smoothstep(0.15, 0.48, fwidth(line)));
	float rim = 1.0 - max(dot(NORMAL, VIEW), 0.0);
	vec3 paint = mix(enamel.rgb * (ink * 3.1), bronze.rgb, trim);
	ALBEDO = mix(paint, ember.rgb, diode) * (1.0 + 0.045 * brushed);
	METALLIC = mix(0.41, 0.67, trim) * (1.0 - diode);
	ROUGHNESS = 0.48 - 0.17 * trim;
	EMISSION = paint * (0.1 + rim * rim * 0.26) + ember.rgb * diode * 0.65;
}
