shader_type canvas_item;
// D40-MENUSKIN: aged-metal fill for the V2 menu title (target docs/art/v2_menu_target_01.png).
// A matte warm-grey vertical ramp (scene values: #b3ab9c -> #8f877a -> #5e574c, round-2 review
// asked for #80776c..#8a8777 overall) with a faint reflection band, mottled grime and an inner
// bevel read from the glyph coverage (lit upper-left edges, dark lower-right edges). Only pixels
// drawn with a light vertex colour (the font colour, white) get
// the metal; outlines and stacked shadows use dark colours and pass through unchanged, so the
// Label's LabelSettings still own the dark rim, the extruded thickness and the drop shadow.

uniform vec4 top_color : source_color = vec4(0.851, 0.816, 0.761, 1.0);
uniform vec4 mid_color : source_color = vec4(0.792, 0.725, 0.651, 1.0);
uniform vec4 bottom_color : source_color = vec4(0.435, 0.388, 0.329, 1.0);
// Local y (UI units) of the glyph tops and bottoms; the ramp runs between them.
uniform float text_top = 18.0;
uniform float text_bottom = 82.0;
// Bright reflection band: position on the ramp (0 top .. 1 bottom), width and strength.
uniform float glint : hint_range(0.0, 0.5) = 0.0;
uniform float band_at = 0.36;
uniform float band_width = 0.1;
uniform float band_strength = 0.16;
// Grime: share of darkening in the dirty patches and the patch frequency (per UI unit).
uniform float grime = 0.3;
uniform float grime_scale = 0.11;
// Bevel: brightness added on lit edges / removed on shaded edges, and the probe distance in texels.
uniform float bevel_light = 0.3;
uniform float bevel_dark = 0.42;
uniform float bevel_texels = 1.0;

varying vec4 v_color;
varying vec2 v_local;

void vertex() {
	v_color = COLOR;
	v_local = VERTEX;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	if (v_color.r < 0.6) {
		COLOR = v_color * tex;
	} else {
		float t = clamp((v_local.y - text_top) / max(text_bottom - text_top, 1.0), 0.0, 1.0);
		vec3 c = t < 0.5 ? mix(top_color.rgb, mid_color.rgb, t * 2.0) : mix(mid_color.rgb, bottom_color.rgb, (t - 0.5) * 2.0);
		c += band_strength * (1.0 - smoothstep(0.0, band_width, abs(t - band_at)));
		// A narrow moving window reflection crosses the raised letters, then rests.
		float sweep = mod(TIME, 9.0) * 288.0 - 100.0;
		float sheen = 1.0 - smoothstep(0.0, 74.0, abs(v_local.x + 0.36 * v_local.y - sweep));
		c += vec3(1.0, 0.92, 0.73) * glint * sheen;
		float n = value_noise(v_local * grime_scale) * 0.6 + value_noise(v_local * grime_scale * 3.7 + 17.0) * 0.4;
		float speck = step(0.93, hash(floor(v_local * 1.5)));
		c *= 1.0 - grime * smoothstep(0.45, 0.85, n) - 0.12 * speck;
		vec2 px = TEXTURE_PIXEL_SIZE * bevel_texels;
		float up = texture(TEXTURE, UV - vec2(0.0, px.y)).a;
		float left = texture(TEXTURE, UV - vec2(px.x, 0.0)).a;
		float down = texture(TEXTURE, UV + vec2(0.0, px.y)).a;
		float right = texture(TEXTURE, UV + vec2(px.x, 0.0)).a;
		float lit = clamp((1.0 - up) + 0.5 * (1.0 - left), 0.0, 1.0);
		float shade = clamp((1.0 - down) + 0.5 * (1.0 - right), 0.0, 1.0);
		c = c + bevel_light * lit - bevel_dark * shade * c;
		COLOR = vec4(clamp(c, 0.0, 1.0), tex.a * v_color.a);
	}
}
