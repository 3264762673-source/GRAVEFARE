shader_type canvas_item;
render_mode unshaded;

// Preserve the stamped ends of each ticket. Widen the painted recess in
// the middle without moving the outer badge or scaling the text.
uniform float aperture : hint_range(0.0, 10.0, 0.25) = 6.75;
uniform float wear : hint_range(0.0, 0.65, 0.01) = 0.21;
varying vec4 impression;

void vertex() {
	impression = COLOR;
}

void fragment() {
	// Nine-patch controls address a subregion. Its pixel size describes
	// the cutout, while UV indexes the full texture.
	vec2 atlas = vec2(textureSize(TEXTURE, 0));
	vec2 page = UV * atlas;
	float row = floor((page.y - 19.0) / 96.0);
	float across = min(page.x, 768.0 - page.x);
	float line = page.y - 21.0 - row * 96.0;
	float clear = smoothstep(96.0, 116.0, across);
	float seam = 1.0 - 2.0 * smoothstep(17.0, 70.0, line);
	vec2 source = page + vec2(0.0, clear * aperture * seam);
	vec4 ink = texture(TEXTURE, source / atlas);
	// Catch the bevel only on the cast relief, especially the dark
	// intertwined links of the fourth station. Keep recesses black.
	float chain = 1.0 - step(0.5, abs(row - 3.0));
	float highlight = smoothstep(0.13, 0.54, max(ink.r, ink.g));
	ink.rgb = mix(ink.rgb, sqrt(ink.rgb), highlight * (wear + 0.31 * chain) * (1.0 - clear));
	COLOR = ink * impression;
}
