shader_type canvas_item;
// Squad overclock screen border (SQ-FX-B, FX-SQ-05). Gold edge bands with a heartbeat pulse and a
// short start flash; the centre stays clear so gameplay is never tinted. CanvasLayer 0, below the
// HUD. Adapted from effects/overclock (FX-02) at the design's request to switch the language to
// gold for the squad burst.

uniform vec4 color_a : source_color = vec4(1.0, 0.86, 0.42, 1.0);
uniform vec4 color_b : source_color = vec4(1.0, 0.6, 0.12, 1.0);
uniform float level : hint_range(0.0, 1.0) = 0.0;
uniform float pulse : hint_range(0.0, 1.0) = 0.0;
uniform float edge_width : hint_range(0.05, 0.5) = 0.24;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float time_seed = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 d = abs(uv - 0.5) * 2.0;
	float edge_dist = 1.0 - max(d.x, d.y);
	float ew = edge_width * (1.0 + 0.3 * pulse);
	float edge = 1.0 - smoothstep(0.0, ew, edge_dist);
	float t = TIME + time_seed;
	float band = 0.5 + 0.5 * sin(t * 2.2 + uv.y * 9.0);
	vec3 col = mix(color_a.rgb, color_b.rgb, band);
	col *= edge * (0.55 + 0.45 * pulse) * level;
	col += mix(color_a.rgb, vec3(1.0), 0.4) * flash;
	float a = clamp(edge * level + flash, 0.0, 1.0);
	COLOR = vec4(col, a);
}
