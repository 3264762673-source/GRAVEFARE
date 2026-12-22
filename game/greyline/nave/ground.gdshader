shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/hemisphere.gdshaderinc"
#include "res://game/greyline/nave/daybreak.gdshaderinc"

uniform sampler2D paint : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grooves : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform sampler2D watermark : filter_linear_mipmap, repeat_enable;
uniform float daylight : hint_range(0.0, 1.4) = 0.69;
uniform bool relay_window = true;
uniform float gloss : hint_range(0.0, 1.0) = 0.70;
uniform int plane : hint_enum("Paving", "Wall", "Walkway") = 0;

varying vec3 p;
varying vec3 n;

void vertex(){
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

// Reflections use the original six metre bay spacing on both sides.
float pane(vec2 coord,float blur){
	float y=smoothstep(5.43-blur,5.43+blur,coord.y)*(1.0-smoothstep(10.14-blur,10.14+blur,coord.y));
	float post=abs(fract(coord.x/6.0+0.5)-0.5)*6.0;
	float piers=smoothstep(0.37-blur,0.37+blur,post);
	vec2 v=abs(fract(coord*vec2(0.66667,0.85)+vec2(0.5,0.1))-0.5);
	float grid=smoothstep(0.02-blur*0.38,0.07+blur*0.38,min(v.x,v.y));
	float gate=smoothstep(6.2,7.9,coord.x)*(1.0-smoothstep(44.0,45.1,coord.x));
	return y*gate*piers*(0.31+0.69*grid);
}

float pillar(vec2 pos,vec2 origin,float margin){
	vec2 edge=abs(pos-origin)-vec2(1.5);
	return smoothstep(0.0,margin,length(max(edge,vec2(0.0))));
}

// Intersect a rippled reflection ray with the ten pendants, including
// their actual 0.7 m drop. The ends of the two rows are not repeated.
float pendants(vec3 pos,vec3 ray){
	vec2 hit=pos.xz+(4.7-pos.y)*ray.xz/max(.095,ray.y);
	vec2 d=abs(hit-vec2(30.,25.5));
	d.x-=4.5;
	d.y-=min(2.,floor(d.y/9.+.5))*9.;
	float spread=dot(d,d);
	float core=1./(1.+spread*3.1);
	return (core*core+.16*core)*smoothstep(.09,.24,ray.y);
}

// Intersect a floor reflection with all four solid pier footprints before
// it reaches the glazing. Restrict the interval to the height of the piers.
float reflection_visibility(vec3 pos, vec3 ray) {
	vec2 inv = mix(vec2(-1.0), vec2(1.0), step(vec2(0.0), ray.xz)) / max(abs(ray.xz), vec2(0.0001));
	vec2 x = (vec2(22.5, 37.5) - pos.x) * inv.x;
	vec2 z = (vec2(28.5, 34.5) - pos.z) * inv.y;
	vec2 half_time = 1.5 * abs(inv);
	float limit = (5.4 - pos.y) / max(0.06, ray.y);
	vec2 x0 = max(vec2(0.0), x - half_time.x);
	vec2 x1 = min(vec2(limit), x + half_time.x);
	vec2 z0 = z - half_time.y;
	vec2 z1 = z + half_time.y;
	vec2 overlap = min(x1, z1) - max(x0, z0);
	overlap = max(overlap, min(x1, z1.yx) - max(x0, z0.yx));
	return 1.0 - smoothstep(0.0, 0.37, max(overlap.x, overlap.y));
}

// A strip of heavy felt fits between each pair of drainage slots. The two
// outer borders stop at the broken bridge. Filter the herringbone, binding
// and tapered ends in world units to keep their projected width stable.
vec3 twill(vec2 point, float grit, float damp, float scuff, float aa) {
	float x = abs(point.x);
	float z = point.y;
	float wear = smoothstep(0.47, 0.79, scuff * 0.74 + damp * 0.44);
	float pitch = z * 28.0 + abs(fract(x * 8.0) - 0.5) * 2.0;
	float pile = 1.0 - abs(2.0 * fract(pitch) - 1.0);
	pile = (pile - 0.5) * (1.0 - smoothstep(0.009, 0.032, aa));
	float rut = 1.0 - smoothstep(0.025, 0.18, abs(x - 0.23 + 0.064 * (damp - 0.5)));
	float seam = min(abs(x - 0.557), abs(x - 1.52));
	float binding = 1.0 - smoothstep(0.016 - aa, 0.023 + aa, seam);
	float stitch = 1.0 - smoothstep(0.004 - aa, 0.010 + aa, abs(seam - 0.048));
	float loop = abs(fract((z - 0.25) * 0.5) - 0.5) * 2.0;
	float span = abs(loop + 0.72 * seam - 0.43);
	float yoke = 1.0 - smoothstep(0.012 - aa, 0.024 + aa, span);
	yoke *= smoothstep(0.09, 0.13, seam) * (1.0 - smoothstep(0.27, 0.30, seam));
	float detail = (1.0 - smoothstep(0.032, 0.12, aa)) * (1.0 - wear * 0.68);
	vec3 yarn = mix(vec3(0.355, 0.105, 0.106), vec3(0.217, 0.092, 0.100), 0.43 * rut + 0.46 * wear);
	vec3 border = vec3(0.489, 0.337, 0.192);
	yarn = mix(yarn, border, detail * (0.69 * binding + 0.61 * stitch + 0.25 * yoke));
	float soil = smoothstep(0.51, 0.71, damp * 0.83 + scuff * 0.21);
	float selvage = smoothstep(0.72, 1.44, x);
	yarn *= mix(vec3(1.0), vec3(0.67, 0.77, 0.76), selvage);
	yarn *= 0.88 + 0.36 * grit + 0.18 * pile - 0.32 * soil;
	yarn = mix(yarn, vec3(.19,.15,.13), smoothstep(0.60, 0.73, wear * scuff) * .52);
	return yarn;
}

void fragment(){
	vec3 view=normalize(CAMERA_POSITION_WORLD-p);
	vec2 uv=p.xz*(1.0/3.0);
	if(plane==1){
		uv=vec2(abs(n.x)>abs(n.z)?p.z:p.x,-p.y)*vec2(0.86,1.27);
	}
	vec3 base=texture(paint,uv).rgb;
	vec3 detail=texture(grooves,uv).rgb;
	float grainy=texture(grain,uv).r;
	float leach=texture(watermark,p.xz*0.088-p.yy*0.201).r;
	float speckle=texture(grain,uv*0.64+vec2(p.x+p.z,p.y)*0.88).r;
	float broad=smoothstep(17.85,18.62,p.x)*(1.0-smoothstep(41.2,42.1,p.x));
	broad*=smoothstep(5.85,6.32,p.z)*(1.0-smoothstep(44.55,45.15,p.z));
	vec2 win = relay_pane(p);
	float aa = clamp(length(fwidth(p.xz)), 0.001, 0.18);
	float bars = relay_bars(win, 0.105 + aa * 0.9);
	float mask = relay_window ? relay_sun(p) : 0.0;
	float sun = daylight * mask * (0.18 + 0.82 * bars) * broad;
	vec3 key = RELAY_SKY;
	float fill = relay_spill(p);
	float stair = 1.0 - smoothstep(0.01, 0.05, abs(p.z - 13.5));
	float wet = smoothstep(.52, .73, leach + .068 * grainy + .082 * speckle);
	vec3 ambient = vec3(.145,.187,.227) + vec3(.075,.105,.134) * broad;
	ambient += vec3(.70,.81,.87) * fill;
	// Bounce from the side lancets is diffuse even on the dry side of the pier.
	float rim_fill = smoothstep(36.86, 40.56, p.x) * (1.0 - smoothstep(3.5, 8.0, abs(p.z - 31.5)));
	ambient += vec3(.11,.145,.17) * rim_fill;
	vec3 reflected = vec3(.025,.033,.048) * rim_fill;
	float cloth = 0.0;
	vec3 reflect_glass=vec3(0.);
	float rough=grainy;
	float ao=1.0;
	if (plane==1){
		float run=texture(watermark,uv*vec2(.67,.042)).r;
		float tide=1.14+(leach-0.5)*0.135+(speckle-0.5)*0.28;
		float crust=(1.0-smoothstep(0.025,0.22,abs(tide-p.y)))*(0.44+0.73*grainy);
		float stain=1.0-smoothstep(tide-.18,tide+.08,p.y);
		float seep=pow(clamp(run,0.0,1.0),2.0);
		// Quiet, cool stone behind the exits. A dry band marks the old flood level.
		float quiet = smoothstep(0.05, 0.36, fill);
		base = mix(base, vec3(0.405, 0.39, 0.368), quiet * 0.58);
		base *= vec3(0.85, 0.83, 0.88) * (0.77 + 0.39 * leach);
		base = mix(base, vec3(.078,.103,.116), stain * (.15 + .44 * seep));
		base *= 1.0 - .18 * stain;
		base = mix(base, vec3(.48,.46,.42), (.06 + .39 * seep) * crust);
		float salt_trace = 1.0 - smoothstep(.035, .119, abs(tide - 0.64 - p.y));
		base += vec3(.12,.12,.103) * salt_trace * run * stain;
		float wash = smoothstep(.49,.78,run+.14*speckle)*smoothstep(.85,4.5,p.y);
		base *= mix(vec3(1.), vec3(.50,.68,.73), wash);
		float jamb = smoothstep(44.56, 44.87, p.z);
		float throat = smoothstep(45.07, 46.75, p.z);
		base *= 1.0 - 0.24 * jamb;
		ambient += vec3(0.053, 0.12, 0.185) * throat;
		ao = .57 + .43 * smoothstep(0., 1.12, p.y);
		sun *= 1.85 * max(0., dot(n, normalize(RELAY_TO_WINDOW)));
		rough = mix(.83, .57, max(stain*wet,wash));
		NORMAL_MAP_DEPTH = mix(0.57, 0.23, quiet);
	}else{
		vec2 piers=vec2(30.+abs(p.x-30.),31.5+abs(p.z-31.5));
		ao*=.47+.53*pillar(piers,vec2(37.5,34.5),1.33);
		ao*=.71+.29*smoothstep(0.12,2.44,min(abs(p.x-18.),abs(p.x-42.)));
		ao*=.69+.31*smoothstep(.04,1.62,abs(abs(p.z-24.0)-3.0));
		vec3 ref=reflect(-view,vec3(0.,1.,0.));
		ref.xz+=(detail.xy-.5)*.13+vec2(0.015,-0.015)*(speckle-.55);
		float d=ref.x>0.0 ? 41.96-p.x : p.x-18.04;
		float l=d/max(0.08,abs(ref.x));
		vec2 reflection=vec2(p.z+ref.z*l,p.y+ref.y*l);
		float windows=pane(reflection,.26);
		float gable=abs(p.z-6.11)/max(.001,-ref.z);
		float facade=length(vec2(p.x+ref.x*gable-30.0,ref.y*gable-10.65));
		windows+=.62*(1.0-smoothstep(4.15,5.25,facade));
		float fresnel=pow(1.0-clamp(view.y,0.0,1.0),3.0);
		vec3 glints=key*(.22+fresnel*.71)*windows;
		glints+=vec3(1.,.52,.18)*pendants(p,ref)*(.97+speckle);
		reflect_glass = glints * (wet * .71 + .031) * gloss * broad * ao * reflection_visibility(p, ref);
		base*=mix(1.03,.57,wet)*vec3(.81,.94,.98);
		// A thin crust of dried residue outlines the receding water.
		base+=vec3(.051,.046,.031)*grainy*(4.*wet*(1.-wet));
		rough = mix(.72 + .19 * grainy, .265, wet);
		NORMAL_MAP_DEPTH = mix(.64, .19, wet);
		float x = abs(p.x - 30.0);
		if (plane == 2) {
			float stripe = smoothstep(1.12-aa,1.13+aa,x)*(1.-smoothstep(1.19-aa,1.20+aa,x));
			float cut = smoothstep(.68-aa,.72+aa,x)*(1.-smoothstep(.91-aa,.93+aa,x));
			float slot = 1.0 - smoothstep(.18,.24,abs(fract(p.z*4.)-.5));
			slot = mix(slot, .42, smoothstep(.035, .18, aa));
			float joint = 1.0 - smoothstep(.0,.023,abs(fract(p.z)-.5));
			base = mix(base*vec3(.57,.73,.83), vec3(.52,.32,.14), stripe*(.39+.62*speckle));
			base *= 1.0 - .84 * cut * slot - .15 * joint;
			reflect_glass *= 1.0 - .89 * cut * slot;
			// Preserve bare channels and brass rails. The selvage sits inside each pair.
			float edge = 0.639 + 0.034 * (speckle - 0.5);
			cloth = 1.0 - smoothstep(edge - aa, edge + aa, x);
			cloth += smoothstep(.94-aa, .97+aa, x) * (1.0 - smoothstep(1.061-aa, 1.09+aa, x));
			cloth *= max(0.0, n.y);
		} else if (x < 2.05 && p.y < .045) {
			float edge = 1.88 - 0.13 * smoothstep(.49,.79,leach*.59+speckle*.55);
			float inside = smoothstep(1.32-aa, 1.37+aa, x) * (1.0 - smoothstep(edge-aa, edge+aa, x));
			float reach = smoothstep(13.49, 13.65, p.z) * (1.0 - smoothstep(20.65, 20.9, p.z));
			reach += smoothstep(27.16, 27.41, p.z) * (1.0 - smoothstep(43.24, 43.5, p.z));
			cloth = inside * reach;
			base *= 0.80 + 0.20 * smoothstep(1.29, 1.39, x);
		}
		if (cloth > 0.0) {
			vec3 wool = twill(vec2(x, p.z), grainy, leach, speckle, aa);
			base = mix(base, wool, cloth);
			rough = mix(rough, .82 + .10 * grainy, cloth);
			NORMAL_MAP_DEPTH = mix(mix(.64, .19, wet), 0.085, cloth);
			reflect_glass *= 1.0 - cloth;
			reflected = (vec3(.078,.046,.044) + vec3(.19,.24,.214) * sun) * cloth;
		}
		if (abs(p.z - 10.5) < 3.1 && x < 5.03) {
			// The 6 cm platform height is authored. Let its bronze lip catch
			// the overhead spill; keep the riser free of floor reflections.
			float top = max(n.y, 0.0);
			float rim = (1.0 - smoothstep(.012, .034, abs(p.z-13.42))) * top;
			base = mix(base, vec3(.54,.39,.23), rim * (.61 + .31 * grainy));
			base *= .47 + .53 * top;
			rough = .79;
			reflected += vec3(.048,.058,.061) * (1.0 - top);
			reflect_glass *= .16 * top;
			ambient += vec3(.18,.20,.23) * top;
			ao *= .68 + .32 * top;
		} else if (x < 5.0) {
			ao *= 1.0 - .34 * stair;
		}
		// The dais and raised service walk have their own contact and
		// distant reflections. They are above this receiving plane.
		if (plane == 0 && abs(p.y) < .045) {
			float shade = station_light(p.xz);
			ao *= shade;
			reflected *= mix(.23, 1.0, shade);
			reflect_glass *= shade;
		}
		sun *= 1.17 * max(n.y, 0.0);
	}
	vec2 mill_plane = plane == 1 ? vec2(abs(n.x)>abs(n.z)?p.z:p.x,p.y) : p.xz;
	vec4 wear = weather_at(mill_plane);
	if (plane == 1) {
		base = mix(base, weeping_wall(base,wear,p.y), .82);
	} else {
		base = mix(base, eroded_paving(base,wear,wet,1.-ao), .86);
		float broken = max(wear.z, smoothstep(.53,.91, wear.x)*.76);
		rough = mix(rough, .93, broken);
		reflected *= 1.-.68*broken;
		reflect_glass *= 1.-.78*broken;
	}
	// Wind-packed ochre chalk settles at the tide line and on dry flags.
	float dust = smoothstep(.56, .79, .67 * leach + .42 * speckle + .17 * grainy);
	dust *= (1.0 - cloth) * (1.0 - wet) * (plane == 1 ? 1.0 - smoothstep(0.6, 2.8, p.y) : 0.74);
	base = mix(base, vec3(.32,.195,.102), dust * .52);
	rough = mix(rough, .94, dust);
	NORMAL_MAP=detail;
	ALBEDO=base*ao;
	ROUGHNESS=rough;
	SPECULAR=mix(0.32, 0.13, cloth);
	EMISSION = base * ao * (ambient + key * sun * 1.55) + reflected + reflect_glass;
}
