shader_type spatial;
render_mode cull_back, depth_draw_opaque, diffuse_lambert, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/scale.gdshaderinc"

#include "res://game/greyline/hall/kiln_light.gdshaderinc"

// UV2 contains short-range visibility baked against the assembled casting
// and a small, constant material code on each face of the shared surface.
uniform sampler2D surface_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D pit : filter_linear_mipmap, repeat_enable;
uniform sampler2D tide : filter_linear_mipmap, repeat_enable;
uniform float quench : hint_range(0.0, 1.0) = 0.0;
uniform float clock = 0.0;
uniform bool economy = false;
uniform vec2 opened = vec2(0.0);
uniform float gate : hint_range(0., 1.) = 0.;
uniform float rise : hint_range(0., 1.) = 0.;
uniform float daylight : hint_range(0.1, 2.0) = 1.0;
varying vec3 location;
varying vec3 normal_ws;
varying vec3 eye;

void vertex(){
	// Each hook and its ladle swing as a rigid body from the headstock.
	float suspension = floor((UV2.y+.125)*.03125);
	if (suspension > 2.5) {
		// Paired panels slide into pockets behind the enamel moulding.
		UV2.y -= suspension * 32.;
		VERTEX.x += (suspension == 3. ? -1. : 1.) * smoothstep(.09, .96, gate) * 1.27;
	} else if (suspension > .5) {
		UV2.y -= suspension * 32.;
		if (!economy) {
			vec2 pivot=suspension<1.5?vec2(11.18,10.91):vec2(22.32,11.12);
			float span=suspension<1.5?3.72:2.89;
			float angle=sin(clock*sqrt(9.81/span)+suspension)*(.049-.032*quench);
			mat2 swing=mat2(vec2(cos(angle),sin(angle)),vec2(-sin(angle),cos(angle)));
			VERTEX.xy=pivot+swing*(VERTEX.xy-pivot);
			NORMAL.xy=swing*NORMAL.xy;
		}
	}
	location = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	normal_ws = MODEL_NORMAL_MATRIX * NORMAL;
	eye = CAMERA_POSITION_WORLD - location;
}

float sat(float t){
	return clamp(t,0.,1.);
}

float sq(float x){ return x*x; }

void fragment(){
	vec3 p = location;
	vec3 n = normalize(normal_ws);
	vec3 v = normalize(eye);
	float code = round(UV2.y);
	float ao = mix(.22,1.,sat(UV2.x));
	vec2 uv = UV*0.91;
	vec3 grit = texture(surface_texture,uv).rgb;
	float rough = sat(.49+2.96*(texture(pit,UV*.57).r-.693));
	float natural = texture(tide,UV*.24).r;
	float streak = economy ? rough : sat(.48+2.65*(texture(pit,UV*vec2(2.2,.27)).r-.686));
	float patina = smoothstep(.55,.9,natural+.23*rough);
	float salt = (1.0 - smoothstep(.015,.082,abs(p.y-1.56-.12*natural)))*smoothstep(.2,.83,grit.g+natural);
	vec3 lift = p-vec3(18.,0.,14.);
	bool landing = gate > .0 && abs(lift.x) < 2.982 && abs(lift.z) < 2.883 && lift.y < 3.30;
	if(landing) salt *= .09;
	float gloss = code==1.0 ? 1.0 : .69;
	vec3 base = COLOR.rgb * (0.22+grit.g*1.31+rough*.60+.34*streak);
	base = mix(base,base*vec3(1.24,.76,.55),patina*.59);
	if (code==1.0){
		float oxide=patina*patina*smoothstep(.28,.72,streak+.22*rough);
		base=mix(base,vec3(.11,.34,.286),oxide*.69);
		gloss*=1.-oxide*.57;
	} else if(code==2.0){
		base=mix(base,COLOR.rgb,.45);
	}
	base*=mix(.76,1.,smoothstep(1.5,1.68,p.y));
	base=mix(base,vec3(.76,.71,.62),salt*.71);

	// Broken coatings catch on corners, streak below joints and leave
	// press markings, glass, confirmation lamps and moving needles readable.
	vec2 panel = abs(n.y) > .67 ? p.xz : vec2(abs(n.x) > abs(n.z) ? p.z : p.x, p.y);
	vec4 coat = texture(scale_map, panel * vec2(.41, .25));
	float burn = smoothstep(.41,.69,.46*coat.r+.33*coat.g+.21*coat.a);
	float scab = code <= 2.0 ? burn : 0.0;
	base = mix(base, vec3(.341,.153,.081)*(.46+.78*rough), scab*.68);
	base *= 1.0 - .23*scab;
	gloss *= 1.0 - .74*scab;

	// Daylight strips on curved metal. Their projection follows the eye.
	vec3 R = reflect(-v,n);
	vec3 key = normalize(vec3(.77,.69,.4));
	float shine=pow(max(dot(R,key),0.),mix(12.,61.,rough));
	float roof=smoothstep(.72,.97,R.y);
	float panes=1.-smoothstep(.01,.23,abs(R.y-.465));
	float shine_warm=economy?0.:pow(max(dot(R,normalize(vec3(-.83,.33,.25))),0.),19.);
	float rim=pow(sat(1.-dot(n,v)),4.);
	// Lift the rolled undersides in the shadow of the gantry. Keep the
	// contact bake on the return and leave valve indicators independent.
	float incidence=dot(n,key);
	float shade=1.-smoothstep(-.65,.38,incidence);
	float fill=(.50+.14*shade+.40*max(incidence,0.)+.24*max(n.y,0.))*daylight;
	vec3 diff=vec3(.83,.925,1.10)*fill;
	vec3 reflected=vec3(.63,.78,1.)*(shine*.53+roof*.29+panes*.19+rim*.16)+vec3(.99,.6,.34)*shine_warm*.46;
	vec3 furnace=mix(vec3(.99,.315,.07),vec3(.27,.72,.91),quench);
	vec3 from_kiln=vec3(18.,5.47,14.)-p;
	float hot=1.-smoothstep(4.5,18.0,length(from_kiln));
	diff+=furnace*(.25+.71*sat(dot(n,normalize(from_kiln))))*hot;
	reflected+=furnace*pow(sat(dot(R,normalize(from_kiln))),9.)*hot*.48;
	float heat_bleed=1./(1.+sq((p.y-5.07)*.87)+sq((p.z-19.15)*.65)+sq((p.x-18.)*.68));
	diff+=furnace*(heat_bleed*1.8);
	// Warm, oblique window light reaches the iron strips facing east.
	float lit=sat(n.x*.62+n.y*.72-n.z*.29);
	float strip=abs(fract((p.z-(40.-p.x)*.29-1.)*.125)-.5);
	float spread=(1.-smoothstep(.19,.34,strip))*lit*smoothstep(17.,37.,p.x);
	diff+=vec3(.85,.60,.37)*spread;
	vec3 air=vec3(0.);
	if(!economy){
		// Cold daylight on the shoulders of the piers and the high route.
		vec2 roof_hit=roof_at(p);
		float slit=1.-smoothstep(1.34,2.52,min(abs(roof_hit.x-5.),abs(roof_hit.x-29.7)));
		float span=1.-smoothstep(5.27,6.38,abs(fract((roof_hit.y-2.)/16.)-.5)*16.);
		float beam=slit*span*sat(dot(n,normalize(vec3(.455,1.,-.308))));
		diff+=vec3(.41,.79,1.08)*beam;
		air=vec3(.13,.25,.34)*suspended_dust(p,CAMERA_POSITION_WORLD);
		// Soft steam just in front of the hot grate. Never project this
		// glow through the back of the kiln or onto the lift interior.
		vec3 vapour=vec3(18.,5.31,19.9)-p;
		vec3 nearest=vapour-v*clamp(dot(vapour,v),0.,length(eye));
		float bloom=1./(1.+dot(nearest,nearest)*.54);
		float side=smoothstep(17.2,19.14,p.z)*smoothstep(18.,22.,CAMERA_POSITION_WORLD.z);
		air+=furnace*(bloom*.36*side*smoothstep(0.,2.,length(eye)));
	}
	vec3 ambient=(base*diff+reflected*gloss*(1.31-.93*rough))*ao;
	if (code <= 2.0) {
		// The open side of a wheel sees the cold deck across the hot hall.
		ambient += vec3(.037,.049,.063) * gloss * ao * shade * (1.-roof);
	}
	ambient+=furnace*heat_bleed*.57;
	vec3 sheen=vec3(0.);
	if(code==3. || code==10.) {
		sheen=COLOR.rgb*vec3(1.4,1.10,.69)*(code==10. ? .42+quench*.71 : 1.);
	} else if(code==28.){
		// Pier lanterns only. The two sockets shade the ends of the jar.
		// Catch the narrow daylight reflection over the warmer interior.
		float socket = abs(2.0*UV.y/.368-1.);
		float glass = smoothstep(.04,.94,sat(dot(n,v)));
		float core = (.64+.31*glass)*(1.-.37*smoothstep(.40,1.,socket));
		base*=.08;
		ambient=reflected*(.12+.12*rim);
		sheen=COLOR.rgb*core*(.96+.07*natural);
	} else if(code==29.){
		// Only the two inner brass returns see the filament directly.
		sheen=vec3(.27,.115,.042)*(.52+.48*ao);
	} else if(code==4.){
		float axis=abs(n.x)>.5 ? p.z-14. : p.x-18.;
		float heat=texture(tide,draught(vec2(axis,p.y),clock)).r;
		float steam=water_front(p.y,heat,quench);
		float pulse=smoothstep(.30,.78,heat+.15*(streak-.5));
		float bed=1.-smoothstep(.1,1.79,length(vec2(axis,p.y-4.81)));
		vec3 ember=mix(vec3(.71,.091,.008),vec3(1.19,.49,.059),pulse);
		ember+=vec3(.24,.39,.24)*bed*bed;
		vec3 vapour=mix(vec3(.053,.27,.39),vec3(.35,.78,.87),pulse);
		sheen=mix(ember,vapour,steam)+vec3(.28,.41,.43)*(4.*steam*(1.-steam));
		base*=.22;
		ambient*=.16;
	} else if(code==5. || code==6.) {
		sheen=COLOR.rgb*(code==5. ? .82+.20*natural : 1.0);
	} else if(code==7. || code==8.){
		float release=code==7. ? opened.x : opened.y;
		sheen=vec3(.19,.82,1.)*(.12+release*.87);
	} else if(code==9.){
		sheen=mix(vec3(.69,.12,.01),vec3(.22,.96,1.),smoothstep(.76,1.,quench));
	} else if(code==12.){
		// The leading wave climbs as the actual slope rises. A slow chase
		// marks the same direction after the hinge latches.
		float progress=sat((p.x-21.45)*.092);
		float front=smoothstep(.0,.19,rise*1.12-.1-progress*.79);
		float pulse=smoothstep(.03,.35,abs(fract(progress*3.-clock*.74)-.5));
		ambient*=.11+.59*front;
		base*=.12+.72*front;
		sheen=mix(vec3(.21,.094,.028),vec3(.17,.82,.99)*(.58+.47*pulse),front);
	} else if(code==13. || code==14.){
		float completed=code==13.?opened.x:opened.y;
		ambient*=.25;
		sheen=mix(vec3(.44,.27,.1),vec3(.065,.13,.14),smoothstep(.85,1.,completed));
	} else if(code==15.){
		// The gauge is backlit behind the raised scale. Keep the rim
		// darker than the ceramic centre and fade the rule at a distance.
		float radius=length(UV);
		float filter_width=max(fwidth(radius),.002);
		float rule=1.-smoothstep(.002,.002+filter_width,abs(radius-.141));
		rule*=1.-smoothstep(.004,.013,filter_width);
		float edge=1.-.45*smoothstep(.153,.225,radius);
		float wash=(.88+.12*natural+.08*rough)*edge*(1.-.48*rule);
		base*=.43;
		ambient*=.31;
		sheen=vec3(.475,.357,.225)*wash;
	} else if(code==26. || code==27.){
		// Five inset lamps follow the same completion threshold as the
		// route signs but take their brightness from the recessed seats.
		float completed=code==26.?opened.x:opened.y;
		float lamp=(.65+.15*streak)*(.72+.28*ao);
		base*=.34;
		ambient*=.20;
		sheen=mix(vec3(1.,.64,.25),vec3(.11,.89,1.),smoothstep(.85,1.,completed))*lamp;
	} else if(code==16. || code==23.){
		float flow=smoothstep(.999,1.,code==16.?opened.x:opened.y);
		float tracer=.54+.37*smoothstep(.15,.42,abs(fract(UV.y*.46-clock*.7)-.5));
		ambient*=1.-flow*.56;
		sheen=vec3(.19,.72,.93)*tracer*flow;
	} else if(code==21. || code==22.){
		float ready=code==21.?opened.x:opened.y;
		// The arrow and its matching entrance emblem go dark together.
		float mark=1.-smoothstep(.974,1.,ready);
		ambient*=.06;
		base*=.04+.46*mark;
		sheen=vec3(1.17,.85,.335)*mark*(.89+.11*rough);
	} else if(code==30. || code==31.){
		float done=step(.999,code==30.?opened.x:opened.y);
		base*=.03;
		ambient*=.04;
		sheen=vec3(.30,.68,.57)*done;
	} else if(code==24.){
		float chase=.63+.37*smoothstep(.07,.48,abs(fract((p.z-14.)*.45+clock*.83)-.5));
		ambient*=.20;
		base*=.21;
		sheen=mix(vec3(.69,.25,.038),vec3(.235,.825,.91)*chase,smoothstep(.36,.86,gate));
	} else if(code==25.){
		float lit=.54+.46*smoothstep(.57,2.36,p.y);
		float warm=lit*(.57+.13*streak+.25*natural+.12*rough);
		base*=.15;
		ambient*=.12;
		sheen=mix(vec3(1.,.41,.12),vec3(1.,.73,.39),lit*streak)*warm*(.43+.79*gate);
	} else if(code==17.){
		// Dust, residual soot on the leaded glass and blacked-out lower panes.
		float y=smoothstep(7.96,14.9,p.y);
		float mullion=smoothstep(.015,.095,abs(fract(p.y*.971+.4)-.5));
		vec2 pane=floor(vec2(p.x+p.z,p.y)*vec2(1.824,.971)+vec2(.12,.4));
		float frosted=fract(dot(fract(pane*vec2(.865,.497)),vec2(.99,1.754)));
		float glass=mix(.16,.58+.22*frosted,smoothstep(.026,.128,frosted));
		base*=.16;
		ambient*=.095;
		float soot=.44+.27*natural+.20*rough+.29*streak;
		sheen=COLOR.rgb*mix(.57,1.21,y)*glass*soot*mullion;
	} else if(code==18.){
		float panes_y=smoothstep(.025,.098,abs(fract(p.y*1.32+.274)-.5));
		float dust=.38+.29*rough+.15*natural+.19*streak;
		base*=.34;
		ambient*=.26;
		sheen=vec3(.135,.455,.59)*dust*panes_y*(1.17+.22*opened.y);
	} else if(code==19. || code==20.){
		float active=code==19.?opened.y:opened.x;
		float other=code==19.?opened.x:opened.y;
		ambient*=.22;
		sheen=mix(vec3(1.,.64,.25),vec3(.11,.89,1.),smoothstep(.85,1.,other))*smoothstep(.9,1.,active);
	}
	if(landing){
		// The cabin is under the kiln, out of sight of the skylights. A
		// virtual window behind the sill gives the wet floor a moving image.
		float side = abs(lift.x);
		float lamps = 1./(1.+sq(1.91*(side-2.3))+sq(lift.y-1.6));
		vec3 honey = vec3(1.,.56,.235);
		ambient *= mix(vec3(.48,.39,.34),vec3(.76,.66,.5),smoothstep(.6,2.5,lift.y));
		ambient += base*honey*ao*(lamps*.78+.82/(1.+sq((lift.z+2.0)*.68)));
		if(n.y > .69 && lift.y < .16){
			vec2 projected = (lift - R*(lift.z+2.64)/min(-.07,R.z)).xy;
			projected += .105*(vec2(rough,streak)-.5);
			float edges = 1.-smoothstep(.79,1.23,abs(projected.x));
			float depth = smoothstep(.48,1.25,projected.y)*(1.-smoothstep(2.11,3.01,projected.y));
			float mullion = smoothstep(.0,.14,abs(fract(projected.x/.528+.5)-.5));
			float gleam = edges*depth*(.28+.72*mullion)*(.24+.35*rough+.28*streak);
			float pool = smoothstep(.18,1.,2.6-side)*smoothstep(-1.55,-.51,lift.z);
			ambient *= .45+.41*pool;
			ambient += honey*gleam*gate*ao*.83;
			float seal = 1.-smoothstep(.006,.18,abs(length(lift.xz)-2.));
			ambient += vec3(.065,.25,.35)*seal*gate;
		}
	}
	ALBEDO=base*.41*ao;
	NORMAL = pitted(VERTEX, NORMAL, (rough + streak) * 0.0018);
	METALLIC = 0.51 * gloss * (1.0 - 0.8 * patina);
	ROUGHNESS=clamp(rough*.54+.19+patina*.23+scab*.17,.21,.92);
	EMISSION=ambient*.76+sheen+air;
}
