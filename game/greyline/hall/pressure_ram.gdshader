shader_type spatial;
render_mode cull_back, depth_draw_opaque, diffuse_lambert, specular_schlick_ggx;

#include "res://game/greyline/hall/kiln_light.gdshaderinc"

uniform sampler2D iron : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D pit : filter_linear_mipmap, repeat_enable;
uniform sampler2D tide : filter_linear_mipmap, repeat_enable;
uniform vec2 tilt = vec2(1.0, 0.0);
uniform float quench : hint_range(0.0, 1.0) = 0.0;
uniform bool economy = false;

varying vec3 position_ws;
varying vec3 normal_ws;
varying vec3 pigment;
varying vec2 grain;
varying float gloss;
varying float shelter;

const float EXTENDED = 4.09;
const float NECK = 0.18;
const float LOWER = 0.435;
const float MIDDLE = 0.725;

void vertex() {
	// PressureHall measures the intersection between the piston axis and
	// the live plate. Only the tubes grow. Seals and ferrules translate by
	// their seat displacement, with all offsets and wall thickness in metres.
	float lift = max(0.02, length(MODEL_MATRIX[1].xyz));
	float part = floor(UV.x / 16.0);
	float finish = mod(UV.x, 16.0);
	float base = LOWER * (lift - NECK);
	float travel = lift - EXTENDED;
	float offset = min(0.0, base - 0.30);
	if (part > 1.5) {
		offset = travel * LOWER;
	}
	if (part > 2.5) {
		offset = travel * MIDDLE;
	}
	if (part > 3.5) {
		offset = travel;
	}
	vec3 rest = vec3(VERTEX.x, VERTEX.y * EXTENDED, VERTEX.z);
	float y = rest.y + offset;
	if (part > 4.5) {
		// The guide shoe pivots about the point seated in the plate.
		mat2 roll = mat2(tilt, vec2(-tilt.y, tilt.x));
		vec2 shoe = roll * vec2(rest.x, rest.y - EXTENDED);
		VERTEX.x = shoe.x;
		y = lift + shoe.y;
		NORMAL.xy = roll * NORMAL.xy;
	} else if (rest.y < 0.0001) {
		y = -0.006;
	}
	// Leave a six-millimetre buried return. No skirt can project into an
	// adjacent room or produce a coplanar patch on the damp floor.
	VERTEX.y = max(y, -0.006) / lift;
	NORMAL = normalize(NORMAL * vec3(1.0, lift, 1.0));
	normal_ws = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	position_ws = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	pigment = vec3(0.035, 0.050, 0.065);
	gloss = 0.38;
	if (finish > 7.5) {
		pigment = vec3(0.36, 0.115, 0.071);
		gloss = 0.59;
	} else if (finish > 3.5) {
		pigment = vec3(0.39, 0.42, 0.45);
		gloss = 1.0;
	} else if (finish > 2.5) {
		pigment = vec3(0.60, 0.326, 0.128);
		gloss = 0.90;
	} else if (finish > 0.5) {
		pigment = vec3(0.122, 0.156, 0.193);
		gloss = 0.72;
	}
	// Use the metal's own coordinates so grit never slides over a moving seal.
	float seam = part > 4.5 ? rest.y : max(y, -0.006) - offset;
	grain = vec2(rest.x - rest.z * 0.74, seam + 0.29 * rest.x + 0.36 * rest.z) * 2.1;
	shelter = UV.y * mix(0.38, 1.0, smoothstep(0.0, 0.16, y));
}

void fragment() {
	vec3 n = normalize(normal_ws);
	vec3 view = normalize(CAMERA_POSITION_WORLD - position_ws);
	vec3 bounce = reflect(-view, n);
	vec3 grit = texture(iron, grain).rgb;
	float rough = clamp(0.49 + 2.96 * (texture(pit, grain * 0.57).r - 0.693), 0.0, 1.0);
	float humidity = texture(tide, grain * 0.24).r;
	float oxide = smoothstep(0.55, 0.91, humidity + 0.23 * rough);
	vec3 metal = pigment * (0.29 + grit.g * 1.07 + rough * 0.61);
	metal = mix(metal, metal * vec3(1.22, 0.78, 0.59), oxide * 0.6);
	vec3 key = normalize(vec3(0.77, 0.69, 0.4));
	float incidence = dot(n, key);
	float shade = 1.0 - smoothstep(-0.65, 0.38, incidence);
	vec3 fill = vec3(0.83, 0.925, 1.10) * (0.5 + 0.14 * shade + 0.4 * max(incidence, 0.0));
	vec3 furnace = mix(vec3(0.99, 0.315, 0.07), vec3(0.27, 0.72, 0.91), quench);
	vec3 hearth = normalize(vec3(18.0, 5.47, 14.0) - position_ws);
	fill += furnace * (0.08 + 0.21 * max(dot(n, hearth), 0.0));
	float window = 1.0 - smoothstep(0.01, 0.22, abs(bounce.y - 0.465));
	float rim = 1.0 - max(0.0, dot(view, n));
	float shine = pow(max(0.0, dot(bounce, key)), 33.0);
	vec3 reflection = vec3(0.63, 0.78, 1.0) * (0.53 * shine + 0.22 * window + 0.16 * rim * rim);
	vec3 air = vec3(0.0);
	if (!economy) {
		air = vec3(0.13, 0.25, 0.34) * suspended_dust(position_ws, CAMERA_POSITION_WORLD);
		reflection += furnace * pow(max(0.0, dot(bounce, hearth)), 9.0) * 0.33;
	}
	ALBEDO = metal * (0.41 * shelter);
	METALLIC = 0.22 * gloss;
	ROUGHNESS = 0.20 + 0.54 * rough;
	EMISSION = (metal * fill + reflection * gloss * (1.31 - 0.93 * rough)) * (0.76 * shelter) + air;
}
