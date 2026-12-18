shader_type spatial;
render_mode blend_mix, depth_draw_never, unshaded, shadows_disabled;

uniform sampler2D wave_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D swell_height : filter_linear_mipmap, repeat_enable;
uniform int mode = 0; // ocean, river, lake
uniform bool breakers = false;
// Negative uses engine time; non-negative freezes the phase for preview or capture.
uniform float preview_time = -1.0;
varying vec3 world_point;
varying vec3 side_axis;
varying vec3 flow_axis;
varying float wave_offset;

void vertex() {
	wave_offset = 0.0;
	if (mode == 0) {
		float t = preview_time < 0.0 ? TIME : preview_time;
		float swell = textureLod(swell_height, UV / 3.25 - t * vec2(0.06, 0.12), 1.0).r;
		wave_offset = (swell - 0.42) * 0.095 * smoothstep(0.035, 0.34, UV2.x);
		VERTEX.y += wave_offset;
	}
	world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 axis = normalize(COLOR.rg * 2.0 - 1.0);
	flow_axis = vec3(axis.x, 0.0, axis.y);
	side_axis = vec3(axis.y, 0.0, -axis.x);
}

vec2 wave(vec2 uv) {
	return texture(wave_normal, uv).rg * 2.0 - 1.0;
}

void fragment() {
	float t = preview_time < 0.0 ? TIME : preview_time;
	vec2 perturb;
	vec3 shallow;
	vec3 deep;
	float absorption;
	if (mode == 0) {
		perturb = wave(UV / 2.65 - t * vec2(0.09, 0.16)) * 0.67 + wave(UV / 0.94 + t * vec2(0.065, -0.13)) * 0.31;
		shallow = vec3(0.30, 0.65, 0.65);
		deep = vec3(0.050, 0.29, 0.40);
		absorption = 1.65;
	} else if (mode == 1) {
		perturb = wave(UV / vec2(1.24, 1.70) - vec2(0.0, t * 0.54)) * 0.58 + wave(UV / vec2(0.65, 0.95) + vec2(0.06, -t * 0.71)) * 0.27;
		shallow = vec3(0.36, 0.52, 0.39);
		deep = vec3(0.10, 0.29, 0.25);
		absorption = 2.12;
	} else {
		perturb = wave(UV / 2.20 - t * vec2(0.035, 0.021)) * 1.45 + wave(UV / 0.87 + t * vec2(0.025, -0.031)) * 0.61;
		shallow = vec3(0.33, 0.54, 0.48);
		deep = vec3(0.115, 0.295, 0.33);
		absorption = 1.30;
	}
	float depth = max(UV2.x + wave_offset, 0.0);
	vec3 n = normalize(vec3(0.0, 1.0, 0.0) + side_axis * perturb.x - flow_axis * perturb.y);
	vec3 eye = normalize(CAMERA_POSITION_WORLD - world_point);
	float fresnel = pow(1.0 - clamp(dot(n, eye), 0.0, 1.0), 4.6);
	vec3 reflected = reflect(-eye, n);
	float cloud = smoothstep(-0.15, 1.05, sin(reflected.x * 8.8 + reflected.y * 3.0) + 0.50 * sin(reflected.z * 15.9 + reflected.x * 5.0));
	vec3 sky = mix(vec3(0.42, 0.57, 0.70), vec3(0.79, 0.85, 0.88), clamp(cloud * 0.44 + (1.0 - max(reflected.y, 0.0)) * 0.30, 0.0, 1.0));
	vec3 color = mix(shallow, deep, 1.0 - exp(-depth * 2.0));
	float sky_weight = 0.12 + fresnel * (mode == 0 ? 0.53 : 0.71);
	color = mix(color, sky, sky_weight);
	vec3 sun_side = normalize(vec3(-0.38, 0.65, -0.62));
	float glint = pow(max(dot(n, normalize(sun_side + eye)), 0.0), mode == 2 ? 105.0 : 64.0);
	color += vec3(0.31, 0.30, 0.25) * glint;
	color *= 1.0 + 0.57 * (perturb.x - perturb.y * 0.65);
	float alpha = (1.0 - exp(-depth * absorption)) * 0.84 + sky_weight * 0.50;
	alpha *= smoothstep(0.0, 0.052, depth);
	if (breakers) {
		float wave_band = 0.065 + 0.085 * sin(t * 2.4 + UV.x * 2.5) + 0.030 * sin(UV.x * 7.4 - t * 1.4);
		float line = 1.0 - smoothstep(0.018, 0.067, abs(depth - 0.115 - wave_band));
		float grain = texture(swell_height, UV * vec2(2.1, 1.5) - vec2(0.07, t * 0.15)).r;
		float foam = line * smoothstep(0.28, 0.73, grain) * smoothstep(0.019, 0.065, depth);
		color = mix(color, vec3(0.89, 0.94, 0.90), foam * 0.84);
		alpha = max(alpha, foam * 0.91);
	}
	ALBEDO = color;
	ALPHA = clamp(alpha, 0.0, 0.97);
}
