shader_type spatial;
render_mode blend_mix, depth_draw_never, diffuse_lambert, specular_schlick_ggx;

#include "res://game/induction/creatures/deep/deep_shape.gdshaderinc"

uniform vec4 oil : source_color = vec4(0.43, 0.105, 0.063, 1.0);
uniform vec4 honey : source_color = vec4(1.0, 0.751, 0.25, 1.0);

void vertex() {
	rest = VERTEX;
	open_gill(VERTEX, NORMAL, UV.y, UV2.y, 1.0);
}

void fragment() {
	// Keep the old capillaries visible through a single front-facing layer.
	// This pass uses no screen copy, refraction buffer or back-face overdraw.
	vec3 p = rest;
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = 1.0 - facing;
	vec3 footprint = fwidth(p);
	float detail = 1.0 - smoothstep(0.004, 0.024, max(max(footprint.x, footprint.y), footprint.z));
	float tension = sin(dot(p, vec3(-52.0, 25.0, 33.0)) + 0.13 * wake.w);
	float sheen = sin(dot(p, vec3(33.0, 48.0, -17.0)) + 1.7 * tension);
	float meniscus = smoothstep(0.69, 0.96, rim + sheen * 0.05 * detail);
	float pool = smoothstep(0.59, 0.77, UV.x + 0.042 * tension);
	float streak = smoothstep(0.58, 0.96, sheen) * detail * pool;
	// A narrow pair of distorted glints catches the cool sky above the viaduct.
	float window = dot(NORMAL, normalize(VIEW + vec3(-0.39, 0.67, 0.0)));
	float reflection = smoothstep(0.942, 0.99, window + tension * 0.019 * detail);
	reflection *= 0.42 + 0.58 * smoothstep(-0.45, 0.2, sheen);
	vec3 transmitted = mix(oil.rgb, honey.rgb, pool);
	ALBEDO = mix(transmitted, vec3(1.0, 0.91, 0.67), meniscus);
	ROUGHNESS = 0.182 + 0.073 * tension * detail;
	SPECULAR = 0.9;
	EMISSION = ALBEDO * (0.16 + 0.3 * pool + 0.84 * hinge.w + 0.39 * streak);
	EMISSION += vec3(0.97, 0.92, 0.87) * reflection + shell_rim(rim);
	ALPHA = min(0.87, 0.25 + 0.38 * meniscus + 0.34 * streak + 0.14 * (1.0 - pool) + 0.4 * reflection);
}
