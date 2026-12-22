shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/scale.gdshaderinc"

uniform sampler2D forge : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool iron = false;
varying vec2 axis;
varying vec2 face;
varying vec2 half_size;
varying float high;
varying float height;

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	high = abs(NORMAL.y);
	height = p.y;
	face = high > .6 ? VERTEX.xz : (abs(NORMAL.x) > .5 ? VERTEX.zy : VERTEX.xy);
	half_size = abs(face);
	axis = high > .6 ? p.xz : (abs(NORMAL.x) > .5 ? p.zy : p.xy);
}

void fragment() {
	vec4 age = weather_at(axis);
	float sand = texture(forge,axis*vec2(.46,.31)).r;
	vec2 aa = max(fwidth(face),vec2(.002));
	vec2 from_edge = half_size - abs(face);
	float near_edge = min(from_edge.x,from_edge.y);
	float rim = 1. - smoothstep(.008,.027+max(aa.x,aa.y),near_edge);
	float bay = iron ? 1.363 : 2.39;
	float d = abs(fract((face.x+half_size.x)/bay+.5)-.5)*bay;
	float seam = (1.-smoothstep(.008,.021+aa.x,d))*(1.-smoothstep(.025,.2,aa.x));
	float tide = (1.-smoothstep(.06,.791,height+.178*(age.w-.5)));
	float front = (1.-high)*(1.-smoothstep(.31,.38,half_size.y-face.y+.11*(age.y-.59)));
	float crust = smoothstep(.35,.62,.44*age.x+.28*age.y+.28*age.w+.27*age.z);
	vec3 cement = mix(vec3(.25,.24,.213),vec3(.515,.48,.408),sand);
	vec3 face_colour = iron ? vec3(.114,.223,.232) : mix(cement,vec3(.146,.254,.261),front);
	face_colour = mix(face_colour,iron ? vec3(.418,.148,.053) : cement*.76,crust*.82);
	face_colour = weeping_wall(face_colour,age,height);
	float chip = rim * smoothstep(.19,.74,age.w+.18*age.x);
	face_colour = mix(face_colour,vec3(.54,.448,.302),.61*chip);
	float bleed = smoothstep(.44,.86,.66*age.y+.34*age.x);
	face_colour *= (.73+.61*sand)*(1.-.68*seam)*(1.-.44*tide);
	face_colour *= mix(vec3(1.),vec3(.71,.463,.337),bleed*.84);
	NORMAL = pitted(VERTEX,NORMAL,.007*sand-.013*seam+.005*chip-.008*age.z);
	ALBEDO = face_colour;
	METALLIC = iron ? .63*(1.-.84*crust) : .08 + .26*chip;
	ROUGHNESS = clamp(.81-.36*tide+.19*crust-.27*chip,.29,.97);
	EMISSION = face_colour*mix(vec3(.209,.249,.298),vec3(.114,.119,.116),tide);
}
