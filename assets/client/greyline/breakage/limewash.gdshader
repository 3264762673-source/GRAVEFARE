shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/scale.gdshaderinc"

// Flaking two-tone limewash over the old warehouse masonry. Pick one
// gravity-aligned projection per face, including the sill and door returns.
uniform sampler2D brick : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec2 wall;
varying float elevation;

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	vec3 side = abs(MODEL_NORMAL_MATRIX * NORMAL);
	wall = side.y > .7 ? p.xz : vec2(side.x > side.z ? p.z : p.x, p.y);
	elevation = p.y;
}

void fragment() {
	vec4 wear = weather_at(wall);
	vec3 masonry = texture(brick, wall * vec2(.57, -.81)).rgb;
	float stripe = abs(elevation - 1.68 + .017*(wear.w-.5));
	float line = 1. - smoothstep(.036,.066+fwidth(elevation),stripe);
	vec3 distemper = mix(vec3(.18,.31,.30),vec3(.56,.523,.436),step(1.68,elevation));
	distemper = mix(distemper,vec3(.78,.526,.19),line);
	float loss = smoothstep(.32,.55,1.-wear.x+.27*(wear.w-.53)+wear.z*.73);
	vec3 face = mix(distemper * (.59+.63*masonry.r), masonry*vec3(.82,.48,.38),loss);
	face = weeping_wall(face,wear,elevation);
	float carbon = smoothstep(2.9,4.68,elevation+.38*wear.y);
	face *= 1.-.58*carbon;
	ALBEDO = face;
	ROUGHNESS = mix(.66,.96,loss);
	NORMAL = pitted(VERTEX, NORMAL, masonry.r*.02 - .008*(loss+wear.z)+.003*wear.w);
	SPECULAR = .19;
	EMISSION = face * vec3(.088,.113,.125);
}
