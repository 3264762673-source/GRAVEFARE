shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/scale.gdshaderinc"

// A common datum across the shaft lets the tide mark continue around each
// corner. The overhead blocks have a separate carbon and seepage treatment.
uniform sampler2D facing : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D grain : hint_roughness_r, repeat_enable, filter_linear_mipmap;
uniform vec3 tint : source_color = vec3(.63, .53, .46);
uniform float tiles_per_metre = .66667;
uniform bool overhead = false;
uniform float floor_y = -5.;
varying vec2 surface;
varying float height;

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	vec3 n = abs(normalize(MODEL_NORMAL_MATRIX * NORMAL));
	surface = n.y > .7 ? p.xz : vec2(n.x > n.z ? p.z : p.x, p.y);
	height = p.y - floor_y;
}

void fragment() {
	vec2 uv = surface * vec2(tiles_per_metre, -tiles_per_metre);
	vec3 stone = texture(facing, uv).rgb * tint;
	vec4 wear = weather_at(surface);
	float mortar = texture(grain, uv).r;
	vec2 cut = texture(relief, uv).rg - .5;
	float damp_edge = height - .93 + .129 * (wear.w - .5) + .045 * (wear.y - .55);
	float tide = 1. - smoothstep(-.18, .18, damp_edge);
	float salt = 1. - smoothstep(.012, .078 + fwidth(height), abs(damp_edge));
	float seep = smoothstep(.49, .83, wear.y + .20 * wear.x);
	float lime = smoothstep(.58, .9, wear.x + .24 * (wear.w - .52) + .18 * wear.z);
	float crack = smoothstep(.1, .7, wear.z);
	if (overhead) {
		// Soot held in the joints, pale blooms where leaks washed it away.
		stone *= .52 + .64 * wear.x;
		stone += vec3(.102, .106, .089) * lime * (.36 + .64 * mortar);
	} else {
		stone = weeping_wall(stone, wear, height);
		stone = mix(stone, vec3(.29, .35, .31) * (.4 + .72 * stone.r), .38 * seep);
		stone *= 1. - .21 * tide;
		stone += vec3(.23, .20, .131) * salt * (.33 + .67 * wear.w);
	}
	ALBEDO = stone * (1. - .38 * crack);
	float pits = .015 * stone.r - .01 * crack + .006 * wear.w + .004 * lime;
	NORMAL = pitted(VERTEX, NORMAL, pits);
	NORMAL = normalize(NORMAL + .63 * (TANGENT * cut.x + BINORMAL * cut.y));
	ROUGHNESS = clamp(.38 + .57 * mortar + .15 * lime - .28 * tide - .16 * seep, .31, .97);
	SPECULAR = .34;
}
