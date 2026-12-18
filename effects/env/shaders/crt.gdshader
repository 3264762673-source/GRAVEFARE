shader_type spatial;
// FX-03 CRT screen: pixel-glyph text that scrolls up line by line, scanlines, barrel warp,
// vignette and a slow refresh band. mode 1 shows a blinking "DENIED" lock screen.
// UV: each screen face spans 0..1 (U right, V down, 4:3). `uv_tiles` handles atlases that
// pack several screens into one 0..1 square (VIS-07 c1_crt_screen packs 2 x 2).
render_mode unshaded, cull_back, depth_draw_opaque, shadows_disabled;

#include "res://effects/env/shaders/env_common.gdshaderinc"

uniform int mode : hint_range(0, 1) = 0;
uniform vec4 text_color : source_color = vec4(0.2, 1.0, 0.95, 1.0);
uniform vec4 accent_color : source_color = vec4(1.0, 0.25, 0.85, 1.0);
uniform vec4 background : source_color = vec4(0.01, 0.04, 0.05, 1.0);
uniform float energy : hint_range(0.0, 6.0) = 1.7;
uniform vec2 uv_tiles = vec2(1.0, 1.0);
// Character grid (columns, rows) per screen.
uniform vec2 grid = vec2(22.0, 11.0);
uniform float lines_per_second : hint_range(0.0, 20.0) = 3.0;
// Share of accent-coloured lines (chapter 1 magenta tags, chapter 2 amber warnings).
uniform float accent_share : hint_range(0.0, 1.0) = 0.12;
uniform float garbage_share : hint_range(0.0, 1.0) = 0.12;
uniform float warp : hint_range(0.0, 0.3) = 0.08;
uniform float scanline_strength : hint_range(0.0, 1.0) = 0.45;
uniform float scanline_count : hint_range(16.0, 512.0) = 120.0;
uniform float flicker_amount : hint_range(0.0, 0.5) = 0.06;

float text_layer(vec2 uv, float phase, out float accent) {
	vec2 cell_f = uv * grid;
	float scroll = floor(TIME * lines_per_second + phase * 50.0);
	float row = floor(cell_f.y);
	float line_id = row + scroll;
	float col = floor(cell_f.x);
	vec2 local = fract(cell_f);
	// 3x5 glyph inside a 4x6 cell leaves a one-pixel gap.
	vec2 gp = vec2(local.x * 4.0 / 3.0, local.y * 6.0 / 5.0);
	float line_seed = env_hash11(line_id * 1.733 + phase * 101.0);
	float indent = floor(env_hash11(line_id * 4.1 + phase) * 4.0) * step(0.6, line_seed);
	float len = floor(mix(3.0, grid.x - 1.0, env_hash11(line_id * 9.7 + phase * 3.0)));
	float empty = step(line_seed, 0.14);
	accent = step(1.0 - accent_share, env_hash11(line_id * 2.9 + phase * 7.0));
	float garbage = step(1.0 - garbage_share, env_hash11(line_id * 5.3 + phase * 11.0));
	float in_line = step(indent, col) * step(col, indent + len) * (1.0 - empty);
	float gap = step(0.84, env_hash21(vec2(col, line_id) + phase));
	int g = int(floor(env_hash21(vec2(col * 1.3, line_id * 0.7) + phase * 5.0) * 16.0));
	if (garbage > 0.5) {
		g = 16 + int(floor(env_hash21(vec2(col, line_id * 3.0)) * 5.0));
		gap = 0.0;
	}
	float lit = env_glyph(g, gp) * in_line * (1.0 - gap);
	// Blinking cursor on the newest (bottom) line.
	float bottom = step(grid.y - 1.0, row);
	float cursor = bottom * step(col, 0.5) * step(0.5, fract(TIME * 1.6)) * step(local.y, 0.85);
	return max(lit * (1.0 - bottom), cursor);
}

float denied_layer(vec2 uv) {
	// "DENIED" in 3x5 glyphs on a 28 x 14 grid, with hazard bars top and bottom.
	vec2 g = vec2(28.0, 14.0);
	vec2 cell_f = uv * g;
	vec2 cell = floor(cell_f);
	vec2 local = fract(cell_f);
	float lit = 0.0;
	// 4-cell pitch: 3 cells of glyph + 1 cell gap, 6 letters centred on 28 columns.
	float gx = cell.x - 2.0;
	float idx = floor(gx / 4.0);
	float in_glyph = step(mod(gx, 4.0), 2.5);
	if (cell.y >= 4.0 && cell.y < 9.0 && gx >= 0.0 && idx < 6.0 && in_glyph > 0.5) {
		int bits = 27502;
		int i = int(idx);
		if (i == 1 || i == 4) {
			bits = 31207;
		} else if (i == 2) {
			bits = 27501;
		} else if (i == 3) {
			bits = 29847;
		}
		int px = int(mod(gx, 4.0));
		int py = int(cell.y - 4.0);
		lit = float((bits >> (14 - (py * 3 + px))) & 1);
	}
	float bar = (step(cell.y, 1.0) + step(12.0, cell.y)) * step(0.5, fract((cell.x + cell.y) * 0.25));
	float blink = step(0.35, fract(TIME * 1.1));
	return max(lit * blink, bar * 0.6) * step(0.12, local.x) * step(0.12, local.y);
}

void fragment() {
	float phase = env_instance_phase(NODE_POSITION_WORLD);
	vec2 tiled = UV * uv_tiles;
	vec2 cell_id = floor(tiled);
	phase = fract(phase + env_hash21(cell_id + 3.0));
	vec2 uv = fract(tiled);
	vec2 c = uv - 0.5;
	c *= 1.0 + warp * dot(c, c) * 4.0;
	vec2 wuv = c + 0.5;
	float inside = step(0.0, wuv.x) * step(wuv.x, 1.0) * step(0.0, wuv.y) * step(wuv.y, 1.0);
	vec2 tuv = (wuv - 0.04) / 0.92;
	float accent = 0.0;
	float ink = 0.0;
	if (mode == 1) {
		ink = denied_layer(tuv);
	} else {
		ink = text_layer(clamp(tuv, 0.0, 0.999), phase, accent);
	}
	ink *= step(0.0, tuv.x) * step(tuv.x, 1.0) * step(0.0, tuv.y) * step(tuv.y, 1.0);
	vec3 ink_color = mix(text_color.rgb, accent_color.rgb, accent);
	float scan = 1.0 - scanline_strength * (0.5 + 0.5 * cos(wuv.y * scanline_count * 6.2832));
	float band = 1.0 + 0.25 * smoothstep(0.92, 1.0, 1.0 - abs(fract(wuv.y * 0.5 - TIME * 0.12 + phase) - 0.5) * 2.0);
	float vignette = clamp(1.0 - dot(c, c) * 1.6, 0.0, 1.0);
	float flick = 1.0 - flicker_amount * env_hash11(floor(TIME * 24.0) + phase * 13.0);
	vec3 col = background.rgb + ink_color * ink * energy;
	col += ink_color * 0.06 * energy;
	col *= scan * band * vignette * flick * inside;
	ALBEDO = col;
}
