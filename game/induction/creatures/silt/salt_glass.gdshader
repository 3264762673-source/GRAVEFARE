shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

#include "res://game/seven/alloy/hide.gdshaderinc"
#include "res://game/induction/creatures/shell_hinge.gdshaderinc"

// One opaque pass. x pressure, y paired jaw opening, z impact, w pilot flame.
// The reference vertices are in bind-pose centimetres on all four rigs.
uniform vec4 bellows = vec4(0.0, 0.0, 0.0, 1.0);
uniform float weathering : hint_range(0.0, 1.0, 0.05) = 0.86;
varying vec3 rest;

void vertex() {
	rest = VERTEX;
	// Each pin is rigid. Only the free plates have a signed lever in UV.y.
	float deflection = UV.y * bellows.y;
	float c = cos(deflection);
	float s = sin(deflection);
	mat2 turn = mat2(vec2(c, s), vec2(-s, c));
	VERTEX.xy = UV2 + turn * (VERTEX.xy - UV2);
	NORMAL.xy = turn * NORMAL.xy;
	// Sample the same room as the carapace after the cheek has moved.
	shell_light = alloy_sample((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

float grain(vec2 p) {
	vec2 cell = floor(p);
	vec2 t = fract(p);
	t = t * t * (3.0 - 2.0 * t);
	vec4 h = fract(dot(cell, vec2(0.103, 0.177)) + vec4(0.0, 0.103, 0.177, 0.28));
	h = fract(h * h * (57.0 + h));
	return mix(mix(h.x, h.y, t.x), mix(h.z, h.w, t.x), t.y);
}

void fragment() {
	vec3 tint = OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2));
	float metal = 1.0 - smoothstep(0.15, 0.89, UV.x);
	float glass = smoothstep(2.36, 2.96, UV.x);
	float salt = smoothstep(1.36, 1.94, UV.x) * (1.0 - glass);
	// Tide marks and pits stay attached to the plates, and fade before
	// their projected spacing falls below two pixels on the phone.
	vec2 p = rest.xy + vec2(-0.32, 0.46) * rest.z;
	float cell = max(fwidth(p.x), fwidth(p.y));
	float detail = (1.0 - smoothstep(0.2, 1.02, cell)) * weathering * (1.0 - glass);
	float mineral = grain(p * 1.23);
	float contour = sin(p.y * 1.81 + p.x * 0.34 + sin(p.x * 0.89) + mineral * 1.43);
	float patina = smoothstep(0.88, 0.99, contour) * detail;
	float pitting = smoothstep(0.68, 0.93, mineral) * detail;
	float rim = 1.0 - max(0.0, dot(NORMAL, VIEW));
	float fresnel = rim * rim;
	ALBEDO = mix(tint, vec3(0.84, 0.66, 0.41), patina * (0.24 + metal * 0.21));
	ALBEDO *= 1.0 - pitting * 0.53 + (mineral - 0.5) * detail * 0.29;
	ALBEDO *= 1.0 - glass * (1.0 - bellows.w) * 0.89;
	ROUGHNESS = clamp(COLOR.a + 0.29 * pitting - glass * 0.07 + patina * 0.18, 0.16, 0.79);
	METALLIC = 0.09 + metal * 0.56;
	vec3 ice = mix(tint, vec3(0.67, 0.86, 0.89), 0.42);
	EMISSION = ALBEDO * (0.118 + fresnel * 0.16);
	if (alloy_region != 0 && glass < 1.0) {
		// In the pocket behind the brow, the socket reads darker than
		// the bevel. Leave the mineral ends and signal glass independent.
		mat3 to_world = mat3(INV_VIEW_MATRIX);
		vec3 n = to_world * NORMAL;
		vec3 v = to_world * VIEW;
		float polished = 1.0 - smoothstep(0.31, 0.63, ROUGHNESS);
		float lip = metal * polished;
		vec3 wrap = alloy_shell(shell_light, n, v, ALBEDO, ROUGHNESS);
		float crown = smoothstep(0.26, 0.92, reflect(-v, n).y);
		vec3 arch = vec3(0.09, 0.14, 0.21) * crown * (0.32 + lip);
		EMISSION += (wrap * 0.74 + arch * 0.67) * (1.0 - glass) * (1.0 - 0.52 * salt);
	}
	EMISSION += ice * salt * (fresnel * 0.53 + bellows.x * 0.16);
	EMISSION += tint * glass * bellows.w * (0.37 + 0.60 * bellows.x + 0.17 * fresnel);
	// Concentric Fresnel cuts keep a hard centre and darker edge in close-up.
	// Fade the engravings when a lamp subtends only a few screen pixels.
	float lens_detail = 1.0 - smoothstep(0.09, 0.37, length(fwidth(UV2)));
	if (UV.x > 3.5) {
		float r = length(UV2);
		float filament = 1.0 - smoothstep(0.05, 0.37 + 0.08 * bellows.x, r);
		float ring = 1.0 - smoothstep(0.016, 0.094, abs(r - 0.59));
		float glint = 1.0 - smoothstep(0.03, 0.17, length((UV2 - vec2(-0.32, 0.38)) * vec2(0.6, 1.1)));
		float polish = (0.87 - 0.76 * smoothstep(0.36, 0.95, r)) + ring * 0.57;
		ALBEDO *= mix(0.48, 0.29 * polish, lens_detail);
		EMISSION = tint * bellows.w * mix(0.81, polish, lens_detail) * (0.73 + bellows.x * 0.52);
		EMISSION += vec3(1.0, 0.84, 0.5) * filament * bellows.w * 0.89;
		EMISSION += vec3(0.86, 0.94, 1.0) * (0.67 * glint * lens_detail * bellows.w + 0.12 * fresnel);
	}
	EMISSION += vec3(0.92, 0.54, 0.31) * bellows.z * (0.21 + 0.30 * fresnel);
	EMISSION += shell_rim(rim);
	alloy_trace(ALBEDO, EMISSION, SPECULAR);
}
