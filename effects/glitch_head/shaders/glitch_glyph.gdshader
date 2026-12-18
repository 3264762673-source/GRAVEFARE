shader_type spatial;
// Mojibake glyph grid shared by GlitchHead (floating, transparent, Y-billboard) and ScreenGlitch
// (fixed CRT face with opaque background, optional LOADING progress bar).
// Glyph indices arrive as instance uniforms (3 atlas indices of 8 bits per float, 24 cells), so
// every head shares one material; the script rewrites them at most every update_interval seconds.
// Atlas: textures/glyph_atlas.png, R = glyph coverage, G = soft glow, 16x10 cells, cell 0 blank.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_opaque, shadows_disabled, skip_vertex_transform, fog_disabled;

uniform sampler2D atlas : filter_linear_mipmap, repeat_disable;
uniform float atlas_cols = 16.0;
uniform float atlas_rows = 10.0;
// Glyph box size inside its (square-corrected) cell.
uniform float glyph_fill : hint_range(0.3, 1.2) = 0.92;
uniform float glow_strength : hint_range(0.0, 2.0) = 0.9;
uniform float core_boost : hint_range(0.5, 4.0) = 1.7;
uniform float scanline_strength : hint_range(0.0, 1.0) = 0.28;
uniform float scanline_density = 70.0;
// World-space upward lift of the billboard centre (metres), used by the floating head only.
uniform float lift = 0.0;
// Background darkness of opaque screens (multiplies the tint).
uniform float bg_level : hint_range(0.0, 0.5) = 0.07;

instance uniform vec4 glyphs_a = vec4(0.0);
instance uniform vec4 glyphs_b = vec4(0.0);
instance uniform vec4 tint : source_color = vec4(0.21, 0.91, 1.0, 1.0);
instance uniform vec4 ghost_color : source_color = vec4(1.0, 0.17, 0.84, 1.0);
// x glitch 0..1, y flash 0..1, z seed, w opacity.
instance uniform vec4 fx = vec4(0.1, 0.0, 0.0, 1.0);
// x cols, y rows, z billboard (0/1), w background alpha (0 transparent head, 1 opaque screen).
instance uniform vec4 grid = vec4(5.0, 4.0, 1.0, 0.0);
// x progress 0..1, y bar rows at the bottom (0 = none), z segments, w quad aspect (width / height).
instance uniform vec4 bar = vec4(0.0, 0.0, 10.0, 1.0);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float glyph_at(int k) {
	int f = k / 3;
	int c = k - f * 3;
	float v = f < 4 ? glyphs_a[f] : glyphs_b[min(f - 4, 3)];
	float packed = floor(v + 0.5);
	float div = c == 0 ? 1.0 : (c == 1 ? 256.0 : 65536.0);
	return mod(floor(packed / div), 256.0);
}

// Coverage (x) and glow (y) of the grid at uv.
vec2 sample_grid(vec2 uv) {
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		return vec2(0.0);
	}
	float cols = max(grid.x, 1.0);
	float rows = max(grid.y, 1.0);
	vec2 cell = floor(uv * vec2(cols, rows));
	vec2 local = fract(uv * vec2(cols, rows));
	float bar_rows = bar.y;
	if (bar_rows > 0.0 && cell.y >= rows - bar_rows) {
		// Segmented progress bar with a frame.
		float top = (rows - bar_rows) / rows;
		vec2 b = vec2(uv.x, (uv.y - top) / (1.0 - top));
		vec2 m = vec2(0.06, 0.28);
		vec2 inner = (b - m) / (1.0 - 2.0 * m);
		float frame = 0.0;
		if (inner.x > -0.03 && inner.x < 1.03 && inner.y > -0.12 && inner.y < 1.12) {
			frame = (inner.x < 0.0 || inner.x > 1.0 || inner.y < 0.0 || inner.y > 1.0) ? 0.8 : 0.0;
		}
		float fill = 0.0;
		if (inner.x >= 0.0 && inner.x <= 1.0 && inner.y >= 0.08 && inner.y <= 0.92) {
			float segs = max(bar.z, 1.0);
			float s = floor(inner.x * segs);
			float gap = step(0.18, fract(inner.x * segs));
			fill = step(s + 0.5, bar.x * segs) * gap;
		}
		float v = max(frame, fill);
		return vec2(v, v * 0.6);
	}
	// Keep glyphs square whatever the cell aspect is.
	float cell_aspect = bar.w * rows / cols;
	vec2 lp = local - 0.5;
	if (cell_aspect > 1.0) {
		lp.x *= cell_aspect;
	} else {
		lp.y /= cell_aspect;
	}
	lp = lp / glyph_fill + 0.5;
	if (lp.x < 0.0 || lp.x > 1.0 || lp.y < 0.0 || lp.y > 1.0) {
		return vec2(0.0);
	}
	float g = glyph_at(int(cell.y * cols + cell.x));
	if (g < 0.5) {
		return vec2(0.0);
	}
	vec2 a = vec2(mod(g, atlas_cols), floor(g / atlas_cols));
	vec2 auv = (a + clamp(lp, vec2(0.01), vec2(0.99))) / vec2(atlas_cols, atlas_rows);
	return texture(atlas, auv).rg;
}

void vertex() {
	if (grid.z > 0.5) {
		vec3 sx = MODEL_MATRIX[0].xyz;
		float scale_x = length(sx);
		float scale_y = length(MODEL_MATRIX[1].xyz);
		vec3 center = MODEL_MATRIX[3].xyz + vec3(0.0, lift, 0.0);
		vec3 to_cam = INV_VIEW_MATRIX[3].xyz - center;
		to_cam.y = 0.0;
		if (dot(to_cam, to_cam) < 1e-6) {
			to_cam = INV_VIEW_MATRIX[2].xyz;
			to_cam.y = 0.0;
		}
		vec3 fwd = normalize(to_cam + vec3(1e-5, 0.0, 0.0));
		vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), fwd));
		vec3 world = center + right * VERTEX.x * scale_x + vec3(0.0, 1.0, 0.0) * VERTEX.y * scale_y;
		VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
		NORMAL = normalize((VIEW_MATRIX * vec4(fwd, 0.0)).xyz);
	} else {
		VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	}
}

void fragment() {
	float glitch = clamp(fx.x, 0.0, 1.0);
	float seed = fx.z;
	vec2 uv = UV;
	float tick = floor(TIME * 14.0 + seed * 7.0);
	// Whole-block jitter.
	uv += (vec2(hash(vec2(tick, seed)), hash(vec2(seed, tick))) - 0.5) * 0.025 * glitch;
	// Row tearing: random horizontal bands slide sideways.
	float band = floor(uv.y * 18.0);
	float r = hash(vec2(band + seed * 13.0, tick));
	if (r < 0.06 + glitch * 0.35) {
		uv.x += (hash(vec2(tick, band)) - 0.5) * (0.04 + 0.22 * glitch);
	}
	vec2 main = sample_grid(uv);
	// Chromatic ghost copy offset sideways, stronger with glitch.
	float ghost_off = 0.012 + 0.05 * glitch;
	vec2 ghost = sample_grid(uv + vec2(ghost_off, 0.0));
	float scan = 1.0 - scanline_strength * step(0.5, fract(UV.y * scanline_density - TIME * 1.5));
	vec3 col = tint.rgb * (main.x * core_boost + main.y * glow_strength);
	col += ghost_color.rgb * ghost.x * (0.25 + 0.6 * glitch) * (1.0 - main.x);
	float alpha = clamp(max(main.x, main.y * 0.75) + ghost.x * (0.2 + 0.4 * glitch), 0.0, 1.0);
	col *= scan;
	// Flash: whole glyph block turns white.
	col = mix(col, vec3(1.0) * (main.x * 2.0 + main.y), clamp(fx.y, 0.0, 1.0));
	if (grid.w > 0.0) {
		// Opaque screen: dark tinted CRT background with a soft vignette and rolling bar.
		vec2 c = UV - 0.5;
		float vig = 1.0 - dot(c, c) * 1.6;
		float roll = 0.5 + 0.5 * sin((UV.y + TIME * 0.35) * 6.2831);
		vec3 bg = tint.rgb * bg_level * vig * (0.8 + 0.4 * roll) * scan;
		bg = mix(bg, vec3(1.0), clamp(fx.y, 0.0, 1.0) * 0.35);
		col = bg * (1.0 - alpha) + col;
		alpha = max(alpha, grid.w);
	}
	ALBEDO = col;
	ALPHA = alpha * clamp(fx.w, 0.0, 1.0);
}
