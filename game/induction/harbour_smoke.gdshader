shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;
uniform float clock;
uniform float seed;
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
	float y=1.-UV.y;
	float x=UV.x-.68+.41*y;
	vec2 p=vec2(x*5.+seed,y*8.-clock*.52);
	float n=0.;
	for(int i=0;i<5;i++){
		n+=noise2(p)*exp2(-1.-float(i));
		p=mat2(vec2(1.83,.93),vec2(-.93,1.83))*p;
	}
	float w=.115+.25*y;
	float smoke=(1.-smoothstep(.15,1.18,abs(x)/w+.95-1.86*n))*(1.-smoothstep(.54,1.,y));
	float fire=max(0.,1.-length(vec2(x*4.75,y*4.))+n*.89-.45);
	float halo=exp(-length(vec2(x*7.,y*6.)));
	vec3 col=mix(vec3(.034,.041,.06),vec3(.19,.163,.17),n);
	col+=vec3(1.,.29,.044)*(.94*halo+fire*fire*3.);
	ALBEDO=col;
	ALPHA=clamp(.76*smoke+halo+.4*fire,0.,1.)*smoothstep(.0,.035,y)*smoothstep(.0,.1,min(UV.x,1.-UV.x));
}
