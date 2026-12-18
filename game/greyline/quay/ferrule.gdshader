shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

uniform sampler2D wear : filter_linear_mipmap, repeat_enable;
uniform sampler2D rough : filter_linear_mipmap, repeat_enable;
uniform vec3 sky : source_color = vec3(0.44,0.59,0.73);
varying vec3 pos;
varying vec3 world_normal;

void vertex() {
	pos = (MODEL_MATRIX *vec4(VERTEX,1.)).xyz;
	world_normal = MODEL_NORMAL_MATRIX*NORMAL;
}

void fragment() {
	vec3 n=normalize(world_normal);
	vec3 eye=normalize(CAMERA_POSITION_WORLD-pos);
	vec2 coord=vec2(pos.x+.21*pos.z,pos.y+.07*pos.x+pos.z*.41);
	float patina=texture(wear,coord*.748).r;
	float water=texture(rough,coord*vec2(1.22,.24)).r;
	vec3 re=reflect(-eye,n);
	float sunrise=pow(max(0.,dot(re,normalize(vec3(.48,.19,-1.)))),10.);
	float fresnel=pow(1.-clamp(abs(dot(n,eye)),0.,1.),3.);
	vec3 metal=COLOR.rgb*(.45+patina*.57);
	float copper=step(metal.b,metal.r);
	ROUGHNESS=clamp(.145+water*.49,.12,.84);
	METALLIC=.59+.16*copper;
	ALBEDO=metal*.65;
	vec3 sunset=vec3(1.,.72,.39);
	vec3 bounce=mix(sky,sunset,step(0.,re.x));
	EMISSION=metal*.18+sunset*sunrise*(1.2-water)*.77+bounce*fresnel*(.37+patina*.36);
	if(UV.x>2.5) {
		EMISSION=vec3(1.,.66,.23)*(.83+.16*patina)+vec3(.27,.21,.14)*max(0.,n.z);
		ALBEDO=vec3(.27,.14,.042);
	}
}
