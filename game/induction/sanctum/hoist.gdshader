shader_type spatial;
render_mode unshaded, shadows_disabled;

// A single surface for the fixed frame, both drums, four rope spans and the
// deck inlay. All transforms are in the raised deck's coordinate system.
uniform mat4 deck_pose;
uniform float drum_angle = 0.0;
uniform float tension : hint_range(0.0, 1.0) = 0.0;
uniform float travel : hint_range(0.0, 1.0) = 0.0;
uniform bool latched = false;
uniform sampler2D wear : filter_linear_mipmap, repeat_enable;
varying vec3 rest;
varying float finish;
varying float spindle;
varying vec2 rake;

void vertex() {
	rest = VERTEX;
	float code = floor(UV.x * 32.0);
	float group = floor(code * 0.125);
	finish = code - group * 8.0;
	spindle = 0.0;
	rake = vec2(0.0);
	if (group == 1.0) {
		// The two capstans rotate in opposite directions about vertical shafts.
		spindle = 1.0;
		float side = sign(rest.x);
		vec2 axis = vec2(side * 2.30, 0.0);
		float c = cos(drum_angle);
		float s = side * sin(drum_angle);
		mat2 turn = mat2(vec2(c, s), vec2(-s, c));
		VERTEX.xz = axis + turn * (rest.xz - axis);
		NORMAL.xz = turn * NORMAL.xz;
		rake = (VERTEX.xz - axis) * vec2(side, 1.0);
	} else if (group == 2.0) {
		// Only the lower ring follows the tilting deck. The upper ring
		// remains tangent to the fairlead, even on a checkpoint snap.
		if (rest.y < 0.0) {
			VERTEX = (deck_pose * vec4(rest, 1.0)).xyz;
		}
	} else if (group == 3.0) {
		VERTEX = (deck_pose * vec4(rest, 1.0)).xyz;
		NORMAL = mat3(deck_pose) * NORMAL;
	}
}

void fragment() {
	// Keep the undercroft readable without spending another positional
	// light. Broad bands of cold sky and hot brass follow the cast facets.
	float scuff = texture(wear, (rest.xz + rest.y * vec2(0.59, 0.41)) * 0.91).r;
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float top = clamp(dot(NORMAL, VIEW_MATRIX[1].xyz), 0.0, 1.0);
	float glint = smoothstep(0.23, 0.83, reflect(-VIEW, NORMAL).y);
	vec3 steel = vec3(0.11, 0.16, 0.22);
	vec3 metal = mix(steel * 0.61, vec3(0.55, 0.326, 0.17), step(0.5, finish));
	metal = mix(metal, vec3(0.88, 0.655, 0.399), step(1.5, finish));
	metal = mix(metal, steel * 2.14, step(4.5, finish));
	metal *= (0.63 + 0.65 * scuff) * (0.50 + top * 0.33 + 0.25 * glint);
	metal += vec3(0.17, 0.24, 0.29) * rim * rim;
	// Engrave the original surface in drum space so the index and wear
	// rotate with the teeth. The glancing light stays fixed to the building.
	vec2 radial = vec2(abs(rest.x) - 2.30, rest.z);
	float r = length(radial);
	float aa = clamp(fwidth(r), 0.002, 0.023);
	if (spindle > 0.5 && top > 0.7) {
		float tick = abs(fract(atan(radial.y, abs(radial.x) + 0.0001) * 3.81972 + 0.5) - 0.5);
		float notch = (1.0 - smoothstep(0.065, 0.17, tick)) * smoothstep(0.455, 0.49, r);
		float groove = 1.0 - smoothstep(0.005, 0.012 + aa, abs(r - 0.451));
		float lip = 1.0 - smoothstep(0.006, 0.019 + aa, abs(r - 0.546));
		float shine = smoothstep(0.82, 1.0, abs(dot(rake / max(r, 0.001), vec2(0.89, 0.456))));
		metal *= 1.0 - 0.60 * notch - 0.49 * groove;
		metal += vec3(0.32, 0.263, 0.166) * (shine * 0.69 + lip);
	}

	// The first pulse sweeps from the southern approach to the north bank
	// during wind-up. The second one follows actual travel. Cyan appears
	// only once the navigation link can be crossed.
	float line = (3.0 - rest.z) / 6.0;
	float ignition = tension * 1.18 - line;
	float live = mix(smoothstep(0.0, 0.17, ignition), smoothstep(0.0, 0.22, tension), spindle);
	float pulse = 1.0 - smoothstep(0.01, 0.22, abs(travel * 1.5 - 0.25 - line));
	float blink = 1.0 - smoothstep(0.0, 0.17, abs(ignition - 0.10));
	float strike = max(pulse * tension, blink * live) * (1.0 - 0.78 * spindle);
	vec3 lamp = vec3(0.25, 0.099, 0.028);
	if (latched) {
		lamp = finish > 3.5 ? vec3(0.48, 0.97, 1.0) : vec3(0.92, 0.54, 0.21);
	} else {
		vec3 amber = finish > 3.5 ? vec3(1.0, 0.93, 0.73) : vec3(0.92, 0.56, 0.216);
		lamp = mix(lamp, amber, live) + strike * vec3(0.12, 0.28, 0.31);
		metal += strike * vec3(0.17, 0.088, 0.027);
	}
	ALBEDO = abs(finish - 3.5) < 0.8 ? lamp : metal;
}
