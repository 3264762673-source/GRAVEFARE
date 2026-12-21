shader_type spatial;
render_mode unshaded,cull_disabled,depth_draw_never,fog_disabled;
uniform float clock;
uniform float drift;
float hash(vec2 p){
	vec3 q=fract(p.xyx*vec3(.1031,.103,.0973));
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
	vec2 f=fract(p),i=floor(p);
	f=f*f*(3.-2.*f);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
void fragment(){
	vec2 p=UV*vec2(19.,2.3)+vec2(clock*.135,drift);
	float n=.55*noise2(p)+.28*noise2(p*2.5)+.17*noise2(p*5.2+vec2(clock*.12,0.));
	float y=1.-UV.y;
	float mist=(1.-smoothstep(.05,.88,y+.45-n))*(.23+.28*n);
	ALBEDO=mix(vec3(.20,.31,.44),vec3(.57,.75,.81),n);
	ALPHA=mist*smoothstep(0.,.15,y);
}
