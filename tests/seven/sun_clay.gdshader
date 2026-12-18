shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

#include "res://game/greyline/nave/daybreak.gdshaderinc"

uniform int surface : hint_enum("Stone", "Window", "Runner", "Steel", "Porcelain", "Metal", "Grey") = 0;
uniform bool relay_window = true;

varying vec3 p;
varying vec3 n;

void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 eye = normalize(CAMERA_POSITION_WORLD - p);
	vec3 normal = normalize(n);
	normal *= sign(dot(eye, normal));
	float up = max(0.0, normal.y);
	float key = relay_window ? relay_sun(p) : 0.0;
	float diffuse = clamp(dot(normal, normalize(RELAY_TO_WINDOW)), 0.0, 1.0);
	vec2 pane = relay_pane(p);
	float split = relay_bars(pane, clamp(length(fwidth(pane)), 0.12, 0.33));
	float entry = smoothstep(44.4, 46.7, p.z);
	float under = 0.62 + 0.38 * smoothstep(0.05, 1.5, p.y + up);
	float fill = (0.25 - entry * 0.12 + 0.06 * up + relay_spill(p)) * under;
	float grey = 0.49;
	if (surface == 2) {
		grey = 0.335;
	} else if (surface == 3) {
		grey = 0.31;
	} else if (surface == 4) {
		grey = 0.68;
	} else if (surface == 5) {
		grey = 0.66;
	} else if (surface == 6) {
		grey = 0.44;
	}
	grey *= 1.0 - 0.23 * entry;
	ALBEDO = vec3(grey);
	ROUGHNESS = surface == 4 ? 0.29 : 0.83;
	SPECULAR = 0.31;
	METALLIC = 0.0;
	float scatter = surface == 4 ? 1.07 : 1.77;
	EMISSION = vec3(grey * fill) + RELAY_SKY * min(grey, 0.48) * key * diffuse * (0.17 + scatter * split);
	if (surface == 1 && (abs(UV.x - 4.0) < 0.1 || abs(UV.x - 2.0) < 0.1)) {
		float section = p.x < 18.1 ? 1.0 - smoothstep(1.55, 2.7, abs(p.z - 39.5)) : 0.0;
		float gate = relay_bars(p.zy, clamp(length(fwidth(p.zy)), 0.055, 0.235));
		ALBEDO = vec3(0.13);
		EMISSION = vec3(0.26 + section * 0.49) * gate;
	} else if (surface == 5) {
		vec3 r = reflect(-eye, normal);
		float t = (p.x - 18.0) / max(0.015, -r.x);
		vec2 hit = p.zy + t * r.zy;
		vec2 radius = abs(hit - vec2(39.5, 7.84));
		float opening = (1.0 - smoothstep(2.0, 2.8, radius.x)) * (1.0 - smoothstep(2.2, 2.9, radius.y));
		float glazing = smoothstep(6.0, 7.0, hit.x) * (1.0 - smoothstep(44.0, 45.0, hit.x));
		glazing *= 1.0 - smoothstep(2.3, 2.75, radius.y);
		float glass = relay_bars(hit, 0.23);
		float wall = smoothstep(-0.32, 0.42, r.y) * (0.21 + 0.09 * smoothstep(0.35, 0.95, r.y));
		wall += 0.13 * pow(1.0 - max(dot(normal, eye), 0.0), 2.0);
		ALBEDO = vec3(0.32);
		METALLIC = 1.0;
		ROUGHNESS = 0.34;
		EMISSION = RELAY_SKY * (0.095 + wall + glazing * 0.27 * glass + key * opening * (0.12 + 0.36 * glass));
	}
}
