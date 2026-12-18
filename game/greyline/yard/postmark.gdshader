shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Every hard face has a constant finish index in UV.x. Each stamped assembly
// shares one draw for lacquer, metal, paper, wire seals and the signal glass.
uniform sampler2D tooth : filter_linear_mipmap, repeat_enable;
uniform vec4 lacquer : source_color = vec4(0.075, 0.24, 0.255, 1.0);
uniform vec4 brass : source_color = vec4(0.79, 0.53, 0.256, 1.0);
uniform vec4 ivory : source_color = vec4(0.97, 0.792, 0.53, 1.0);
uniform vec4 lamp : source_color = vec4(0.41, 0.934, 0.955, 1.0);
uniform vec2 points = vec2(0.0);
uniform float ready = 0.0;
uniform float express = 0.0;
uniform float delivered = 0.0;
uniform float trouble = 0.0;
varying vec2 drift;
varying vec3 finish;
varying vec3 glass;
varying float metal;
varying vec3 lens;

void vertex() {
	float zone = UV.x;
	drift = vec2(VERTEX.x * 0.6 + VERTEX.z * 0.77, VERTEX.y + VERTEX.z * 0.32);
	finish = vec3(0.082, 0.111, 0.13);
	metal = 0.75;
	glass = vec3(0.0);
	lens = vec3(0.0);
	if (zone > 7.5) {
		float open = ready;
		if (zone > 11.5) {
			open = points.x * points.y;
		} else if (zone > 10.5) {
			open = express;
			// The two 43 mm sidelights share finish 11 with the roof and tail.
			if (VERTEX.y > -0.24 && VERTEX.y < -0.18) {
				float x = VERTEX.x > 0.0 ? 0.040 - VERTEX.z : VERTEX.z - 0.031;
				lens = vec3(x / 0.343, (VERTEX.y + 0.207) / 0.0215, 1.0);
			}
		} else if (zone > 9.5) {
			open = points.y;
		} else if (zone > 8.5) {
			open = points.x;
		}
		vec3 lit = mix(vec3(1.0, 0.427, 0.067), lamp.rgb, open);
		lit = mix(lit, vec3(1.0, 0.065, 0.022), trouble);
		glass = mix(lit * (0.56 + open * 0.6), ivory.rgb * 1.3, delivered);
		metal = 0.12;
	} else if (zone > 5.5) {
		finish = vec3(0.52, 0.072, 0.038);
		metal = 0.12;
	} else if (zone > 4.5) {
		finish = vec3(0.43, 0.49, 0.50);
	} else if (zone > 3.5) {
		finish = ivory.rgb;
		metal = 0.0;
	} else if (zone > 2.5) {
		finish = lacquer.rgb;
		metal = 0.29;
	} else if (zone > 1.5) {
		finish = ivory.rgb;
	} else if (zone > 0.5) {
		finish = brass.rgb;
	}
}

void fragment() {
	float grain = texture(tooth, drift).r;
	float glaze = 1.0 - max(dot(NORMAL, VIEW), 0.0);
	ALBEDO = finish * (0.83 + grain * 0.43);
	METALLIC = metal;
	ROUGHNESS = 0.46 - metal * 0.22 + grain * 0.24;
	EMISSION = glass + finish * (0.075 + 0.23 * glaze * glaze);

	// Each red side plate covers two lengths of pressed signal glass.
	// Fade the ribs before the filament, leaving the original colour at range.
	vec2 pixel = fwidth(lens.xy);
	if (lens.z > 0.5) {
		float detail = 1.0 - smoothstep(0.22, 0.64, pixel.y);
		float rib = 1.0 - smoothstep(0.016, 0.051, pixel.x);
		float reed = fract(lens.x * 10.0) - 0.5;
		float vertical = abs(lens.y);
		float edge = smoothstep(0.59, 1.01, vertical);
		float tube = 1.0 - smoothstep(0.065, 0.44, vertical);
		float prism = 1.0 - smoothstep(0.30, 0.50, abs(reed));
		float glint = 1.0 - smoothstep(0.012, 0.15, abs(reed + 0.26 - 0.12 * glaze));
		float gap = abs(fract(lens.x + 0.5) - 0.5);
		float divider = smoothstep(0.015, 0.039, gap);
		float catch = 1.0 - smoothstep(0.026, 0.123, abs(lens.y - (0.55 - 0.2 * glaze)));
		float scale = 0.84 + 0.64 * tube - 0.54 * edge + 0.32 * (prism - 0.8) * rib;
		// Keep the facet valleys and coloured core through the bright
		// running and delivery states, even under the phone's tone curve.
		float drive = max(max(glass.r, glass.g), glass.b);
		float density = 1.0 - 0.28 * smoothstep(0.57, 1.17, drive);
		vec3 glow = glass * (scale * density) + vec3(0.78, 0.86, 0.97) *
				(0.08 * tube + 0.30 * catch + 0.14 * glint * rib);
		float clip = (1.0 - smoothstep(0.003, 0.010, abs(gap - 0.015))) * (1.0 - edge);
		vec3 clamp_iron = brass.rgb * (0.048 + 0.45 * clip + catch * 0.32);
		EMISSION = mix(EMISSION, mix(clamp_iron, glow, divider), detail);
		ROUGHNESS = mix(ROUGHNESS, 0.21 + 0.11 * grain, detail);
	}
}
