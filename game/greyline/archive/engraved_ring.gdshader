shader_type spatial;
render_mode unshaded;

uniform float copied : hint_range(0.0, 1.0) = 0.0;
uniform float paused : hint_range(0.0, 1.0) = 0.0;
varying vec2 point;

void vertex() {
	point = VERTEX.xz;
}

void fragment() {
	float cursor = atan(point.x, point.y) / TAU + 0.5;
	float index = cursor * 47.0;
	float aa = clamp(fwidth(index), 0.025, 0.42);
	float slot = 1.0 - smoothstep(0.31 - aa, 0.31 + aa, abs(fract(index) - 0.5));
	float lit = 1.0 - step(copied + 0.0001, (floor(index) + 1.0) / 47.0);
	vec3 brass = mix(vec3(0.58, 0.265, 0.048), vec3(0.94, 0.18, 0.057), paused);
	ALBEDO = mix(vec3(0.064, 0.044, 0.03), mix(brass, vec3(0.26, 0.88, 0.93), lit), slot);
}
