shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx;

uniform vec3 knots[13];
uniform float stroke;
uniform vec4 thread : source_color = vec4(0.894, 0.851, 0.749, 1.0);
uniform sampler2D twill : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
varying float fold_light;

void vertex() {
	int row = clamp(int(round(UV.y * 12.0)), 0, 12);
	vec3 along = normalize(knots[min(row + 1, 12)] - knots[max(row - 1, 0)]);
	vec3 across = normalize(vec3(1.0, 0.0, 0.0) - along * along.x);
	vec3 face = normalize(cross(across, along));
	// Torsion builds only below the hanging rail. The first row stays
	// locked inside both cuffs, including a reverse cut in a single draw.
	float twist = smoothstep(0.015, 1.0, UV.y) * (0.26 + 0.16 * sin(3.2 * stroke - 3.0 * UV.y));
	across = cos(twist) * across + sin(twist) * face;
	face = normalize(cross(across, along));
	float side = UV.x - 0.5;
	float phase = UV.x * 18.85 + 1.5 * UV.y - stroke * 2.5 * UV.y;
	float swell = 0.013 * (0.32 + UV.y);
	float crease = (sin(phase) + 0.3 * sin(phase * 2.0)) * swell;
	float notch = max(1.0 - abs(side) * 3.2, 0.0) * 0.13;
	float cut = max(UV.y - 0.57, 0.0) / 0.43;
	VERTEX = knots[row] + across * side * (0.31 + UV.y * 0.095);
	VERTEX += face * (crease + side * side * 0.065) - along * cut * (notch + abs(side) * 0.06);
	float slope = (cos(phase) + 0.60 * cos(phase * 2.0)) * swell * 49.5;
	NORMAL = normalize(face - across * (slope + 0.36 * side));
	fold_light = 0.85 + 0.15 * sin(phase);
}

float panel(vec2 point, vec2 half_extent, float soften) {
	vec2 offset = abs(point) - half_extent;
	return 1.0 - smoothstep(-soften, soften, max(offset.x, offset.y));
}

void fragment() {
	vec3 cloth = texture(twill, UV).rgb;
	float metal_thread = smoothstep(0.05, 0.34, cloth.r - 0.43 * cloth.b);
	float under_rail = smoothstep(0.017, 0.073, UV.y);
	// Sew each face in reading order. A gap separates the broken decks
	// and the lamp, even when the cloth folds over in an abrupt turn.
	vec2 p = (UV - vec2(0.5, 0.38)) * vec2(48.0, 120.0);
	p.x *= FRONT_FACING ? 1.0 : -1.0;
	p += vec2(20.0, 9.0);
	float width = clamp(0.44 * length(fwidth(p)), 0.21, 2.5);
	float west = panel(p - vec2(8.5, 5.5), vec2(6.5, 1.5), width);
	float east = panel(p - vec2(28.5, 11.5), vec2(9.5, 1.5), width);
	west *= 1.0 - smoothstep(19.0 - width, 19.0 + width, p.x + p.y);
	east *= smoothstep(32.0 - width, 32.0 + width, p.x + p.y);
	float posts = max(panel(p - vec2(5.0, 10.0), vec2(1.1, 4.0), width),
			panel(p - vec2(34.0, 14.0), vec2(1.1, 2.1), width));
	float lamp = 1.0 - smoothstep(2.0 - width, 2.0 + width, length(p - vec2(17.0, 8.5)));
	float weave = max(max(west, east), 0.75 * posts);
	float accent = max(metal_thread, weave);
	vec3 dye = mix(cloth * vec3(1.04, 1.03, 0.98), thread.rgb, weave);
	ALBEDO = mix(dye, vec3(1.0, 0.706, 0.396), lamp);
	ALBEDO *= fold_light * (0.58 + 0.42 * under_rail);
	ROUGHNESS = 0.94 - accent * 0.30;
	SPECULAR = 0.16 + 0.29 * accent;
	EMISSION = ALBEDO * (0.11 + 0.095 * accent + 0.14 * lamp);
}
