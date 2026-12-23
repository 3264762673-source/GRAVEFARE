shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/scale.gdshaderinc"

// The car, retracting seals and pivoting ramp use the face of the stock
// before animation. Only the fixed drawer banks share a wall-wide stain.
uniform sampler2D plate : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D grain : hint_roughness_r, repeat_enable, filter_linear_mipmap;
uniform vec3 coat : source_color = vec3(.202, .249, .275);
uniform vec3 enamel_light : source_color = vec3(0.);
uniform float metal = .64;
uniform float rough = .48;
uniform float frequency = 1.;
uniform bool copper = false;
uniform bool vertical_slide = false;
uniform bool cabinets = false;
uniform bool walkway = false;
uniform bool crosswise = false;
uniform bool stock_edges = true;
varying vec2 face;
varying float up;
varying float travel_lane;

void vertex() {
	vec3 p = VERTEX;
	vec3 n = NORMAL;
	if (cabinets) {
		p = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
		n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	}
	up = n.y;
	// Vertical slides keep the same x/z registration at both stops.
	if (vertical_slide) {
		p.xz += MODEL_MATRIX[3].xz;
	}
	face = abs(n.y) > .7 ? p.xz : vec2(abs(n.x) > abs(n.z) ? p.z : p.x, p.y);
	face *= frequency;
	travel_lane = crosswise ? p.z : p.x;
}

void fragment() {
	vec4 wear = weather_at(face * 1.83 + vec2(.4, 1.76));
	vec2 uv = face * vec2(1., -1.);
	vec3 iron = texture(plate, uv).rgb;
	vec2 cut = texture(relief, uv).rg - .5;
	float tooth = texture(grain, uv).r;
	vec2 rim = min(UV, 1. - UV);
	vec2 edge = 1. - smoothstep(vec2(0.), min(vec2(.072), .023 + .7 * fwidth(UV)), rim);
	float polish = stock_edges ? max(edge.x, edge.y) : 0.;
	float crown = smoothstep(.62, .98, up);
	float traffic = walkway ? crown * (1. - smoothstep(.44, 1.35, abs(travel_lane) + .22 * wear.w)) : 0.;
	float exposed = max(polish * (.33 + .67 * wear.w), .75 * traffic);
	float stain = .56 * wear.x + .26 * wear.y + .18 * wear.w;
	float flake = smoothstep(.47, .69, stain + .25 * wear.z - .19 * exposed);
	float scar = smoothstep(.26, .48, wear.z + .28 * polish * wear.x);
	float rust = flake * (1. - .85 * exposed);
	vec3 bare = copper ? vec3(.84, .61, .33) : vec3(.48, .512, .51);
	vec3 oxide = copper ? vec3(.126, .285, .237) : vec3(.431, .193, .082);
	vec3 paint = coat * (.58 + 1.34 * iron + .23 * wear.w);
	paint = mix(paint, bare, .56 * exposed + .18 * scar);
	paint = mix(paint, oxide * (.37 + .86 * wear.w), .86 * rust);
	paint *= 1. - .48 * scar - .27 * wear.y * (1. - crown);
	ALBEDO = paint;
	METALLIC = mix(mix(metal, .81, exposed), .076, rust);
	ROUGHNESS = clamp(rough + .5 * (tooth - .48) + .39 * rust - .18 * exposed, .22, .96);
	NORMAL = pitted(VERTEX, NORMAL, .0027 * wear.w - .0038 * scar - .0026 * flake);
	NORMAL = normalize(NORMAL + .84 * (TANGENT * cut.x + BINORMAL * cut.y));
	EMISSION = enamel_light;
}
