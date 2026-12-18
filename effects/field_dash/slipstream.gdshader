shader_type canvas_item;
render_mode unshaded;

// Each wing occupies a narrow strip of canvas. No scene texture or depth read.
uniform vec4 wind_color : source_color = vec4(0.63, 0.85, 1.0, 0.48);
uniform vec4 crest_color : source_color = vec4(1.0, 0.77, 0.38, 0.85);
uniform vec4 motion = vec4(0.0); // age fraction, opacity, lateral and forward travel
uniform bool perfect = false;
uniform bool reduced = false;

float line_mask(float d, float width, float aa) {
	return 1.0 - smoothstep(width - aa, width + aa, abs(d));
}

void fragment() {
	float side = SCREEN_UV.x < 0.5 ? -1.0 : 1.0;
	float x = side < 0.0 ? UV.x : 1.0 - UV.x;
	float y = (UV.y - 0.595) * 2.0;
	float t = motion.x;
	float fade = smoothstep(0.0, 0.1, UV.y) * (1.0 - smoothstep(0.84, 1.0, UV.y));
	fade *= 1.0 - smoothstep(0.72, 1.0, x);
	float aa = max(0.002, fwidth(x) * 0.7);
	vec4 ink = wind_color;
	if (perfect) {
		// A split brass hoop snaps inward, then a second, finer lip falls away.
		float bow = 0.20 + 0.45 * smoothstep(0.0, 0.22, t) - 0.37 * smoothstep(0.26, 1.0, t);
		float bend = x - bow + 0.48 * y * y;
		float cut = line_mask(bend, reduced ? 0.025 : 0.014, aa) * smoothstep(0.09, 0.13, abs(y));
		float seal = line_mask(abs(x - bow) + abs(y) - 0.087, 0.023, aa);
		if (!reduced) {
			float echo = line_mask(bend + 0.06 + 0.15 * t, 0.008, aa);
			cut = max(cut, echo * 0.53 * smoothstep(0.18, 0.26, abs(y)));
		}
		ink = crest_color;
		ink.rgb = mix(ink.rgb, vec3(1.0, 0.98, 0.83), seal);
		ink.a *= max(cut, seal);
	} else {
		// Project fixed lanes toward the centre. A backstep reverses their flow.
		float lane = y * (reduced ? 3.3 : 6.6) * (1.0 + 0.49 * x);
		float seed = fract(floor(lane) * 0.618 + side * 0.23);
		float travel = motion.w < -0.45 ? 1.0 - t : t;
		float head = 0.62 + 0.38 * seed - travel * (1.0 + 0.22 * seed);
		float tail = (x - head) / (0.28 + 0.34 * seed);
		float point = clamp(1.0 - abs(tail - 0.26), 0.0, 1.0);
		float streak = line_mask(fract(lane) - 0.5, (0.03 + 0.06 * seed) * point, fwidth(lane) * 0.58);
		float sweep = smoothstep(-0.24, 0.0, tail) * (1.0 - smoothstep(0.0, 1.0, tail));
		ink.a *= streak * sweep * clamp(0.80 + side * motion.z * 0.48, 0.32, 1.0);
	}
	COLOR = vec4(ink.rgb, ink.a * motion.y * fade);
}
