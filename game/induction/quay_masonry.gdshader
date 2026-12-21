shader_type spatial;
uniform sampler2D blocks : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D joints : hint_normal,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D grit : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
varying vec2 wall;
varying float course;
void vertex(){
	wall=(VERTEX.xy+.5)*vec2(3.44,3.15);
	course=abs(float(INSTANCE_ID)-16.*step(16.,float(INSTANCE_ID)));
}
void fragment(){
	vec2 uv=vec2(wall.x+course*3.46,wall.y);
	float y=wall.y-.295;
	float dirt=texture(grit,uv*.24).g;
	float streak=texture(grit,uv*vec2(.78,.073)).r;
	float damp=1.-smoothstep(.12,.93,y-.48*dirt-.34*streak);
	float occlusion=smoothstep(0.,.39,min(wall.x,3.44-wall.x))*.42+.58;
	occlusion*=.65+.35*smoothstep(.0,.38,2.88-y);
	vec3 base=texture(blocks,uv*vec2(.21,.27)).rgb;
	base*=mix(vec3(.48,.54,.57),vec3(.95,.91,.84),streak*.74+dirt*.46);
	ALBEDO=base*occlusion*mix(vec3(1.),vec3(.28,.41,.42),damp);
	NORMAL_MAP=texture(joints,uv*vec2(.21,.27)).rgb;
	ROUGHNESS=mix(.82,.29,damp);
	float d=length(vec2(wall.x-1.72,(y-2.94)*.75));
	float lit=1.-step(.5,mod(course,2.));
	EMISSION=base*vec3(1.,.42,.083)*lit*exp(-d*1.7)*1.64*occlusion;
}
