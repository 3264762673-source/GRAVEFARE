shader_type spatial;
// D-29 blast shell: a hard-edged expanding sphere shell with a bright rim, banded interior and a
// glitch-pixel dissolve. `progress` runs 0..1 over the blast; hits the camera from the inside too.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 tint : source_color = vec4(1.0, 0.55, 0.15, 1.0);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float bands = 7.0;
uniform float pixels = 14.0;

varying vec3 local_pos;

float h21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec3 n = normalize(local_pos);
	float rim = pow(1.0 - abs(dot(n, normalize(VIEW))), 2.2);
	float band = 0.5 + 0.5 * sin(n.y * bands * 6.2832 - progress * 18.0);
	vec2 cell = floor(vec2(atan(n.z, n.x) * pixels, n.y * pixels));
	float dissolve = step(progress * 1.25 - 0.2, h21(cell + floor(progress * 8.0)));
	float fade = pow(1.0 - progress, 1.6);
	float a = (rim * 1.4 + band * 0.18) * dissolve * fade;
	ALBEDO = mix(tint.rgb, vec3(1.0), rim * 0.6) * 1.8;
	ALPHA = clamp(a, 0.0, 1.0);
}
