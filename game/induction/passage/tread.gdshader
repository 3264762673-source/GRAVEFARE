shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://assets/client/greyline/breakage/age.gdshaderinc"

// Safety paint is worn down to the identical stone underneath it, including
// the same puddles. Neither alpha blending nor another overlay is needed.
uniform sampler2D surface_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform sampler2D damp : filter_linear_mipmap, repeat_enable;
uniform sampler2D hazard : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool painted = false;
varying vec2 lane;

void vertex() {
	lane = (MODEL_MATRIX * vec4(VERTEX,1.)).xz;
}

void fragment() {
	vec2 uv = lane/3.;
	vec4 age = weather_at(lane);
	vec4 grit = texture(scale_map,lane * .78);
	float grainy = texture(grain,uv).r;
	float pool = texture(damp,lane*.093).r;
	float x = abs(lane.x-30.);
	float edge = smoothstep(1.47,2.72,x+.21*(age.x-.5));
	float track = 1.-smoothstep(.09,.4,abs(x-.71+.21*(age.y-.5)));
	float wet = smoothstep(.46,.65,pool+.14*grainy+.08*age.y-.10*edge);
	vec3 stone = texture(surface_texture,uv).rgb * vec3(.95,.92,.87);
	stone = eroded_paving(stone,age,wet,edge);
	float silt = smoothstep(.53,.81,.66*grit.r+.24*age.y+.28*edge)*(1.-wet*.78);
	stone = mix(stone,vec3(.23,.144,.08)*(.51+.78*grit.a),silt*.73);
	stone *= (1.-.33*edge)*(1.-.26*wet);
	float paint = 0.;
	if (painted) {
		float rim = abs(UV.x-.5);
		float loss = .43*grit.r+.25*age.x+.24*grit.a+.28*rim+.59*age.z+.12*grainy;
		paint = 1.-smoothstep(.61,.78,loss);
		vec3 bars = texture(hazard,UV*vec2(.5,18.)).rgb;
		stone = mix(stone,bars*(.67+.59*grit.a),paint);
	}
	ALBEDO = stone;
	ROUGHNESS = mix(clamp(.61+.28*grainy-.19*track-.11*paint+.16*silt,.32,.96),.16,wet);
	SPECULAR = mix(.34,.52,wet);
	NORMAL_MAP = texture(normal_map,uv).rgb;
	NORMAL_MAP_DEPTH = mix(.92,.19,wet);
}
