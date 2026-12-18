shader_type spatial;
// Melee blood arc: a crescent ribbon revealed along the swing, then dissolved in pixel blocks.
// UV.x runs along the arc, UV.y across it. One material copy per pooled arc.
render_mode unshaded, cull_disabled, depth_draw_opaque;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float sweep = 1.0;
uniform float reveal_end : hint_range(0.05, 1.0) = 0.22;
uniform float dissolve_start : hint_range(0.0, 1.0) = 0.3;
uniform vec2 pixel_grid = vec2(56.0, 7.0);
uniform vec4 color_dark : source_color = vec4(0.36, 0.01, 0.03, 1.0);
uniform vec4 color_mid : source_color = vec4(0.62, 0.02, 0.05, 1.0);
uniform vec4 color_bright : source_color = vec4(0.95, 0.12, 0.12, 1.0);
uniform float brightness : hint_range(0.0, 4.0) = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 cell = floor(UV * pixel_grid);
	float n = hash(cell);
	float u = sweep > 0.0 ? UV.x : 1.0 - UV.x;
	float front = clamp(progress / reveal_end, 0.0, 1.0);
	if (u > front * 1.05) {
		discard;
	}
	float dissolve = clamp((progress - dissolve_start) / (1.0 - dissolve_start), 0.0, 1.0);
	float edge = abs(UV.y - 0.5) * 2.0;
	float tail = 1.0 - u;
	if (n * (1.0 - 0.45 * edge) * (0.75 + 0.25 * (1.0 - tail)) < dissolve) {
		discard;
	}
	float pick = hash(cell + vec2(7.0, 3.0));
	vec3 c = pick > 0.72 ? color_bright.rgb : (pick > 0.3 ? color_mid.rgb : color_dark.rgb);
	c = mix(c, color_dark.rgb, edge * 0.5);
	ALBEDO = c * brightness;
}
