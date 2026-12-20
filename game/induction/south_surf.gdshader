shader_type spatial;
render_mode unshaded, cull_disabled;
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
void vertex(){
	ground = VERTEX.xz + vec2(0., -9.);
	float deep = smoothstep(4.,12.,-ground.y);
	VERTEX.y = -.026 + deep*(.14*sin(ground.y*2.8-clock*2.4+.31*ground.x)+.06*sin(ground.x*2.2+clock));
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
	float breaker = sin(g.y*3.3+g.x*.42-clock*2.5+2.*a);
	color += vec3(.54,.74,.78)*(foam*(.42+.62*r)+ocean*(.32*glint+smoothstep(.84,1.,breaker)*b*.5));
	color += vec3(.8,.3,.036)*glint*wet*(1.-smoothstep(.0,3.,abs(g.x+4.5+g.y*.16)));
	color += vec3(.75,.31,.072)*flash*exp(-length(g-vec2(0.,-1.5))*.58);
	ALBEDO = mix(color,vec3(.08,.186,.25),smoothstep(10.,27.,-g.y)*.82);
}
