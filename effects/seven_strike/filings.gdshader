shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled, skip_vertex_transform;

// One fixed batch. Each consecutive pair of U units identifies the pin or
// one of three hot trails or a folded chip. Both ends of a chip occupy their actual view depth.
uniform vec3 timing; // normalised age, energy, metal
// Preserve world-space flight independently of the articulated mark.
uniform vec3 contact;
uniform mat3 ejection;
uniform bool enamel = false;
uniform bool breakaway = false;
varying vec2 local;
varying float gleam;
varying float chip;
varying float gain;

vec3 flight(vec3 launch, float t, vec3 fall) {
	// Under drag, the sharpest separation happens during the initial
	// contact. Let gravity pull each tail down in world space.
	float travel = t * (2.0 - t);
	return launch * travel + fall * (0.091 * t * t);
}

void vertex() {
	float slot = floor(UV.x * 0.5);
	chip = slot;
	local = vec2(UV.x - 2.0 * slot, UV.y) * 2.0 - 1.0;
	float age = timing.x;
	float scale = length(MODELVIEW_MATRIX[0].xyz);
	vec3 eye = MODELVIEW_MATRIX[3].xyz;
	float pixel = 2.0 * max(0.0, -eye.z) / max(1.0, VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]));
	gain = timing.y;
	gleam = 0.0;
	if (slot < 0.5) {
		float radius = max(0.053 * scale, min(pixel * 1.52, 0.062));
		// A shallow sheared facet follows the real plate tangent, with
		// a constant subpixel floor for a steep or distant contact.
		vec2 tangent = MODELVIEW_MATRIX[0].xy;
		vec2 axis = dot(tangent, tangent) > 0.00001 ? normalize(tangent) : vec2(1.0, 0.0);
		float width = max(radius * 0.58, min(0.019, pixel * 1.07));
		vec2 facet = axis * local.x * radius * (1.16 + 0.31 * timing.z);
		facet += vec2(-axis.y, axis.x) * local.y * width;
		eye.xy += facet * (1.0 - 0.43 * age);
		gain *= 1.0 - smoothstep(0.04, 0.48, age);
	} else {
		// Eject an irregular fan. The short hot trails shear away first,
		// followed by broader facets tumbling on skewed local axes.
		mat3 axes = mat3(VIEW_MATRIX) * ejection;
		eye = (VIEW_MATRIX * vec4(contact, 1.0)).xyz + axes[2] * 0.048;
		float hardness = enamel ? 0.82 : timing.z;
		float force = scale * (breakaway ? 1.23 : 1.0);
		vec3 fall = -VIEW_MATRIX[1].xyz * force;
		gain *= hardness * smoothstep(0.36, 0.74, -eye.z);
		if (slot < 3.5) {
			vec3 launch = slot < 1.5 ? vec3(0.48, 0.081, 0.205)
					: (slot < 2.5 ? vec3(-0.32, 0.26, 0.249) : vec3(0.161, -0.237, 0.186));
			vec3 drift = axes * launch * force;
			float t = clamp(age - 0.023 * (slot - 1.0), 0.0, 1.0);
			float head = min(1.0, t + 0.144);
			float root = max(0.0, head - mix(0.164, 0.044, t));
			vec3 a = eye + flight(drift, root, fall);
			vec3 b = eye + flight(drift, head, fall);
			vec2 line = b.xy / max(0.04, -b.z) - a.xy / max(0.04, -a.z);
			float extent = dot(line, line);
			vec2 axis = extent > 0.00000001 ? normalize(line) : vec2(1.0, 0.0);
			eye = mix(a, b, UV.y);
			float width = max(0.0094 * scale, min(0.018, pixel * 1.10));
			eye.xy += vec2(axis.y, -axis.x) * local.x * width;
			gain *= (1.0 - smoothstep(0.49, 0.985, t)) * 1.31;
			gain *= smoothstep(0.13, 0.36, min(-a.z, -b.z));
		} else {
			float i = slot - 4.0;
			vec3 impulse = i < 0.5 ? vec3(-0.40, -0.102, 0.209)
					: (i < 1.5 ? vec3(0.105, 0.376, 0.244) : vec3(0.304, -0.085, 0.344));
			vec3 drift = axes * impulse * force;
			float t = clamp(age * 0.87 + 0.095 - 0.021 * i, 0.0, 1.0);
			eye += flight(drift, t, fall);
			// The central crease protrudes from the two cut faces. They turn
			// past the same imaginary work light at different times.
			vec3 tangent = normalize(axes * vec3(impulse.xy, 0.117));
			vec3 left = normalize(cross(tangent, axes[2]));
			vec3 up = cross(left, tangent);
			float phase = t * (6.73 + 1.04 * i) - 1.16 + i * 2.82;
			vec3 side = left * cos(phase) + up * sin(phase);
			vec3 plate = cross(tangent, side);
			float taper = mix(0.88, 0.42, UV.y);
			float size = max(0.034 * scale, min(pixel * 1.72, 0.053));
			eye += size * (tangent * local.y + side * local.x * taper
					+ plate * (0.36 - 0.36 * abs(local.x)));
			gleam = dot(plate, axes * vec3(-0.14, 0.54, 0.83));
			float enter = smoothstep(0.0, 0.17, t);
			gain *= enter * (1.0 - smoothstep(0.64, 0.96, t));
			gain *= smoothstep(0.20, 0.42, -eye.z);
		}
	}
	VERTEX = gain < 0.001 ? vec3(0.0, 0.0, -1.0) : eye;
}

void fragment() {
	vec3 light;
	if (chip < 0.5) {
		float pin = 1.0 - smoothstep(0.0, 1.0, dot(local, local));
		float cut = abs(local.y + local.x * (0.31 - 0.28 * abs(local.x)));
		float slit = 1.0 - smoothstep(0.062, 0.49, cut);
		vec3 base = mix(vec3(0.65, 0.18, 0.047), vec3(0.78, 0.49, 0.17), timing.z);
		light = (base + vec3(0.43, 0.40, 0.29) * slit) * pin;
	} else if (chip < 3.5) {
		float trail = 1.0 - smoothstep(0.12, 1.0, abs(local.x));
		float tip = smoothstep(-1.0, 0.73, local.y);
		float heat = (0.18 + 0.82 * tip) * (1.0 - 0.65 * timing.x);
		light = mix(vec3(1.0, 0.32, 0.081), vec3(1.0, 0.93, 0.68), heat);
		if (enamel) {
			light = mix(vec3(0.07, 0.46, 0.77), vec3(0.72, 1.0, 1.0), heat);
		}
		light *= trail * (0.22 + 0.78 * tip) * (1.0 - smoothstep(0.73, 1.0, local.y));
	} else {
		float glint = smoothstep(0.50, 0.97, abs(gleam + 0.17 * sign(local.x)));
		float lip = 1.0 - smoothstep(0.18, 0.51, abs(local.x));
		float break_line = abs(local.x + local.y * 0.29) + abs(local.y) * 0.37;
		float cut = 1.0 - smoothstep(0.64, 1.01, break_line);
		vec3 bronze = mix(vec3(0.46, 0.16, 0.039), vec3(1.0, 0.85, 0.56), glint);
		vec3 glass = mix(vec3(0.048, 0.235, 0.45), vec3(0.63, 0.95, 1.0), glint);
		light = (enamel ? glass : bronze) * (0.80 + 0.63 * lip) * cut;
	}
	vec2 centre = (SCREEN_UV - 0.5) * vec2(VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, 1.0);
	float clear = smoothstep(0.005, 0.036, length(centre));
	ALBEDO = light * gain * mix(0.48, 1.0, clear);
	ALPHA = 1.0;
}
