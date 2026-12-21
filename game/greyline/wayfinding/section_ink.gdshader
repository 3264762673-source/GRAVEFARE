shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, specular_disabled;

// This is a scale drawing. Use a fixed key in map space for legible facets
// while the section rotates. It never samples the player's lights or sky.
uniform sampler2D plate : filter_linear_mipmap, repeat_enable;
uniform int cast_kind = 0;
varying vec3 lacquer;
varying vec2 local_m;
varying vec2 half_size;
uniform float floor_y = 0.0;
varying vec3 place;
varying vec3 face;
varying float kind;
varying float relative;
varying float edge;

void vertex() {
	vec3 at = VERTEX;
	if (cast_kind == 0 && VERTEX.y > 0.49) {
		at.xz = sign(VERTEX.xz) * 0.5;
	}
	vec3 p = (MODEL_MATRIX * vec4(at, 1.0)).xyz;
	// Keep the lip the same width on a 50 m retaining wall and a crate.
	if (cast_kind == 0 && UV.y > 0.8) {
		if (VERTEX.y > 0.49) {
			p -= normalize(MODEL_MATRIX[0].xyz) * sign(VERTEX.x) * min(0.13, length(MODEL_MATRIX[0].xyz) * 0.16);
			p -= normalize(MODEL_MATRIX[2].xyz) * sign(VERTEX.z) * min(0.13, length(MODEL_MATRIX[2].xyz) * 0.16);
		} else {
			p += MODEL_MATRIX[1].xyz * (0.25 - min(0.25, 0.14 / length(MODEL_MATRIX[1].xyz)));
		}
	}
	half_size = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[2].xyz)) * 0.5;
	local_m = at.xz * half_size * 2.0;
	lacquer = INSTANCE_CUSTOM.gba;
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
	if (cast_kind > 0 && cast_kind < 4) {
		// The rail meshes already include the spur, sleepers and bridge gap.
		ink = cast_kind == 1 ? vec3(0.079, 0.123, 0.155) :
				(cast_kind == 2 ? vec3(0.32, 0.31, 0.29) : vec3(0.83, 0.80, 0.66));
	} else if (cast_kind == 0 && lacquer.r > 0.01) {
		ink = lacquer * (edge > 1.9 ? 1.10 : (edge > 1.1 ? 1.30 : 0.72));
		light = 0.89 + 0.11 * key;
	} else if (edge > 1.9 || cast_kind == 4) {
		vec2 margin = half_size - abs(local_m);
		float lip = min(margin.x, margin.y);
		float grain = dot(texture(plate, place.xz / 6.0).rgb, vec3(0.28, 0.58, 0.14));
		if (kind < 0.30 || cast_kind == 4) {
			vec2 tiles = place.xz / vec2(3.2, 2.4);
			tiles.x += 0.5 * mod(floor(tiles.y), 2.0);
			vec2 rule = abs(fract(tiles - 0.5) - 0.5) / max(fwidth(place.xz / vec2(3.2, 2.4)), vec2(0.001));
			float seam = 1.0 - smoothstep(0.05, 0.82, min(rule.x, rule.y));
			float deck = clamp(0.38 + relative * 0.13, 0.0, 1.0);
			ink = mix(vec3(0.123, 0.199, 0.254), vec3(0.33, 0.504, 0.529), deck);
			ink += (grain - 0.4) * 0.29 - seam * 0.061;
			if (cast_kind == 0 && kind > 0.1) {
				// Brushed steel treads and interrupted brass safety edges.
				float tread = 0.5 + 0.5 * cos(local_m.y * 8.5);
				ink = vec3(0.31, 0.47, 0.53) + tread * 0.12 + (grain - 0.4) * 0.19;
				float band = 1.0 - smoothstep(0.31, 0.47, margin.x);
				float dash = smoothstep(-0.35, 0.35, cos(local_m.y * 4.0 + local_m.x * 2.0));
				ink = mix(ink, mix(vec3(0.11, 0.19, 0.24), vec3(0.92, 0.73, 0.42), dash), band);
			} else if (cast_kind == 0 && kind > 0.04) {
				ink += vec3(0.035, 0.075, 0.078);
				ink = mix(ink, vec3(0.60, 0.74, 0.73), 1.0 - smoothstep(0.18, 0.32, lip));
			}
		} else {
			ink = kind < 0.67 ? vec3(0.41, 0.53, 0.59) : vec3(0.59, 0.71, 0.75);
			ink += (grain - 0.4) * 0.21;
			ink -= 0.13 * (1.0 - smoothstep(0.03, 0.13, abs(lip - 0.29)));
		}
	} else if (edge > 1.1) {
		ink = kind < 0.30 ? vec3(0.46, 0.61, 0.66) : vec3(0.78, 0.90, 0.93);
	} else {
		ink = mix(vec3(0.067, 0.112, 0.152), vec3(0.24, 0.38, 0.45), key);
		ink *= 0.65 + 0.35 * edge;
	}
	ink *= 1.0 - 0.54 * smoothstep(2.5, 7.0, -relative);
	ALBEDO = ink * light;
}
