shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
// Riveted retaining slabs and the worn track bed. Project on the dominant
// face once, hiding the original stock geometry's repeating rock pattern.
uniform sampler2D iron : repeat_enable, filter_linear_mipmap;
uniform sampler2D stains : repeat_enable, filter_linear_mipmap;
varying vec2 surface;
varying float height;
varying float deck;

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 side = abs(MODEL_NORMAL_MATRIX * NORMAL);
	deck = step(max(side.x, side.z), side.y);
	surface = side.x > side.z ? p.zy : p.xy;
	surface = mix(surface, p.xz, deck);
	height = p.y;
}

void fragment() {
	vec2 cell = surface / vec2(3.018, 1.74);
	float grain = texture(iron, cell * vec2(0.84, 0.61)).r;
	float salt = texture(stains, surface * vec2(0.068, 0.027)).r;
	float plate = fract(dot(floor(cell), vec2(0.403, 0.247)));
	vec2 seam = 0.5 - abs(fract(cell) - 0.5);
	vec2 px = clamp(fwidth(cell), vec2(0.00001), vec2(0.10));
	vec2 line = 1.0 - smoothstep(vec2(0.0), vec2(0.009) + px, seam);
	float lip = max(line.x, line.y);
	float base = mix(0.44, 1.0, smoothstep(0.0, 3.0, height));
	base = mix(base, 0.73, deck);
	vec3 enamel = mix(vec3(0.041, 0.078, 0.096), vec3(0.16, 0.123, 0.086), salt);
	enamel *= (0.53 + 0.91 * grain + 0.17 * plate) * base;
	vec4 wear = weather_at(surface);
	enamel = mix(enamel,weeping_wall(enamel,wear,height),.62);
	ALBEDO = mix(enamel, vec3(0.017, 0.022, 0.024), lip * 0.73);
	METALLIC = (.37 - .21 * deck) * (1.0 - .76*wear.y);
	ROUGHNESS = clamp(0.49 + salt * 0.21 + .17 * wear.x + deck * 0.19 + 0.07 * lip, 0.38, 0.94);
	SPECULAR = 0.27 - deck * 0.13;
	EMISSION = enamel * (0.17 + 0.09 * (1.0 - salt));
}
