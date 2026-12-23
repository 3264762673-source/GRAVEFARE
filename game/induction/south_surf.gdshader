shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;
uniform float clock = 0.0;
uniform float flash = 0.0;
uniform sampler2D surface_texture : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D dune_n : hint_normal,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D dune_r : filter_linear_mipmap,repeat_enable;
uniform sampler2D chop : hint_normal,filter_linear_mipmap,repeat_enable;
uniform sampler2D shingle : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D shingle_n : hint_normal,filter_linear_mipmap_anisotropic,repeat_enable;
varying vec2 ground;
varying vec3 eye_local;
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
	eye_local=transpose(mat3(MODEL_MATRIX))*(CAMERA_POSITION_WORLD-(MODEL_MATRIX*vec4(VERTEX,1.)).xyz);
	NORMAL=normalize(vec3(h-swell(ground+vec2(.13,0.)),.13,h-swell(ground+vec2(0.,.13))));
}
void fragment(){
	vec2 g=ground;
	vec3 eye=normalize(eye_local);
	float horizon=smoothstep(25.,92.,-g.y);
	float drift=noise2(g*.54);
	float grain=noise2(g*3.6);
	vec2 beach_uv=g*.62+vec2(.07*drift);
	float wash=-g.y-7.45+1.1*sin(1.43*clock+g.x*.31)+.49*sin(g.x*1.42+clock)+.84*grain;
	float fringe=noise2(g*vec2(4.,8.)-clock*vec2(.19,1.45));
	float ocean=smoothstep(-.09,.18,wash+fringe*.21);
	float pool=smoothstep(.54,.78,drift*.59+grain*.41+.19*smoothstep(-10.,-2.,wash));
	float wet=max(smoothstep(-4.7,-.08,wash),pool*.9);
	vec3 grains=texture(surface_texture,beach_uv).rgb;
	float dry_rough=texture(dune_r,beach_uv).r;
	vec2 grit=texture(dune_n,beach_uv).rg*2.-1.;
	vec2 rock_uv=g*.48+vec2(.047*drift);
	float rubble=smoothstep(.24,.68,grain*.34+drift*.5+.17*(1.-wet));
	vec3 stone=texture(shingle,rock_uv).rgb;
	grit=mix(grit,texture(shingle_n,rock_uv).rg*2.-1.,rubble*.83);
	vec2 n1=texture(chop,g*vec2(.121,.21)+vec2(.023,-.082)*clock).rg*2.-1.;
	vec2 n2=texture(chop,g.yx*vec2(.44,.27)-vec2(.095,.027)*clock).gr*2.-1.;
	vec2 waves=(n1*.57+n2*.31)*(1.-horizon*.82);
	vec2 slopes=mix(grit*mix(.84,.41,wet),waves,ocean);
	vec3 n=normalize(NORMAL+mat3(VIEW_MATRIX)*mat3(MODEL_MATRIX)*vec3(slopes.x,0.,-slopes.y));
	NORMAL=n;
	float edge=pow(1.-clamp(dot(n,VIEW),.0,1.),4.);
	float breaker=sin(g.y*1.54-clock*2.32+.62*sin(g.x*.67)+g.x*.23+.93*(fringe-.5));
	float foam=1.-smoothstep(.05,.91,abs(wash-.22)+.25*grain);
	foam+=ocean*smoothstep(.76,1.,breaker)*smoothstep(.33,.77,grain*.47+fringe*.65);
	foam*=smoothstep(.14,.69,fringe+.37*n2.x)*(1.-horizon);
	vec3 bed=mix(grains*vec3(.19,.172,.164),stone*vec3(.34,.358,.39),rubble*.86)*(.74+.49*grain);
	bed*=mix(vec3(1.),vec3(.31,.42,.54),wet);
	vec3 sea=mix(vec3(.026,.129,.159),vec3(.034,.084,.146),smoothstep(6.,22.,-g.y));
	sea+=vec3(.022,.091,.082)*(fringe+.36*breaker);
	ALBEDO=mix(mix(bed,sea,ocean),vec3(.64,.8,.84),clamp(foam,0.,.92));
	ROUGHNESS=mix(mix(.62+.36*dry_rough,.32+.19*grain,wet),.24+.23*abs(n1.x),ocean);
	ROUGHNESS=mix(ROUGHNESS,.62,min(foam,1.));
	SPECULAR=mix(.16,.32,wet);
	// Sky contribution and broken moon path in the plane's local frame.
	float jitter=waves.x*1.91+.92*(fringe-.5)+.65*(drift-.5);
	float lane=abs(g.x+.34*g.y+jitter);
	float reflected=pow(max(.0,.69+.39*n1.y+.33*n2.x+.15*(fringe-.5)),5.);
	float glint=min(1.4,reflected)*exp(-lane*.43)*smoothstep(.0,.48,eye.z);
	vec3 sky=mix(vec3(.047,.14,.21),vec3(.22,.38,.50),edge);
	vec3 light=sky*(.34+.52*edge)*ocean+vec3(.28,.47,.65)*glint*ocean;
	float lamps=exp(-abs(abs(g.x+jitter*.34)-6.27)*3.1)*exp(-abs(g.y+3.97)*.22);
	light+=vec3(1.,.39,.082)*lamps*(.22+reflected)*wet;
	light+=vec3(.13,.23,.31)*edge*wet*(1.-ocean)*(.25+.64*pool);
	light+=vec3(.13,.18,.2)*foam+vec3(.36,.14,.025)*flash*exp(-length(g-vec2(0.,-1.5))*.92);
	EMISSION=mix(light,vec3(.18,.274,.36),horizon*.89);
}
