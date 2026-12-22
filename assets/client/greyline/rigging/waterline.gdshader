shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/scale.gdshaderinc"

// The salt line and glazed courses wrap the whole room at one elevation.
uniform sampler2D brick : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float sill = 0.0;
varying vec2 wall;

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = abs(MODEL_NORMAL_MATRIX * NORMAL);
	wall = vec2(n.x > n.z ? p.z : p.x, p.y - sill);
}

void fragment() {
	vec4 wear = weather_at(wall);
	vec3 masonry = texture(brick, wall * vec2(.6667, -.6667)).rgb;
	vec2 spacing = vec2(.32, .20);
	vec2 delta = max(fwidth(wall), vec2(.001));
	vec2 edge = abs(fract(wall / spacing + .5) - .5) * spacing;
	vec2 joint = smoothstep(vec2(.002), vec2(.006) + delta, edge);
	float seam = 1. - min(joint.x, joint.y);
	float tiles = 1. - smoothstep(1.594, 1.6 + delta.y, wall.y);
	float lost = smoothstep(.55, .736, .57*wear.x + .27*wear.w + .16*wear.y + .65*wear.z);
	float rim = 1. - smoothstep(.012, .023 + delta.y, abs(wall.y - 1.537));
	float level = wall.y - .93 + .129*(wear.w-.5) + .045*(wear.y-.55);
	float wet = 1. - smoothstep(-.16, .12, level);
	float salt = 1. - smoothstep(.0, .046 + delta.y, abs(level));
	vec3 glaze = mix(vec3(.156, .357, .354), vec3(.675, .514, .31), rim);
	glaze = mix(glaze, vec3(.131, .129, .116), .86*seam);
	vec3 face = mix(vec3(.519,.503,.437), glaze, tiles);
	face = mix(face, masonry * vec3(.97,.674,.54), lost);
	face = weeping_wall(face, wear, wall.y);
	face *= (.77 + .36*masonry.r) * (1. - .28*wet);
	face += vec3(.206, .154, .087) * salt * wear.x;
	ALBEDO = face;
	NORMAL = pitted(VERTEX, NORMAL, .011*masonry.r - .006*tiles*seam - .019*lost - .007*wear.z);
	ROUGHNESS = mix(.89 - .37*tiles, .938, lost) - .226*wet;
	SPECULAR = .32;
	// Cool shaft light on the surviving glaze separates rushing silhouettes
	// from the wall, even when the red warning lamp is fading away.
	float intact = (1. - .64*seam) * (1. - .81*lost) * (1. - .37*wet);
	EMISSION = face * vec3(.148,.231,.266) + tiles * glaze * intact * vec3(.162,.324,.375);
}
