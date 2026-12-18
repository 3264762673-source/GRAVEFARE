shader_type canvas_item;
render_mode unshaded;

// The first manifest counts the people on the train. The punch is a
// separate animation so the last ticket already reads 48 on its way in.
uniform bool seven_aboard = false;
uniform float impression : hint_range(0., 1.) = 0.;

float bar(vec2 p, vec2 extent) {
	vec2 d = abs(p) - extent;
	return max(d.x, d.y);
}

void fragment() {
	vec2 q = (UV - .5) * vec2(168., -92.);
	float press = smoothstep(.34, .48, impression) * (1. - smoothstep(.48, .74, impression));
	q.y += press * 2.6;
	float aa = max(.6, fwidth(q.x) * .57);
	float face = max(bar(q, vec2(79., 42.)), dot(abs(q), vec2(1.)) - 116.);
	float four = min(bar(q - vec2(-19., 1.), vec2(3., 23.)), bar(q - vec2(-29., -4.), vec2(13., 3.)));
	four = min(four, bar(q - vec2(-39., 9.), vec2(3., 14.)));
	float eight = abs(bar(vec2(q.x - 12., abs(q.y) - 11.), vec2(11.))) - 2.95;
	float seven = min(bar(q - vec2(12., 21.), vec2(14., 3.)), bar(vec2(q.x - 14.5 - .42 * q.y, q.y + 1.), vec2(3.2, 23.)));
	float frame = abs(bar(q, vec2(74., 38.))) - 1.5;
	float hole = length(q - vec2(58., 0.));
	float etch = min(min(four, seven_aboard ? eight : seven), min(frame, abs(q.x - 38.) - 1.35));
	etch = min(etch, abs(hole - 11.) - 1.65);

	float swipe = abs(q.x + .41 * q.y - mix(-109., 131., impression));
	vec3 brass = mix(vec3(.65, .31, .09), vec3(1., .84, .42), .53 + q.y * .009);
	brass += .045 * cos(q.y * 1.71) + .23 * (1. - smoothstep(.0, 32., swipe));
	brass += .27 * (1. - smoothstep(.0, 1.8 + aa, abs(etch - 2.)));
	brass = mix(vec3(.035, .18, .17), brass, smoothstep(2. - aa, 2. + aa, abs(q.x + 61.)));
	brass = mix(vec3(.12, .055, .022), brass, smoothstep(-aa, aa, etch));
	brass += .42 * press * (1. - smoothstep(8., 18., hole));

	// The station behind the report is visible through the punched disc.
	float open = smoothstep(.46, .55, impression);
	float coverage = (1. - smoothstep(-aa, aa, face)) * mix(1., smoothstep(9. - aa, 9. + aa, hole), open);
	COLOR = vec4(COLOR.rgb * brass, COLOR.a * coverage);
}
