shader_type spatial;
// FX-03 bullet hole: pixel-art hole with chipped rim on a MultiMesh quad (one draw call).
// INSTANCE_CUSTOM: r = random seed, g = spawn time (seconds, same clock as `now`),
// b = heat (1 = fresh, glowing ember rim), a = style (0 bullet, 1 pellet, 2 scorch spark).
render_mode unshaded, cull_back, depth_draw_opaque, shadows_disabled;

uniform vec4 hole_color : source_color = vec4(0.02, 0.02, 0.025, 1.0);
uniform vec4 rim_color : source_color = vec4(0.34, 0.34, 0.38, 1.0);
uniform vec4 ember_color : source_color = vec4(1.0, 0.45, 0.1, 1.0);
uniform float ember_time : hint_range(0.0, 5.0) = 1.4;
uniform float ember_energy : hint_range(0.0, 8.0) = 3.0;
uniform float pixels : hint_range(4.0, 32.0) = 12.0;
// Updated by the weapon module every frame while holes are hot.
uniform float now = 0.0;

varying vec4 custom;

float h21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	custom = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 cell = floor(UV * pixels);
	vec2 p = (cell + 0.5) / pixels * 2.0 - 1.0;
	float r = length(p);
	float seed = custom.r * 91.0;
	float ang = atan(p.y, p.x);
	float wobble = (h21(vec2(floor((ang + 3.1416) * 1.6), seed)) - 0.5) * 0.25;
	float hole_r = 0.36 + wobble * 0.5;
	float rim_r = 0.78 + wobble;
	float chip = step(0.35, h21(cell + seed));
	if (r > rim_r || (r > hole_r + 0.12 && chip < 0.5)) {
		discard;
	}
	float age = max(now - custom.g, 0.0);
	float heat = custom.b * clamp(1.0 - age / max(ember_time, 0.01), 0.0, 1.0);
	vec3 col = r < hole_r ? hole_color.rgb : rim_color.rgb * (0.7 + 0.5 * h21(cell * 1.7 + seed));
	float ember_band = step(hole_r - 0.12, r) * step(r, hole_r + 0.1);
	col = mix(col, ember_color.rgb * ember_energy, ember_band * heat);
	ALBEDO = col;
}
