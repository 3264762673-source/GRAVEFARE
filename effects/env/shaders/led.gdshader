shader_type spatial;
// FX-03 server-rack LED array: a grid of square indicator dots, each with its own colour,
// blink rhythm and occasional activity bursts. UV: the LED panel spans 0..1.
render_mode unshaded, cull_back, depth_draw_opaque, shadows_disabled;

#include "res://effects/env/shaders/env_common.gdshaderinc"

uniform vec2 grid = vec2(16.0, 8.0);
uniform vec4 color_a : source_color = vec4(0.1, 1.0, 0.95, 1.0);
uniform vec4 color_b : source_color = vec4(0.25, 0.55, 1.0, 1.0);
uniform vec4 color_c : source_color = vec4(0.3, 1.0, 0.35, 1.0);
// Rare alarm colour.
uniform vec4 color_alert : source_color = vec4(1.0, 0.15, 0.2, 1.0);
uniform float weight_b : hint_range(0.0, 1.0) = 0.3;
uniform float weight_c : hint_range(0.0, 1.0) = 0.2;
uniform float weight_alert : hint_range(0.0, 0.3) = 0.04;
uniform vec4 panel_color : source_color = vec4(0.008, 0.012, 0.02, 1.0);
uniform float energy : hint_range(0.0, 6.0) = 2.2;
// Lit share of the dot inside its cell.
uniform float dot_size : hint_range(0.1, 1.0) = 0.5;
// Fraction of LEDs that are permanently dark.
uniform float dark_share : hint_range(0.0, 1.0) = 0.25;
uniform float blink_speed : hint_range(0.0, 8.0) = 1.6;
// Optional layout mask (e.g. a model's own LED emission texture): when set, only its lit
// texels are LEDs, keep their colour, and blink per texel. Leave empty for the generated grid.
uniform sampler2D layout_mask : source_color, filter_nearest, repeat_disable;
uniform bool use_layout_mask = false;
uniform vec2 mask_texels = vec2(64.0, 256.0);
uniform float mask_threshold : hint_range(0.0, 1.0) = 0.12;
// Albedo texture drawn under the LEDs in mask mode (the model's own base colour).
uniform sampler2D base_texture : source_color, filter_nearest, repeat_disable;
uniform bool use_base_texture = false;

float blink_state(float h, float h3) {
	float rate = blink_speed * mix(0.3, 3.0, h3);
	if (h3 > 0.55) {
		return step(0.5, fract(TIME * rate + h * 10.0));
	} else if (h3 > 0.25) {
		float slot = floor(TIME * 14.0 + h * 50.0);
		float burst = step(0.6, env_hash11(floor(TIME * 0.8 + h * 9.0) + h * 30.0));
		return mix(1.0, step(0.5, env_hash11(slot + h * 77.0)), burst);
	}
	return 1.0;
}

void fragment() {
	float phase = env_instance_phase(NODE_POSITION_WORLD);
	if (use_layout_mask) {
		vec2 texel = floor(UV * mask_texels);
		vec3 m = texture(layout_mask, (texel + 0.5) / mask_texels).rgb;
		vec3 under = use_base_texture ? texture(base_texture, UV).rgb : panel_color.rgb;
		float is_led = step(mask_threshold, max(m.r, max(m.g, m.b)));
		// Blink groups of 2 texels so multi-pixel LEDs stay whole.
		vec2 group = floor(texel / 2.0);
		float hm = env_hash21(group + phase * 71.0);
		float hm3 = env_hash21(group * 0.6 + 41.0 + phase * 11.0);
		float on_m = mix(0.12, 1.0, blink_state(hm, hm3));
		ALBEDO = mix(under, m * energy * on_m, is_led);
	} else {
	vec2 cell_f = UV * grid;
	vec2 cell = floor(cell_f);
	vec2 local = fract(cell_f) - 0.5;
	float h = env_hash21(cell + phase * 71.0);
	float h2 = env_hash21(cell * 1.7 + 13.0 + phase * 37.0);
	float h3 = env_hash21(cell * 0.6 + 41.0 + phase * 11.0);
	vec3 col = color_a.rgb;
	if (h2 < weight_alert) {
		col = color_alert.rgb;
	} else if (h2 < weight_alert + weight_c) {
		col = color_c.rgb;
	} else if (h2 < weight_alert + weight_c + weight_b) {
		col = color_b.rgb;
	}
	// Blink: slow steady, fast "disk activity" bursts, or always on.
	float on = blink_state(h, h3);
	float alive = step(dark_share, h);
	float half_size = dot_size * 0.5;
	float dot_mask = step(abs(local.x), half_size) * step(abs(local.y), half_size);
	float lit = dot_mask * alive * on;
	vec3 lens = col * 0.06 * dot_mask;
	ALBEDO = panel_color.rgb + lens + col * lit * energy;
	}
}
