shader_type spatial;
// FX-03 explosion carrier shader (hard-edged, unshaded, pixel stepped).
// mode 0 = fireball shell (faceted icosphere, noise-eroded by `progress`),
// mode 1 = shockwave ring (flat annulus in XZ, UV.x across the ring width),
// mode 2 = electric flash billboard (jagged star),
// mode 3 = scorch mark (MultiMesh quad, INSTANCE_CUSTOM.r seed, g ember amount).
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;

uniform int mode : hint_range(0, 3) = 0;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec4 color_hot : source_color = vec4(1.0, 0.82, 0.45, 1.0);
uniform vec4 color_mid : source_color = vec4(1.0, 0.55, 0.12, 1.0);
uniform vec4 color_cool : source_color = vec4(0.35, 0.08, 0.04, 1.0);
uniform vec4 color_electric : source_color = vec4(0.55, 0.85, 1.0, 1.0);
uniform float energy : hint_range(0.0, 8.0) = 3.0;
uniform float pixels : hint_range(4.0, 64.0) = 16.0;
uniform float seed = 0.0;
uniform float now = 0.0;

varying vec3 obj_pos;
varying vec4 custom;

float h21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float h31(vec3 p) {
	return h21(p.xy + p.z * 17.13);
}

void vertex() {
	obj_pos = VERTEX;
	custom = INSTANCE_CUSTOM;
	if (mode == 2) {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(MAIN_CAM_INV_VIEW_MATRIX[0], MAIN_CAM_INV_VIEW_MATRIX[1], MAIN_CAM_INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		float s = length(MODEL_MATRIX[0].xyz);
		MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(s, 0, 0, 0), vec4(0, s, 0, 0), vec4(0, 0, s, 0), vec4(0, 0, 0, 1));
	}
}

void fragment() {
	vec3 col = vec3(0.0);
	if (mode == 0) {
		// Blocky noise on the object-space position, eroding as progress grows.
		vec3 cell = floor(normalize(obj_pos) * 5.0 + seed * 11.0);
		float n = h31(cell);
		float erode = smoothstep(0.0, 0.85, progress);
		if (n < erode) {
			discard;
		}
		float heat = clamp(1.0 - progress * 1.7 + (n - 0.5) * 0.4, 0.0, 1.0);
		col = heat > 0.7 ? color_hot.rgb : (heat > 0.35 ? color_mid.rgb : color_cool.rgb);
		float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
		col *= mix(0.65, 1.0, facing);
		col *= energy * mix(1.0, 0.35, progress) * (1.0 - smoothstep(0.8, 1.0, progress));
	} else if (mode == 1) {
		// Electric shockwave: a thin, fast-fading rim so it does not read as a damage area.
		float band = UV.x;
		float seg = floor(UV.y * 48.0);
		float n = h21(vec2(seg, seed * 7.0));
		float w = mix(0.5, 0.12, progress);
		if (abs(band - 0.5) * 2.0 > w * (0.7 + 0.3 * n) || n < progress * 0.85) {
			discard;
		}
		col = color_electric.rgb * energy * pow(1.0 - progress, 2.0);
	} else if (mode == 2) {
		vec2 uv = (floor(UV * pixels) + 0.5) / pixels * 2.0 - 1.0;
		float r = length(uv);
		float ang = atan(uv.y, uv.x) / 6.2832 + 0.5;
		float sector = floor(ang * 9.0);
		float local = abs(fract(ang * 9.0) - 0.5) * 2.0;
		float len = mix(0.45, 1.0, h21(vec2(sector, seed * 13.0)));
		float spike = mix(0.28, len, pow(1.0 - local, 3.0));
		if (r > spike) {
			discard;
		}
		col = mix(vec3(1.0), color_electric.rgb, smoothstep(0.1, 0.8, r / spike)) * energy * (1.0 - progress);
	} else {
		vec2 cell = floor(UV * pixels);
		vec2 p = (cell + 0.5) / pixels * 2.0 - 1.0;
		float r = length(p);
		float s = custom.r * 97.0;
		float edge = 0.6 + 0.4 * h21(vec2(floor((atan(p.y, p.x) + 3.1416) * 2.0), s));
		float speck = h21(cell + s);
		if (r > edge || (r > edge * 0.7 && speck < 0.5)) {
			discard;
		}
		float dark = mix(0.015, 0.06, speck);
		col = vec3(dark, dark * 0.9, dark * 0.8);
		float ember = custom.g * step(0.93, speck) * step(r, edge * 0.8);
		col += color_mid.rgb * ember * 2.0;
	}
	ALBEDO = col;
}
