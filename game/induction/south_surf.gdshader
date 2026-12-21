shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;
uniform float clock = 0.0;
uniform float flash = 0.0;
varying vec2 ground;
float hash21(vec2 p) {
	vec3 q = fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
	vec2 i=floor(p), f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(hash21(i),hash21(i+vec2(1.,0.)),f.x),
		mix(hash21(i+vec2(0.,1.)),hash21(i+1.),f.x),f.y);
}
float swell(vec2 g) {
	float deep=smoothstep(4.,18.,-g.y);
	float wave=sin(g.y*1.54-clock*2.32+.62*sin(g.x*.67)+g.x*.23);
	float drift=sin(g.x*.84-g.y*.88+clock*1.46);
	return -.028+deep*(.25*wave+.095*drift+.17*pow(max(0.,wave),4.)+.15*sin(g.y*.62-clock*1.08+g.x*.21));
}
void vertex(){
	ground=VERTEX.xz+vec2(0.,-9.);
	float h=swell(ground);
	VERTEX.y=h;
	NORMAL=normalize(vec3(h-swell(ground+vec2(.13,0.)),.13,h-swell(ground+vec2(0.,.13))));
}
void fragment(){
	vec2 g = ground;
	float a = noise2(g*1.7);
	float b = noise2(g*9.8);
	float r = noise2(g*vec2(3.,17.)+vec2(0.,-clock*1.5));
	float grain = noise2(g*88.);
	float wash = -g.y - 7.4 + 1.27*sin(clock*1.45+g.x*.3)+.52*sin(g.x*1.4+clock)+a*.85+r*.29;
	float wet=smoothstep(-4.,.0,wash);
	float ocean=smoothstep(-.12,.15,wash);
	vec3 sand = vec3(.26,.185,.123)*(.42+.6*a+.36*b+.24*grain);
	sand = mix(sand, vec3(.063,.082,.091)*(.52+a+b*.4),wet);
	vec3 water = mix(vec3(.008,.047,.078),vec3(.067,.221,.29),r*.85+a*.21);
	float glint = pow(max(0.,r*.86+b*.29),6.);
	vec3 color=mix(sand,water,ocean);
	float foam = 1.-smoothstep(.0,.75,abs(wash-.18)+.23*b);
	float breaker = sin(g.y*1.54-clock*2.32+.62*sin(g.x*.67)+g.x*.23+.84*(b-.5));
	color += vec3(.54,.74,.78)*(foam*(.42+.62*r)+ocean*(.32*glint+smoothstep(.84,1.,breaker)*b*.5));
	color += vec3(.8,.3,.036)*glint*wet*(1.-smoothstep(.0,3.,abs(g.x+4.5+g.y*.16)));
	color += vec3(.75,.31,.072)*flash*exp(-length(g-vec2(0.,-1.5))*.58);
	float farsea=smoothstep(12.,57.,-g.y);
	float jitter=(a-.5)*1.7+(r-.5)*1.9;
	float lane=abs(g.x+jitter+.34*g.y);
	float streak=pow(max(0.,r*.86+b*.25),4.);
	vec3 moon=vec3(.4,.61,.72)*exp(-lane*.45);

	vec3 reflection=streak*moon*1.75*ocean;
	float crest=smoothstep(.64,.98,breaker+.3*(b-.5))*smoothstep(.37,.91,b*.62+r*.58);
	float ripples=noise2(g*vec2(2.8,7.4)-vec2(.23,.72)*clock);
	vec3 spray=vec3(.37,.51,.58)*crest*(.33+ripples)*ocean;
	float silver=exp(-abs(g.x+jitter+.34*g.y)*.21)*ripples;
	reflection+=vec3(.34,.49,.58)*silver*smoothstep(.62,.87,r)*ocean;
	ALBEDO=mix(color*vec3(.64,.65,.67),vec3(.039,.058,.076),farsea);
	ROUGHNESS=mix(.82,.42,wet);
	SPECULAR=.26;
	NORMAL=normalize(NORMAL+vec3((a-.5)*.08,(r-.5)*.29,.0)*wet);
	EMISSION=mix(spray+reflection+vec3(.078,.155,.202)*ocean*(.54+r*.45)+vec3(.12,.18,.225)*foam,vec3(.16,.245,.325),farsea*.82);

}
