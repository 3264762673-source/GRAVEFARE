shader_type spatial;
render_mode unshaded, fog_disabled, cull_front, depth_draw_never, depth_test_disabled, blend_add;

#include "res://game/greyline/nave/daybreak.gdshaderinc"

// One small proxy, one opaque depth sample and a closed interval in the
// west window's sheared coordinates. Low quality omits the entire draw.
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 skylight : source_color = vec3(0.69, 0.84, 0.98);
uniform float scattering : hint_range(0.0, 0.3) = 0.065;
uniform float max_haze : hint_range(0.0, 0.5) = 0.21;
uniform bool relay_window = true;
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Integral of a smooth-edged periodic opening. Under foreshortening, long
// rays see the mean coverage instead of aliasing on individual glazing bars.
float slit(float t, float width) {
	float r = clamp(fract(t) / width, 0.0, 1.0);
	return width * (floor(t) + r * r * (3.0 - 2.0 * r));
}

float stripe(float a, float b, float pitch, float origin) {
	float start = (min(a, b) - origin) / pitch;
	float end = (max(a, b) - origin) / pitch + 0.0004;
	return (slit(end, .9) - slit(start, .9)) / (end - start);
}

// Dust caught on the upper service ledge. Intersect once in world space
// and restrict the flecks to the visible interval, including the depth hit.
float flecks(vec3 origin, vec3 ray, float start, float end) {
	float t = (20.45 - origin.x) / min(-0.01, ray.x);
	if (ray.x >= -0.05 || t <= start || t >= end) {
		return 0.0;
	}
	vec3 sample_point = origin + t * ray;
	vec2 pad = sample_point.zy * vec2(4.2, 4.7);
	vec2 seed = fract(floor(pad) * vec2(.11369, .13787));
	seed += dot(seed, seed.yx + 19.19);
	vec2 centre = fract(vec2(seed.x * seed.y, seed.x + seed.y));
	vec2 pixel = fract(pad) - 0.15 - 0.7 * centre;
	float diameter = clamp(t * 0.009, 0.025, 0.16);
	float dust = 1.0 - smoothstep(.012, diameter, length(pixel));
	return dust * smoothstep(.72, .94, centre.x) * smoothstep(4.9, 6.1, sample_point.y);
}

void fragment() {
	if (!relay_window) {
		discard;
	}
	float raw = textureLod(scene_depth, SCREEN_UV, 0.0).x;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec3 ndc = vec3(SCREEN_UV, raw) * 2.0 - 1.0;
	#else
		vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw);
	#endif
	vec4 hit = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float depth = length(hit.xyz) / max(hit.w, 0.00001);
	vec3 origin = CAMERA_POSITION_WORLD;
	vec3 ray = normalize(world - origin);
	vec3 slope = vec3(0.0, RELAY_TO_WINDOW.yz);
	vec3 o = origin + slope * (origin.x - 18.0);
	vec3 d = ray + slope * ray.x;
	vec3 denom = mix(vec3(-1.0), vec3(1.0), step(vec3(0.0), d)) * max(abs(d), vec3(.00001));
	vec3 a = (vec3(18.02, 5.25, 37.2) - o) / denom;
	vec3 b = (vec3(41.98, 10.25, 41.8) - o) / denom;
	vec3 lo = min(a, b);
	vec3 hi = max(a, b);
	float enter = max(0.08, max(lo.x, max(lo.y, lo.z)));
	float leave = min(depth, min(hi.x, min(hi.y, hi.z)));
	float span = max(0.0, leave - enter);
	if (span < 0.008) {
		discard;
	}
	vec3 p = o + enter * d;
	vec3 q = o + leave * d;
	float bars = stripe(p.z, q.z, 1.50, 39.075) * stripe(p.y, q.y, 1.10, 6.93);
	// Sample both halves so a pier shadow never cuts an entire long ray.
	vec3 first = origin + (enter + span * .25) * ray;
	vec3 second = origin + (enter + span * .75) * ray;
	float spread = 0.5 * (relay_sun(first) + relay_sun(second));
	float facing = .55 + .45 * pow(max(0.0, dot(ray, normalize(RELAY_TO_WINDOW))), 4.0);
	float upper = .34 + .66 * smoothstep(.6, 5.1, .5 * (first.y + second.y));
	float fog = (1.0 - exp(-span * scattering)) * upper * (.20 + .80 * bars) * facing;
	float dust = flecks(origin, ray, enter, leave);
	ALBEDO = skylight;
	ALPHA = min(max_haze, spread * (fog + dust * .18));
}
