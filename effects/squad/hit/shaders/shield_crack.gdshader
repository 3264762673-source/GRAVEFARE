shader_type canvas_item;
// Squad-mode shield-hit crack overlay (SQ-FX-A). A faint blue hex-grid "glass" that flashes around
// the screen edge when a hero with a shield takes a hit; alpha = strength, fades out in script.
uniform vec4 crack_color : source_color = vec4(0.55, 0.85, 1.0, 1.0);
uniform float strength : hint_range(0.0, 1.0) = 0.0;

float hex_dist(vec2 p) {
	p = abs(p);
	return max(dot(p, normalize(vec2(1.0, 1.73))), p.x);
}

void fragment() {
	vec2 c = (SCREEN_UV - 0.5) * 2.0;
	c.x *= 1.15;
	float r = length(c);
	vec2 hp = c * 6.0;
	float lines = abs(fract(hex_dist(hp)) - 0.5);
	float grout = 1.0 - smoothstep(0.40, 0.5, lines);
	float mask = smoothstep(0.35, 0.95, r);
	COLOR = vec4(crack_color.rgb, grout * mask * strength);
}
