shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://assets/client/greyline/breakage/age.gdshaderinc"

uniform sampler2D fabric : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec2 lane;

void vertex() {
	lane = (MODEL_MATRIX * vec4(VERTEX,1.)).xz;
}

void fragment() {
	vec4 wear = weather_at(lane);
	float fringe = smoothstep(.85,1.19,abs(lane.x));
	float torn = .48*wear.x + .29*wear.w + .23*wear.y + fringe*.22;
	if (torn > .86 || (wear.z > .75 && torn > .62)) discard;
	float nap = smoothstep(.49,.83,torn);
	vec3 wool = texture(fabric,lane/2.4+vec2(.5,0.)).rgb;
	wool *= .45+.56*wear.w;
	ALBEDO = mix(wool,vec3(.289,.209,.138)*(.51+.62*wear.w),nap);
	SPECULAR = .14;
	ROUGHNESS = .94;
}
