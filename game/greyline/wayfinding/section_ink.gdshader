shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, specular_disabled;

// This is a scale drawing. Use a fixed key in map space for legible facets
// while the section rotates. It never samples the player's lights or sky.
uniform float floor_y = 0.0;
varying vec3 place;
varying vec3 face;
varying float kind;
varying float relative;
varying float edge;

void vertex() {
	vec3 at = VERTEX;
	if (VERTEX.y > 0.49) {
		at.xz = sign(VERTEX.xz) * 0.5;
	}
	vec3 p = (MODEL_MATRIX * vec4(at, 1.0)).xyz;
	// Keep the lip the same width on a 50 m retaining wall and a crate.
	if (UV.y > 1.1 || (UV.y > 0.8 && UV.y < 1.05)) {
		if (VERTEX.y > 0.49) {
			p -= normalize(MODEL_MATRIX[0].xyz) * sign(VERTEX.x) * min(0.13, length(MODEL_MATRIX[0].xyz) * 0.16);
			p -= normalize(MODEL_MATRIX[2].xyz) * sign(VERTEX.z) * min(0.13, length(MODEL_MATRIX[2].xyz) * 0.16);
		} else {
			p += MODEL_MATRIX[1].xyz * (0.25 - min(0.25, 0.14 / length(MODEL_MATRIX[1].xyz)));
		}
	}
	place = p;
	kind = INSTANCE_CUSTOM.r;
	relative = p.y - floor_y;
	edge = UV.y;
	// Compress distant levels without flattening the local ramp. Tall walls
	// terminate at a common cut plane. The pin projection uses the same curve.
	float y = sign(relative) * (min(abs(relative), 2.8) + min(max(abs(relative) - 2.8, 0.0) * 0.21, 1.55));
	p.y = floor_y + y * 0.84;
	face = normalize((VIEW_MATRIX * vec4(normalize(MODEL_MATRIX[0].xyz) * NORMAL.x
			+ normalize(MODEL_MATRIX[1].xyz) * NORMAL.y + normalize(MODEL_MATRIX[2].xyz) * NORMAL.z, 0.0)).xyz);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(p, 1.0);
}

void fragment() {
	// Keep broad, walkable surfaces quiet and distinguish vertical cuts by
	// their light bevel and two different side values, including at low zoom.
	float key = clamp(dot(normalize(face), vec3(-0.55, 0.76, 0.34)), 0.0, 1.0);
	float light = 0.68 + 0.32 * key;
	vec3 ink;
	if (edge > 1.9) {
		if (kind < 0.30) {
			vec2 metres = place.xz / 3.0;
			vec2 rule = abs(fract(metres - 0.5) - 0.5) / max(fwidth(metres), vec2(0.001));
			float seam = 1.0 - smoothstep(0.08, 0.7, min(rule.x, rule.y));
			float deck = clamp(0.40 + relative * 0.14, 0.0, 1.0);
			ink = mix(vec3(0.118, 0.18, 0.226), vec3(0.30, 0.435, 0.491), deck);
			ink += vec3(0.048, 0.064, 0.067) * seam;
			if (kind > 0.10) {
				// Sloping treads catch the light at regular intervals.
				ink += vec3(0.14, 0.165, 0.17) * (0.67 + 0.33 * cos(place.y * 13.0));
			}
		} else {
			ink = kind < 0.67 ? vec3(0.43, 0.55, 0.60) : vec3(0.60, 0.73, 0.76);
		}
	} else if (edge > 1.1) {
		ink = kind < 0.30 ? vec3(0.42, 0.57, 0.63) : vec3(0.76, 0.88, 0.91);
	} else {
		ink = mix(vec3(0.052, 0.094, 0.14), vec3(0.24, 0.38, 0.45), key);
		ink *= 0.65 + 0.35 * edge;
	}
	ink *= 1.0 - 0.54 * smoothstep(2.5, 7.0, -relative);
	ALBEDO = ink * light;
}
