shader_type canvas_item;
render_mode unshaded;

uniform vec4 line_color : source_color = vec4(0.52, 0.90, 1.0, 1.0);
uniform float edge_shade : hint_range(0.0, 0.55) = 0.15;
uniform float contact : hint_range(0.0, 1.0) = 0.0;

// Distances are in screen heights. Keep fine lines readable at phone sizes.
float stroke(float d, float half_width, float aa) {
	return 1.0 - smoothstep(half_width - aa, half_width + aa, abs(d));
}

void fragment() {
	float px = SCREEN_PIXEL_SIZE.y;
	vec2 p = abs(UV - vec2(0.5)) * vec2(px / SCREEN_PIXEL_SIZE.x, 1.0);
	float r = length(p);
	float aa = px * 0.6;
	float line = max(0.00094, px * 0.54);
	float aperture = 0.362 + (1.0 - COLOR.a) * 0.029;
	float longest = max(p.x, p.y);
	float shortest = min(p.x, p.y);

	// Four open arcs with ticks on the horizontal axis. Only the camera
	// magnifies the image. The sight never reads or displaces the scene.
	float open = smoothstep(0.021 - aa, 0.021 + aa, shortest);
	float rim = stroke(r - aperture, max(line, 0.74 * px), aa) * open;
	float caps = stroke(r - aperture - 0.006, line * 1.80, aa);
	caps *= smoothstep(0.13, 0.14, shortest) * (1.0 - smoothstep(0.19, 0.20, shortest));
	float marks = stroke(p.y, line * 1.45, aa) * stroke(p.x - aperture, 0.018, aa);
	float steps = stroke(p.y - 0.037, line, aa) + stroke(p.y - 0.074, line, aa)
			+ stroke(p.y - 0.111, line * 1.2, aa);
	steps *= stroke(r - aperture + 0.011, 0.009, aa);
	float axes = max(marks, steps);

	// A single isolated crosshair belongs to the weapon. Small orange
	// reference marks sit outside its maximum extent, even on a phone.
	float lead = 0.046 + 0.016 * (1.0 - COLOR.a);
	float leaf = stroke(longest - lead, 0.010, aa);
	float pointers = stroke(shortest, line * 1.32, aa) * leaf;
	float outline = stroke(shortest, line * 1.32 + px, aa) * leaf;
	float response = stroke(r - aperture + 0.036 - 0.021 * contact, line * 1.7, aa);
	response *= smoothstep(0.0, 0.65, contact) * (1.0 - smoothstep(0.075, 0.125, shortest));
	float shade = edge_shade * smoothstep(aperture - 0.006, aperture + 0.19, r);
	float coverage = max(0.54 * rim, max(0.92 * caps, axes));
	vec3 ink = mix(vec3(0.012, 0.026, 0.043), line_color.rgb, min(1.0, 1.8 * coverage));
	ink = mix(ink, vec3(1.0, 0.72, 0.29), pointers);
	ink = mix(ink, vec3(0.66, 1.0, 1.0), response);
	float alpha = max(shade, max(coverage * line_color.a, max(response, max(pointers, 0.74 * outline))));
	COLOR = vec4(ink, COLOR.a * alpha);
}
