shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;
varying vec3 dir;
void vertex(){dir=VERTEX;}
float h(vec2 p){
	vec3 a=fract(p.xyx*vec3(.1031,.103,.0973));
	a+=dot(a,a.yzx+33.33);
	return fract((a.x+a.y)*a.z);
}
float noise2(vec2 p){
	vec2 f=fract(p),i=floor(p);
	f=f*f*(3.-2.*f);
	return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+1.),f.x),f.y);
}
void fragment(){
	vec3 d=normalize(dir);
	vec2 p=d.xz/(max(.0,d.y)+.11)*2.;
	float n=0.;
	for(int i=0;i<6;i++){
		n+=noise2(p)*exp2(-float(i)-1.);
		p=mat2(vec2(1.8,1.),vec2(-1.,1.8))*p;
	}
	float moon=distance(d,normalize(vec3(.34,.355,-1.)));
	float rim=exp(-moon*4.);
	float cloud=smoothstep(.28,.69,n);
	vec3 sky=mix(vec3(.028,.062,.115),vec3(.31,.48,.62),exp(-max(d.y,0.)*4.7));
	sky+=vec3(.25,.48,.7)*rim;
	sky+=vec3(.66,.82,1.)*(1.-smoothstep(.042,.044,moon));
	sky=mix(sky,vec3(.055,.089,.147)+rim*vec3(.084,.14,.19),cloud*.93);
	sky+=vec3(.9,.34,.11)*exp(-abs(d.y-.095)*10.)*(.14+.58*exp(-5.*abs(d.x+.54))+.58*exp(-5.*abs(d.x-.81)));
	ALBEDO=sky;
	EMISSION=vec3(.21,.38,.54)*exp(-moon*13.)*(1.-.84*cloud);
}
