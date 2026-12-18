shader_type canvas_item;
render_mode unshaded;

uniform vec4 brass : source_color = vec4(1.0, 0.76, 0.42, 1.0);
uniform float edge_shade : hint_range(0.0, 0.55) = 0.34;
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
	// Keep the split ring visible after a mobile browser fits a cutout.
	// Do not widen the four sight leaves or encroach on the clear centre.
	float ring_line = max(line, px * 0.70);
	float aperture = 0.373 + (1.0 - COLOR.a) * 0.032;

	// Split the copper ring at each axis and leave the action in the middle clear.
	float gap = smoothstep(0.017 - aa, 0.017 + aa, min(p.x, p.y));
	float rim = stroke(r - aperture, ring_line, aa) * gap;
	float inset = stroke(r - aperture + 0.011, ring_line * 1.4, aa);
	inset *= smoothstep(0.76, 0.78, max(p.x, p.y) / aperture) * gap;

	// Paired diamond inlays and three incisions on each side echo the winch.
	float diamond = abs(p.x - aperture) + p.y;
	float seal = stroke(diamond - 0.0105, line * 1.35, aa);
	float cuts = stroke(p.y - 0.042, line, aa) + stroke(p.y - 0.060, line, aa)
			+ stroke(p.y - 0.078, line, aa);
	cuts *= stroke(r - aperture + 0.021, 0.010 - 0.07 * p.y, aa);
	float engraving = max(max(0.58 * rim, 0.72 * inset), max(seal, cuts));
	// The centre dot belongs to the gameplay HUD. Surround it with four
	// floating strokes and let only the perimeter acknowledge contact.
	float longest = max(p.x, p.y);
	float shortest = min(p.x, p.y);
	float join = 0.036 + 0.024 * (1.0 - COLOR.a);
	float leaf = stroke(longest - join - 0.012, 0.012, aa);
	float taper = mix(0.75, 1.86, smoothstep(join, join + 0.024, longest));
	float pointers = stroke(shortest, line * taper, aa) * leaf;
	float enamel = stroke(shortest, line * taper + px, aa) * leaf;
	float spark = smoothstep(0.0, 0.65, contact) * smoothstep(0.66, 1.0, longest / aperture);
	float tracer = stroke(r - aperture + 0.036 - 0.021 * contact, line * 1.45, aa);
	float response = tracer * spark * (1.0 - smoothstep(0.075, 0.125, shortest));
	engraving = max(engraving, pointers);
	float shade = edge_shade * smoothstep(aperture - 0.020, aperture + 0.15, r);
	// Coverage already controls opacity. Preserve the hue on thin engravings.
	vec3 ink = mix(vec3(0.012, 0.026, 0.043), brass.rgb, min(1.0, 1.40 * engraving));
	ink = mix(ink, vec3(0.39, 0.94, 1.0), response);
	COLOR = vec4(ink, COLOR.a * max(max(shade, 0.69 * enamel), max(response, engraving * brass.a)));
}
