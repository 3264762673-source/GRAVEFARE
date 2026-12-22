shader_type spatial;
render_mode cull_back, depth_draw_opaque, diffuse_lambert, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/scale.gdshaderinc"

#include "res://game/greyline/paving/hemisphere.gdshaderinc"
#include "res://game/greyline/hall/kiln_light.gdshaderinc"

// Three maps already present in this room. The reflected furnace and
// clerestory are analytic, requiring no screen copy or reflection camera.
uniform sampler2D iron : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D scour : filter_linear_mipmap, repeat_enable;
uniform sampler2D tide : filter_linear_mipmap, repeat_enable;
uniform sampler2D stone : source_color, filter_linear_mipmap, repeat_enable;
uniform float quench : hint_range(0.0, 1.0) = 0.0;
uniform float clock = 0.0;
uniform bool economy = false;
uniform float dampness : hint_range(0.0, 1.0) = 0.55;
uniform float dry_lift : hint_range(0., 1.) = 0.32;
uniform float window_light : hint_range(0., 1.) = 0.47;
uniform float reflection_power : hint_range(0., 1.) = 0.94;
varying vec3 world;
varying vec3 up;
varying vec3 eye;
varying vec3 local;
varying vec3 clearance;

float sat(float x) {
	return clamp(x,0.,1.);
}

float sq(float x){
	return x*x;
}

float bay(vec2 p,vec2 center,vec2 half_size) {
	vec2 d = abs(p-center) - half_size;
	return sat(length(max(d,vec2(0.0)))*.77);
}

void vertex(){
	world = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	up = normalize(MODEL_NORMAL_MATRIX*NORMAL);
	eye = CAMERA_POSITION_WORLD-world;
	local = VERTEX;
	// Object-space slopes keep the texture and glints attached to the deck.
	clearance = MODEL_NORMAL_MATRIX * vec3(0.,1.,0.);
}

void fragment(){
	vec3 p=world;
	vec3 n=normalize(up);
	vec3 v=normalize(eye);
	bool floor_plate=n.y>.66;
	bool hall=p.x>-.02;
	bool ironwork=floor_plate||p.y>4.82||!hall;
	vec2 axis=abs(n.y)>.66?p.xz:(abs(n.x)>.62?p.zy:p.xy);
	vec2 uv=floor_plate?p.xz:axis;
	if(floor_plate && (abs(clearance.y-1.)>.001)){
		uv=local.xz;
	}
	vec3 fe=texture(iron,uv*vec2(.385,.32)).rgb;
	vec3 rock=texture(stone,uv*.26).rgb;
	float rough=sat(.53+2.34*(texture(scour,uv*.67).r-.688));
	float low=texture(tide,uv*vec2(.078,.099)).r;
	float high=economy?.41:texture(tide,uv.yx*.42).r;
	float scale=economy?rough:sat(.52+2.46*(texture(scour,uv*vec2(1.71,.23)).r-.698));
	float age=smoothstep(.50,.77,.5*low+.35*high+.4*scale);
	float melt=smoothstep(dampness-.09,dampness+.03,.77*low+.27*high+.08*(rough-.55));
	vec3 kiln=mix(vec3(1.,.37,.115),vec3(.34,.72,.97),quench);
	float sweep=fract((p.z+p.x*.39+p.y*.39)*.125);
	float strip=1.-smoothstep(.13,.39,abs(sweep-.5));
	float overhead=hall?.34+.5*strip+.19*smoothstep(.0,32.,p.x):.433;
	vec3 base;
	float trail=1.;
	if(floor_plate){
		base=fe*vec3(.81,.88,.98)*(.52+.82*rough);
		base=mix(base,base*vec3(1.42,.86,.53),age*.63);
		base+=vec3(.17,.20,.25)*pow(sat(fe.r*1.92),3.)*.27;
		if (p.y<.18 && hall){
			// Contact falloff at the actual feet of the walls and pillars.
			trail=sat(min(min(p.x,32.-p.x),min(p.z,50.-p.z))*.62);
			trail=min(trail,bay(p.xz,vec2(18.,14.),vec2(3.5)));
			trail=min(trail,bay(p.xz,vec2(4.8,7.3),vec2(4.8,7.3)));
			trail=min(trail,bay(p.xz,vec2(20.,47.),vec2(6.,3.)));
			trail=min(trail,bay(p.xz,vec2(8.,34.),vec2(.70)));
			trail=min(trail,bay(p.xz,vec2(26.,34.),vec2(.70)));
			trail=min(trail,bay(p.xz,vec2(26.,17.5),vec2(.70)));
			trail=min(trail,bay(p.xz,vec2(6.,21.),vec2(.70)));
			trail=min(trail,bay(p.xz,vec2(12.,41.),vec2(.70)));
			trail=min(trail,bay(p.xz,vec2(28.,46.),vec2(4.,3.)));
			if(p.z<15. && p.x<9.6){
				trail=sat(min(min(p.x,9.-p.x),min(p.z,14.-p.z))*.7);
			}
		} else if(!hall){
			trail=sat(min(p.x+6.,-1.-p.x)*.81);
		} else if(p.x>32.){
			trail=sat(min((p.x-32.)*1.3,40.-p.x));
		}
	} else {
		vec3 red_brick=rock*vec3(.80,.815,.88)*(.34+rough+.33*scale);
		base=mix(red_brick,fe*(vec3(.82,.94,1.07)*(.50+.83*rough)),ironwork?.65:.12);
		base=mix(base,base*vec3(1.26,.82,.56),age*.44);
		base*=n.y<-.6?.35:(.61+.27*strip);
		base*=.68+.32*smoothstep(.39,.81,scale);
		float oxide=smoothstep(.47,.83,low+.33*scale)*smoothstep(1.39,1.83,p.y);
		base*=mix(vec3(1.),vec3(.63,.82,.75),oxide);
		float salt=1.-smoothstep(.03,.15,abs(p.y-1.50-.15*high-.085*rough));
		base=mix(base,vec3(.84,.815,.74),sat(salt*(1.13-scale))*.65);
		trail=smoothstep(.0,1.99,p.y);
		if(p.x>=32.){ trail*=smoothstep(4.91,6.85,p.y); }
		if(!hall){trail*=1.-.81*smoothstep(2.65,3.67,p.y);}
	}

	// Reflect only in water that is physically in front of the firebox.
	vec3 ray=reflect(-v,n);
	vec4 wear = weather_at(uv);
	float wet = floor_plate ? melt * (.4+.6*wear.x) * (1.0-.73*wear.z) : 0.;
	if (floor_plate) {
		base = eroded_paving(base, wear, wet, 1.-trail);
	} else {
		vec3 aged = weeping_wall(base, wear, p.y);
		// In the two low service rooms the contact bake already darkens
		// both sides of the water line. Keep some of the original iron.
		bool service = !hall || (p.x < 9.62 && p.z < 14.62 && p.y < 4.57);
		base = mix(base, aged, service ? .71 : 1.);
	}
	vec3 cast_light=vec3(.66,.824,1.08)*overhead;
	vec3 shine=vec3(0.);
	vec3 air=vec3(0.);
	if (hall && !economy) {
		// Project the roof lights onto the middle aisle and the upper landing.
		// A static light footprint avoids additional light slots or shadow taps.
		vec2 hit=roof_at(p);
		float along=abs(fract((hit.y-2.)*.0625)-.5)*16.;
		float across=min(abs(hit.x-29.7),abs(hit.x-5.));
		float window=(1.-smoothstep(5.28,6.17,along))*(1.-smoothstep(1.56,2.01,across));
		float grate_x=smoothstep(.031,.21,across);
		float grate_z=smoothstep(.056,.29,abs(fract(along/1.5)-.5));
		float skylight=window*(.26+.74*grate_x*grate_z)*sat(dot(n,normalize(vec3(.455,1.,-.308))));
		cast_light+=vec3(.89,1.17,1.54)*skylight;
		air=vec3(.13,.25,.34)*suspended_dust(p,CAMERA_POSITION_WORLD);
		vec2 east=p.zy+vec2(-.29,.736)*(40.-p.x);
		float side=abs(fract((east.x-1.)*.125)-.5)*8.;
		float arch=length(vec2(side,max(0.,east.y-12.03)));
		float beam=(1.-smoothstep(1.81,2.35,arch))*smoothstep(7.78,8.57,east.y);
		float bars=smoothstep(.01,.18,abs(fract(side*1.876)-.5));
		float warm=beam*(.37+.63*bars)*sat(dot(n,normalize(vec3(1.,.736,-.29))));
		warm*=smoothstep(4.75,5.21,p.y+max(0.,32.-p.x)*.736);
		cast_light+=vec3(1.81,1.12,.66)*warm;
	}
	float centre=1.-smoothstep(4.,19.,length(vec3(18.,5.4,14.)-p));
	if(!hall){centre=0.;}
	cast_light+=kiln*centre*.69;
	if(floor_plate && wet>.005){
		vec2 ripples=vec2((rough-.46)*.13+(high-.5)*.042,(scale-.43)*.103);
		vec3 reflected=normalize(ray+vec3(ripples,0.));
		float q=(19.25-p.z)/min(reflected.z,-.08);
		vec2 strike=p.xy+q*reflected.xy;
		float block=step(.0,q)*step(.0,-reflected.z)*step(0.,p.x)*step(p.x,32.);
		float gain=block*(1.-smoothstep(12.,30.,q));
		vec2 df=abs(strike-vec2(18.,5.08));
		float sill=smoothstep(3.71,4.42,strike.y);
		float arch=length(vec2(df.x,max(0.,strike.y-5.23)));
		float frame=(1.-smoothstep(.91,1.94,arch))*sill;
		float bars=.53+.47*smoothstep(.066,.32,abs(fract((strike.x-18.)/.329+.5)-.5));
		float scatter=1./(1.+sq(df.x*.55)+sq(df.y*.41));
		float fire=1.;
		vec3 colour=kiln;
		if(!economy && gain*frame>.001){
			float heat=textureLod(tide,draught(strike-vec2(18.,0.),clock),1.).r;
			colour=mix(vec3(1.,.37,.115),vec3(.34,.72,.97),water_front(strike.y,heat,quench));
			fire=.53+.93*heat;
		}
		shine+=(colour*frame*bars*fire*1.14+kiln*.83*scatter)*gain;
		float gates=max(1.-abs(abs(strike.x-18.)-2.07)*2.4,0.)*sat(1.-abs(strike.y-2.42)*.98);
		shine+=vec3(.83,.53,.21)*gates*gain;
		// High factory windows break into vertical bands on the wet walkway.
		float wall_width=p.x>32.?40.:32.;
		float reach=(reflected.x>.0?wall_width-p.x:p.x)/max(abs(reflected.x),.10);
		vec2 high_panel=p.zy+reach*reflected.zy;
		float pane=1.-smoothstep(.13,.32,abs(fract((high_panel.x-1.)*.125)-.5));
		float grate=.42+.58*smoothstep(.07,.26,abs(fract(high_panel.x*1.95)-.5));
		float light=1.-smoothstep(1.,6.4,abs(high_panel.y-11.));
		shine+=vec3(.58,.81,1.)*(.24+.76*pane)*grate*light*window_light*(hall?1.:.18);
		shine+=vec3(.13,.18,.29)*sat(ray.y);
		float slope=abs(p.x+3.6);
		if(!hall) shine+=vec3(.16,.52,.77)*sat(1.-slope*1.2)*strip;
	}
	float shade=mix(.26,1.,trail);
	if(!floor_plate) shade*=.89+.21*sat(1.-abs(n.x));
	else if(abs(p.y)<.13) shade*=station_light(world.xz);
	// Diffuse return from the cool wet floor, strongest on the lower
	// plaster. Leave the contact line and the deep cracks occluded.
	if (abs(n.y) < .35) {
		float pump = (1.-smoothstep(9.,10.,p.x))*(1.-smoothstep(14.,15.,p.z));
		float lane = 1.-smoothstep(-.3,.25,p.x);
		float spill = max(pump, lane)*smoothstep(.0,.38,p.y)*(1.-smoothstep(1.4,3.4,p.y));
		air += vec3(.031,.054,.078)*spill*(.34+.51*wear.w+.26*wear.x)*(1.-.79*wear.z);
	}
	ALBEDO=base*((floor_plate?.69:.41)-.23*wet)*shade;
	float oxide_mask = max(age, wear.x*.8) * (1.0 - wet);
	NORMAL = pitted(VERTEX, NORMAL, (rough + scale * 0.5 - wear.z * 2.4 + wear.w) * 0.002 * (1.0 - wet * 0.83));
	METALLIC = (floor_plate ? 0.46 : 0.12) * (1.0 - oxide_mask * 0.89);
	ROUGHNESS=clamp(.37+rough*.5-wet*.59+oxide_mask*.19,.105,.94);
	SPECULAR=.45;
	EMISSION=shade*(base*(1.-wet*.35)*(cast_light*window_light+vec3(dry_lift))+.003+shine*wet*reflection_power)+air;
}
