#include "res://game/greyline/hall/kiln_light.gdshaderinc"
#include "res://game/greyline/nave/daybreak.gdshaderinc"

// Region is bound on level entry. The two maps overlap in world space.
uniform int alloy_region : hint_enum("No room", "Nave", "Foundry") = 0;
uniform bool relay_window = true;
uniform int alloy_preview : hint_range(0, 9, 1) = 0;

// Sample on the animated vertices, once per view. RGB carries diffuse
// return, W the visible aperture. Surface roughness is evaluated separately
// so moving a joint changes the reflection without moving its wear.
vec4 alloy_sample(vec3 p) {
	vec3 bounce = vec3(0.0);
	float window = 0.0;
	if (alloy_region == 1) {
		float spine = 1.0 - smoothstep(3.6, 9.4, abs(p.x - 29.0));
		float door = smoothstep(39.2, 43.7, p.z);
		float sill = smoothstep(0.0, 1.88, p.y);
		float hall = smoothstep(17.0, 19.6, p.x) * (1.0 - smoothstep(40.4, 42.4, p.x));
		hall *= smoothstep(6.1, 8.2, p.z) * (1.0 - smoothstep(44.0, 45.8, p.z));
		vec3 corridor = vec3(0.060, 0.084, 0.113);
		vec3 aisle = mix(vec3(0.185, 0.139, 0.119), vec3(0.135, 0.182, 0.223), sill);
		bounce = mix(corridor, aisle, hall * (0.30 + 0.70 * spine) * (1.0 - door));
		bounce += vec3(0.052, 0.063, 0.072) * relay_spill(p);
		window = relay_sun(p) * hall;
		if (window > 0.0) {
			// Soften the same mullions as the carpet across a moving limb.
			window *= mix(0.66, 1.0, relay_bars(relay_pane(p), 0.17));
		}
	} else if (alloy_region == 2) {
		// The foundry has high roof strips, an upper steel walk and an
		// enclosed pump tunnel. The nave projection never enters this map.
		vec2 roof = roof_at(p);
		float track = min(abs(roof.x - 5.0), abs(roof.x - 29.7));
		float strip = 1.0 - smoothstep(1.34, 2.52, track);
		strip *= 1.0 - smoothstep(5.27, 6.38, abs(fract((roof.y - 2.0) / 16.0) - 0.5) * 16.0);
		float floor_gate = smoothstep(9.3, 11.4, p.z) * (1.0 - smoothstep(44.0, 46.8, p.z));
		float inside = smoothstep(0.0, 2.0, p.x) * (1.0 - smoothstep(32.1, 34.7, p.x));
		float deck = smoothstep(2.3, 5.5, p.y);
		float open = floor_gate * inside;
		vec3 iron = mix(vec3(0.208, 0.135, 0.088), vec3(0.147, 0.161, 0.18), deck);
		// Close pump walls return more of the cold spill than the open deck.
		bounce = mix(vec3(0.084, 0.108, 0.125), iron, open);
		window = strip * open;
	}
	return vec4(bounce, relay_window ? window : 0.0);
}

vec3 alloy_direction() {
	return alloy_region == 2 ? normalize(vec3(0.455, 1.0, -0.308)) : normalize(RELAY_TO_WINDOW);
}

// An angular rectangle stands in for the two high panes. A polished sample
// resolves the mullions. A wider rough lobe averages them into one glint.
// The rectangle remains fixed in the room while the reflection ray turns.
float alloy_glass(vec3 ray, vec3 toward, float rough) {
	vec3 right = normalize(cross(toward, vec3(0.0, 1.0, 0.0)));
	vec2 uv = abs(vec2(dot(ray, right), dot(ray, cross(right, toward))));
	float cone = 0.011 + rough * rough * 1.23;
	vec2 size = alloy_region == 2 ? vec2(0.16, 0.39) : vec2(0.205, 0.237);
	vec2 shape = 1.0 - smoothstep(size - cone * 0.72, size + cone, uv);
	float bars = min(min(uv.x, uv.y), abs(uv.x - size.x * 0.55));
	float frame = smoothstep(0.005, 0.012 + cone * 0.10, bars);
	float panes = mix(frame, 1.0, smoothstep(0.055, 0.235, rough));
	float peak = mix(0.74, 1.0, smoothstep(0.08, 0.27, rough)) / (1.0 + 3.25 * cone);
	return shape.x * shape.y * (0.34 + 0.66 * panes) * peak * smoothstep(0.26, 0.65, dot(ray, toward));
}

// Only the missing window and the room return are added here. Real local
// lamps, hand lighting and short combat lights keep the engine's BRDF.
vec3 alloy_return(vec4 room, vec3 n, vec3 v, vec3 pigment, float metal, float rough) {
	vec3 key = alloy_direction();
	float facing = dot(n, key);
	// Indirect light wraps around the plate away from the aperture.
	// The caller still occludes the return inside seams and joints.
	float shade = 1.0 - smoothstep(-0.64, 0.46, facing);
	float horizon = n.y * 0.26 + 0.74 + 0.34 * shade;
	vec3 light = room.rgb * pigment * horizon * (1.0 - 0.18 * metal);
	// A broad return from the roof keeps dark folds and brushed lips
	// separate when the pier hides the sun. Smooth steel resolves the
	// boundary above the arch. A dull surface only sees a soft gradient.
	vec3 ray = reflect(-v, n);
	float arch = smoothstep(0.18 - 0.91 * rough, 0.26 + 0.68 * rough, ray.y + 0.14 * abs(ray.x));
	arch *= 0.58 + 0.42 * max(ray.y, 0.0);
	vec3 finish = mix(vec3(0.57), pigment * 2.2, metal);
	light += room.rgb * finish * (0.165 + 0.095 * shade + 0.65 * arch);
	// A broad wall reflection also reaches the camera side of a cuff.
	// Dark paint still reflects the room colour at grazing angles.
	float wall = (0.34 + 0.66 * shade) * (1.0 - 0.64 * arch);
	light += room.rgb * (0.22 + 0.10 * metal) * wall;
	if (room.w > 0.0001) {
		float incidence = max(facing, 0.0);
		vec3 tint = alloy_region == 2 ? vec3(0.63, 0.78, 1.0) : RELAY_SKY;
		float radiant = alloy_glass(ray, key, rough);
		vec3 reflectance = mix(vec3(0.302), pigment, metal);
		// A worn lip catches the first thin strip before the broader face.
		float strip = mix(room.w, sqrt(room.w), 0.52 * metal);
		light += tint * 0.89 * (0.55 * pigment * (1.0 - metal) * incidence * room.w
				+ reflectance * radiant * strip * smoothstep(0.0, 0.18, incidence));
	}
	return light;
}

// Keep existing creature cues separate. The small plates need a soft
// shoulder highlight, with no patterned reflection or screen reads.
vec3 alloy_shell(vec4 room, vec3 n, vec3 v, vec3 pigment, float rough) {
	vec3 key = alloy_direction();
	float side = dot(n, key);
	float facing = max(0.0, side);
	float shade = 1.0 - smoothstep(-0.64, 0.46, side);
	float spec = smoothstep(0.96 - 0.59 * rough, 1.0, dot(reflect(-v, n), key));
	vec3 tint = alloy_region == 2 ? vec3(0.63, 0.78, 1.0) : RELAY_SKY;
	vec3 highlight = tint * (pigment * facing * 0.39 + vec3(0.116 * spec * facing));
	vec3 bounce = pigment * (0.58 + 0.13 * n.y + 0.26 * shade) + vec3(0.12 * shade);
	return bounce * room.rgb + highlight * room.w * 0.89;
}
