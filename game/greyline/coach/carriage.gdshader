shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform mat4 mount;
uniform vec3 eye;
uniform float current;
uniform float sun;
uniform float buzz;
uniform float echo;
uniform float pressure;
uniform float rider_depth = 0.;
uniform vec4 fare_shadow = vec4(-10.,-10.,0.,0.);
uniform float swing;
uniform float flutter;
uniform float slip;
uniform float pull;
uniform float grasp;
uniform int motion=0;
uniform sampler2D scuff : filter_linear_mipmap,repeat_enable;
uniform sampler2D tide : filter_linear_mipmap,repeat_enable;
uniform sampler2D pitting : filter_linear_mipmap,repeat_enable;
varying vec3 p;
varying vec3 n;
varying vec3 grain;
varying float key;
varying float lit;

void vertex(){
	vec3 pt=VERTEX;
	mat4 model=mount*MODEL_MATRIX;
	vec3 pos=(model*vec4(pt,1.0)).xyz;
	if (motion==1){
		// Both ends of the shoulder strap stay pinned to the brass lugs.
		float wt=1.-smoothstep(.025,.187,pt.y);
		pt.y-=wt*(.109*pull+.029*swing);
		pt.x+=wt*swing*.148;
		pt.z+=wt*(.062*swing+.022*pull);
	}
	if (motion==2){
		float x=pt.x+.08;
		// A thin die-stamped brass fare keeps a little spring at the edge.
		pt.z+=x*x*(flutter*.086+.021)+.0035*pt.y*slip;
	}
	if (motion==3){
		float falloff=max(0.,1.-length((pos.xz-vec2(.292,.377))*vec2(3.6,4.6)));
		pt.y-=pressure*max(0.,falloff)*.02;
		// The right leather pad travels on its original two supports.
		// Leave the adjacent place, metal frame and backrest untouched.
		if (UV2.y==4. && pos.x>0. && pos.y<.47 && pos.z>.27){
			pt.y-=rider_depth*smoothstep(.35,.45,pos.y);
		}
	}
	if (motion==4){
		// Recessed hinges move with the coach. Only the handle below swings.
		float a=swing*(1.+.17*sin(pt.x*3.))*smoothstep(.015,.08,-pt.y);
		pt.x-=pt.y*sin(a);
		pt.y*=cos(a);
	}
	if (UV2.y==14.){
		float knuckles=1.-smoothstep(-.025,.027,pt.y);
		float uncurl=(1.-grasp)*knuckles;
		pt.z+=.053*uncurl;
		pt.y+=.043*uncurl;
		pt.x+=uncurl*pt.x*.22;
	}
	VERTEX=pt;
	p=(model*vec4(pt,1.0)).xyz;
	n=normalize(mat3(mount)*MODEL_NORMAL_MATRIX*NORMAL);
	// Use the local casting as texture space so wear stays fixed to each prop.
	grain=pt;
	float nearest=floor(p.x/1.6+.5)*1.6;
	float index=clamp(abs(nearest)*.16,.0,1.);
	lit=smoothstep(.0,.115,current-.02-index*.82);
	key=exp(-1.47*abs(p.x-nearest))*smoothstep(-.06,1.9,p.y);
}
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float fare_bar(vec2 q, vec2 span) {
	vec2 edge = abs(q)-span;
	return max(edge.x,edge.y);
}

// Units are millimetres on the existing ticket mesh. The annular die on
// the tear-off end still has a solid centre when the child uncovers it.
vec3 last_fare(vec2 q, float patina, float wear, float glint) {
	float four = min(fare_bar(q-vec2(-19.,1.),vec2(3.,23.)),
			fare_bar(q-vec2(-29.,-4.),vec2(13.,3.)));
	four=min(four,fare_bar(q-vec2(-39.,9.),vec2(3.,14.)));
	vec2 pair=q-vec2(12.,0.);
	pair.y=abs(pair.y)-11.;
	float eight=abs(fare_bar(pair,vec2(11.,11.)))-2.95;
	float frame=abs(fare_bar(q,vec2(74.,38.)))-1.5;
	float die=abs(length(q-vec2(58.,0.))-11.)-1.65;
	float etch=min(min(four,eight),min(frame,die));
	etch=min(etch,abs(q.x-38.)-1.35);
	float dark=1.-smoothstep(-.85,1.,etch);
	float rim=1.-smoothstep(.0,1.8,abs(etch-1.3));
	float line=abs(q.x+.46*q.y-mix(-120.,100.,slip));
	float sweep=(1.-smoothstep(1.,29.,line))*.44;
	vec3 brass=mix(vec3(.68,.263,.045),vec3(1.,.705,.24),.22+.60*wear);
	brass*=.84-.24*patina+.056*cos(q.y*2.07)+.003*q.y;
	brass+=vec3(1.,.76,.44)*(rim*.48+sweep+.27*glint+.078);
	brass=mix(brass,vec3(.033,.149,.145),1.-smoothstep(2.,3.,abs(q.x+61.)));
	return mix(brass,vec3(.058,.03,.016),dark);
}

void fragment(){
	vec3 N=normalize(n);
	vec3 V=normalize(eye-p);
	float id=round(UV2.y);
	float ao=.26+.74*UV2.x;
	vec2 st=grain.xy+vec2(.25,.91)*grain.z;
	vec3 mark=texture(scuff,st*2.1).rgb;
	float wear=texture(pitting,st*5.52).r;
	float flood=texture(tide,st*.87).r;
	float scab=clamp(4.9*(wear-.63),.0,1.);
	float patina=smoothstep(.31,.94,scab*.58+flood*.62);
	float grainy=.4+.6*mark.y+.27*scab;
	vec3 base=COLOR.rgb*grainy;
	float metal=0.;
	float gloss=.22;
	float exponent=28.;
	if (id==1.){
		base=mix(COLOR.rgb*vec3(.67,.6,.57),COLOR.rgb*1.27,patina);
		metal=1.;
		gloss=.75;
		exponent=38.;
	}else if(id==2.){
		float line=texture(tide,st*vec2(.72,7.4)).r;
		base*=.48+1.16*line;
		gloss=.33;
	}else if(id==3.){
		base=mix(base,COLOR.rgb,.41);
		gloss=.43;
		exponent=64.;
	}else if(id==4.){
		float cracks=1.-smoothstep(.038,.113,abs(wear-.635));
		float worn=smoothstep(.62,.85,flood*.64+scab*.51);
		base=mix(base,vec3(.49,.315,.17),worn*cracks*.47);
		base*=.72+.38*scab;
		gloss=.54;
		exponent=13.;
	}else if(id==5. || id==14.){
		float close=1.-smoothstep(.0017,.004,length(fwidth(st)));
		float thread=.91+close*.09*sin(815.*st.x)*sin(850.*st.y);
		base=mix(base,COLOR.rgb,.35)*thread;
		gloss=.12;
		exponent=8.;
	}else if(id>=6. && id<=8.){
		float on=lit;
		if (id==7.) on=max(.11,sun*.95);
		if (id==8.) on=1.-lit;
		base*=mix(.28,1.05,on);
	}
	vec3 warm=vec3(1.,.62,.31);
	vec3 cold=mix(vec3(.24,.55,.92),vec3(1.,.802,.56),sun);
	float H=max(.0,N.y);
	float glow=lit*(.78+.32*key);
	float lamp=.15+.13*buzz+glow;
	vec3 L=normalize(vec3(-.37,1.,.29));
	vec3 window=normalize(vec3(.27,.64,-.74));
	float edge=pow(1.-sat(abs(dot(V,N))),3.);
	float reflection=pow(sat(dot(N,normalize(L+V))),exponent);
	float mirror=pow(sat(dot(N,normalize(window+V))),exponent);
	vec3 R=reflect(-V,N);
	float strip=exp(-9.*abs(R.y-.38))*.86 + .92*pow(sat(R.y),27.);
	float rim=edge;
	vec3 ambient=vec3(.268,.377,.493)+warm*(echo*.36+lamp*.34);
	float shade=1.-smoothstep(.65,1.52,p.z);
	vec3 body=base*(ambient + warm*(.73+.34*H)*lamp*sat(dot(N,L)) + cold*(.54+sun*.4)*sat(dot(N,window)));
	body+=(gloss*(.13+.45*scab))*(reflection*warm*lamp + cold*(mirror*.79+.24*rim));
	body+=(metal*.41+.12*gloss)*((warm*glow+cold)*.63*strip+.48*edge*cold);
	body+=base*warm*(.26+.68*key)*glow*(.14+.87*shade);
	if(id==6. || id==7.) body=mix(base*.12,COLOR.rgb*(1.09+.26*key),id==6.?lit:max(.08,sun));
	if (id==4.){
		float shade_bag=1.-smoothstep(.07,.235,length((p.xz-vec2(.29,.4))*vec2(.81,1.33)));
		body*=1.-pressure*.81*shade_bag;
		float pad_load=1.-smoothstep(.14,.31,length((p.xz-vec2(.315,.512))*vec2(.93,1.25)));
		body*=1.-smoothstep(0.,.022,rider_depth)*.55*pad_load*(1.-smoothstep(.45,.49,p.y));
		// Needle channels and press-formed ribs in the leather.
		float dist=abs(grain.x)-.293;
		float rib=abs(fract(dist*12.25+.5)-.5);
		float cover=(1.-smoothstep(.186,.226,abs(dist)))*smoothstep(.466,.50,p.y)*(1.-smoothstep(.771,.808,p.y));
		float thread=smoothstep(.37,.47,rib);
		body*=1.-cover*(.39*thread+.164*rib);
		body+=cover*vec3(.056,.082,.088)*(1.-smoothstep(.018,.103,abs(rib-.303)))*(.67+.33*glow);
		body+=vec3(.028,.065,.083)*edge;
	}
	if (id==10.){
		body+=vec3(.098,.179,.245)*lit;
	}
	body*=mix(.54,1.,smoothstep(.0,.56,p.y))*ao;
	body+=vec3(.012,.021,.044);
	body*=mix(.64,.97,sun*.82+lit*.18);
	if (motion==2) {
		body=last_fare(grain.xy*1000.,patina,wear,strip);
	} else if (motion==3 && id==4. && p.y<.49) {
		// The existing overhead key projects a soft shadow across the
		// cushion. Tighten it and return a little brass at contact.
		float h=fare_shadow.z;
		vec2 offset=p.xz-fare_shadow.xy+L.xz*(h/L.y);
		float s=fare_shadow.w;
		vec2 axis=vec2(sqrt(max(0.,1.-s*s)),s);
		vec2 local=vec2(dot(offset,axis),dot(offset,vec2(-s,axis.x)));
		float edge_dist=fare_bar(local,vec2(.08,.044));
		float penumbra=.012+.41*h;
		float contact=1.-smoothstep(.002,.14,h);
		float occlusion=1.-smoothstep(-penumbra,penumbra,edge_dist);
		body*=1.-(.27+.49*contact)*occlusion*(1.-smoothstep(.09,.16,h));
		body+=vec3(.079,.034,.008)*contact*(1.-smoothstep(.001,.027,abs(edge_dist-.006)));
	}
	ALBEDO=body;
}
