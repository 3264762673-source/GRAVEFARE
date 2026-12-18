shader_type sky;

// A fixed dawn reflected in the iron. Keep this map independent of the
// frame clock so mobile GL does not have to integrate a new sky every draw.
uniform vec3 zenith_color : source_color = vec3(0.10, 0.21, 0.33);
uniform vec3 high_color : source_color = vec3(0.42, 0.55, 0.58);
uniform vec3 horizon_color : source_color = vec3(0.99, 0.72, 0.52);
uniform vec3 dawn_color : source_color = vec3(1.0, 0.48, 0.18);
uniform vec3 cloud_color : source_color = vec3(0.39, 0.41, 0.48);
uniform vec3 cloud_lit_color : source_color = vec3(1.0, 0.77, 0.45);
uniform vec3 sun_color : source_color = vec3(1.0, 0.91, 0.69);
uniform vec2 dawn_direction = vec2(1.0, 0.012);
uniform float cloud_coverage = 0.36;
uniform float dawn_amount = 1.25;
uniform sampler2D veil : repeat_enable, filter_linear_mipmap;
uniform sampler2D city : source_color, repeat_disable, filter_linear;

void sky() {
	vec3 ray = normalize(EYEDIR);
	float up = max(ray.y, 0.0);
	vec3 sun = normalize(vec3(dawn_direction.x, 0.196, dawn_direction.y));
	float axis = max(dot(sun, ray), 0.0);
	float bank = 0.35 + 0.65 * axis;
	vec3 air = mix(horizon_color, high_color, smoothstep(0.0, 0.43, up));
	air = mix(air, zenith_color, smoothstep(0.14, 0.83, up));
	air = mix(air, dawn_color, 0.69 * bank * exp(-up * 5.2) * dawn_amount);
	vec2 uv = ray.xz / (up + 0.105) * vec2(0.085, 0.42);
	float band = texture(veil, uv).r;
	float fringe = texture(veil, 2.13 * uv + vec2(0.48, 0.7)).r;
	float vapor = smoothstep(0.30, 0.64, 0.72 * band + 0.28 * fringe);
	float edge = 4.0 * vapor * (1.0 - vapor);
	vec3 cloud = mix(cloud_color, cloud_lit_color, 0.13 + edge * 0.62 * bank);
	air = mix(air, cloud, vapor * cloud_coverage * smoothstep(0.01, 0.18, up));
	air += sun_color * (0.4 * pow(axis, 16.0) + 0.72 * pow(axis, 170.0));
	if (!AT_CUBEMAP_PASS) {
		// Project the painted viaduct around the northern and eastern
		// horizons. Mirror its skyline to align the sun with the live key.
		float azimuth = atan(ray.x, -ray.z + 0.00001);
		vec2 map_uv = vec2(0.55 - azimuth / 3.60, 0.406 - asin(clamp(ray.y, -1.0, 1.0)) / 1.535);
		float ends = smoothstep(0.0, 0.09, min(map_uv.x, 1.0 - map_uv.x));
		float blend = ends * smoothstep(0.0, 0.065, map_uv.y) * (1.0 - smoothstep(0.61, 0.73, map_uv.y));
		vec3 skyline = texture(city, map_uv).rgb * vec3(0.90, 0.97, 1.02);
		air = mix(air, skyline, blend * 0.89);
		air += sun_color * 1.52 * smoothstep(0.998, 0.9986, axis);
	}
	COLOR = mix(vec3(0.045, 0.064, 0.078), air, smoothstep(-0.13, 0.025, ray.y));
}
