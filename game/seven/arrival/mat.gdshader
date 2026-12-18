shader_type canvas_item;
render_mode unshaded;

void fragment() {
	vec4 ink = texture(TEXTURE, UV);
	float side = smoothstep(0.0, 0.069, min(UV.x, 1.0 - UV.x));
	float fade = smoothstep(0.0, 0.064, UV.y) * (1.0 - smoothstep(0.728, 0.995, UV.y));
	vec3 shade = mix(vec3(0.008, 0.017, 0.029), ink.rgb, 0.54 + 0.46 * fade);
	COLOR = vec4(shade, ink.a * fade * side) * COLOR.a;
}
