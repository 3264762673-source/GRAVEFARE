shader_type spatial;
render_mode unshaded, cull_disabled;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/nave/daybreak.gdshaderinc"

uniform sampler2D wear : repeat_enable, filter_linear_mipmap;
uniform sampler2D scratches : repeat_enable, filter_linear_mipmap;
uniform bool relay_window = true;
uniform bool lower_bay = false;
uniform sampler2D tracery : source_color, filter_linear_mipmap_anisotropic;
uniform float sunlight : hint_range(0.0, 1.4) = 0.80;
uniform float weathering : hint_range(0.0, 1.0) = 0.72;
uniform vec3 horizon : source_color = vec3(0.55,0.76,0.89);

varying vec3 world;
varying vec3 norm;
varying vec3 tint;
varying vec2 tex;
varying float sky;
varying float occ;

void vertex(){
	world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	norm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	tint = COLOR.rgb;
	if (world.z > 44.61 && world.y < 3.8 && abs(world.x - 30.) < 3.54) {
		// The old gallery casting also fits the entrance. Its lugs have a
		// trace of worn copper but no electrical connection to the lamps.
		tint = mix(vec3(.098,.138,.16), vec3(.31,.225,.127), step(.43, UV.x));
	}
	// Use a stable plane on each metal face and a cylindrical unwrap on the cast bronze.
	vec3 mask = abs(NORMAL);
	if (UV.x > 5.5) {
		tex = vec2(atan(VERTEX.x, VERTEX.z) * 0.63662, VERTEX.y * 0.48);
	} else {
		tex = (mask.x > mask.z ? (mask.x > mask.y ? VERTEX.zy : VERTEX.xz)
			: (mask.z > mask.y ? VERTEX.xy : VERTEX.xz))*0.47;
	}
	sky = smoothstep(4.8,14.5,world.y);
	occ = 0.63 + 0.37*smoothstep(0.0,0.95,abs(world.x-30.0));
}

float hash21(vec2 p){
	vec3 v = fract(vec3(p.xyx)*vec3(0.1031,0.11369,0.13787));
	v += dot(v,v.yzx+19.19);
	return fract((v.x + v.y) * v.z);
}

float edges(vec2 cell,vec2 w){
	vec2 d=abs(fract(cell)-0.5);
	vec2 aa=min(fwidth(cell),vec2(0.21));
	vec2 border = smoothstep(0.5-w-aa*0.55,0.5-w+aa*0.55,d);
	return max(border.x,border.y);
}

// A segmented bearing made of three unequal panes. The outer smoked
// panes preserve a strip of quiet wall beneath the high light.
vec3 bearing_glass(vec2 q, float clarity, float west) {
	vec2 housing = q - vec2(39.5, 7.84);
	float width = clamp(length(fwidth(q)), .026, .43);
	float bars = relay_bars(q, width);
	float bay = west * (1.0 - smoothstep(2.05, 2.62, abs(housing.x)));
	bay *= smoothstep(5.12, 6.20, q.y) * (1.0 - smoothstep(9.75, 10.41, q.y));
	vec2 dial = housing - vec2(.16,.19);
	float radius = length(dial);
	float cut = abs(radius - 1.55);
	float rim = (1.0 - smoothstep(.045-width,.058+width,cut)) * smoothstep(.13,.28,abs(dial.x));
	float aperture = 1.0 - smoothstep(1.43-width,1.55+width,radius);
	float brake = 1.0 - smoothstep(.16 - width,.18+width,abs(abs(dial.x) - .75));
	brake *= smoothstep(.21,.76,abs(dial.y));
	vec3 slate = mix(vec3(.235,.32,.38), vec3(.30,.48,.59), west);
	// The two brass returns carry the old station drive above the central socket.
	float spoke = abs(abs(dial.x) - .62 * abs(dial.y));
	spoke = 1.0 - smoothstep(.055-width*.45, .073+width*.48, spoke);
	float inner = 1.0 - smoothstep(.053-width*.38, .084+width*.52, abs(radius-.49));
	float pin = 1.0 - smoothstep(.21-width*.41, .25+width*.41, radius);
	float frame = max(inner, spoke * smoothstep(.4,.59,radius)) * aperture;
	vec3 sky_pane = mix(vec3(.265,.453,.567), vec3(.73,.835,.865), aperture);
	float spoke_fill = smoothstep(-.16, .16, abs(dial.x) - .62 * abs(dial.y));
	sky_pane *= mix(vec3(.76,.87,.97), vec3(1.0,.98,.94), spoke_fill);
	sky_pane = mix(sky_pane, vec3(.115,.172,.20), frame * .92);
	sky_pane = mix(sky_pane, vec3(.60,.39,.17), pin);
	sky_pane = mix(sky_pane, vec3(.60,.43,.24), max(brake * .63, rim));
	vec3 panes = mix(slate, sky_pane, bay);
	panes *= (.42 + .57 * clarity) * (.54 + .47 * smoothstep(5.13, 7.39, q.y));
	panes = mix(panes, vec3(.066,.102,.124), .69 * rim * bay);
	return mix(vec3(.065,.097,.123), panes, min(1., bars * 1.15));
}

void fragment() {
	float id=UV.x;
	vec3 eye=normalize(CAMERA_POSITION_WORLD-world);
	vec3 n=normalize(norm);
	n*=sign(dot(n,eye));
	vec3 late=normalize(vec3(0.72,0.53,-0.36));
	vec3 west = normalize(RELAY_TO_WINDOW);
	float primary = relay_window ? relay_sun(world) : 0.0;
	float west_face = max(0.0, dot(n, west));
	float direct = primary * west_face;
	float fres=1.0-clamp(dot(eye,n),0.0,1.0);
	vec3 re=reflect(-eye,n);
	vec3 patina=texture(wear,tex).rgb;
	float grain=texture(scratches,tex*2.81).r;
	float stain=patina.x*0.8+grain*0.2;
	float azimuth=0.5+0.5*dot(n,late);
	float pooled=max(0.0,1.0-abs(world.z-9.0)*0.19);
	float heights=smoothstep(5.2,11.0,world.y);
	vec3 diffuse=(vec3(0.17,0.26,0.33)+sunlight*vec3(0.68,0.82,0.91)*azimuth*azimuth);
	diffuse+=vec3(0.33,0.13,0.018)*(1.0-heights)*pooled;
	float copper=step(tint.b,tint.r-0.03);
	float oxide=smoothstep(0.26,0.60,1.0-stain)*weathering;
	vec3 base=mix(tint,vec3(0.145,0.268,0.235),copper*oxide*0.49);
	float tarnish=(0.41+0.93*stain);
	vec3 col=base*(tarnish+UV.y*0.17)*diffuse;
	float spec=pow(max(dot(re,late),0.0),16.0);
	spec += direct * pow(max(dot(re, west), 0.0), 24.0) * 0.83;
	spec += pow(max(dot(re,normalize(vec3(-0.41,0.29,0.47))),0.0),38.0)*0.19;
	spec+=pow(1.0-abs(re.y-.12)*0.79,18.0)*0.57;
	vec3 highlight=mix(vec3(0.52,0.72,0.93),vec3(0.98,0.69,0.41),copper);
	col+=highlight*(spec*(0.22+UV.y*0.26)+fres*fres*0.19)*(1.0-oxide*0.75);
	col += RELAY_SKY * (base * 1.09 + vec3(0.13)) * direct * sunlight;
	col += RELAY_SKY * base * relay_spill(world) * .52;
	if (id>1.5 && id<4.5){
		if(abs(id-3.0)<0.4){
			col=tint*(0.97+0.16*stain);
		}else{
			bool side=id>3.5;
			bool dome=world.y>10.3 && world.z>6.2 && world.z<44.95;
			vec2 uv=side ? world.zy : (dome?vec2(world.z,atan(world.y-10.35,world.x-30.0)*9.0):world.xy);
			float cloud = texture(wear, uv * .036).r;
			float run = smoothstep(.29,.89,stain+cloud*.41);
			float east = smoothstep(19.0, 42.0, world.x);
			if (side) {
				float clarity = .63 + .24 * cloud + .16 * run;
				col = bearing_glass(uv, clarity, 1.0 - east) * sunlight;
			} else {
				vec2 cells=uv*vec2(1.25,1.22);
				float divider=edges(cells,vec2(0.036,0.029));
				float sheet=hash21(floor(cells));
				float light=0.61+0.39*smoothstep(5.2,10.4,world.y);
				float clean=.45+.18*sheet+.17*run+.35*cloud;
				clean*=.55+.45*smoothstep(.042,.115,sheet);
				if (!dome) {
					// Keep the dial behind the bell bright enough for its spokes.
					clean *= 1.17;
				} else {
					clean *= 1.0 - 0.27 * sky;
				}
				col=tint*light*clean*(.62+east*.43+.08*sky)*sunlight;
				col=mix(col,vec3(.076,.132,.163),divider*.86);
			}
		}
	}else if (id>4.5 && id<5.5){
		vec2 brick=vec2(world.x*1.44,world.y*3.5);
		brick.x+=0.5*mod(floor(brick.y),2.0);
		col*=0.67+0.45*hash21(floor(brick));
		col=mix(col,vec3(0.15,0.13,0.14),0.58*edges(brick,vec2(0.015,0.04)));
	}else if (id>5.5){
		float bell=pow(max(0.0,1.0-abs(re.x-0.79)),8.0);
		float shoulder=smoothstep(.52,.96,-re.x)*(1.-smoothstep(.32,.73,abs(re.y)));
		col*=vec3(1.09,.87,.67)*(.62+.44*stain);
		col+=vec3(1.,.68,.31)*bell*(.54+grain*.69);
		col+=vec3(.32,.64,.86)*shoulder*(.31+.41*grain);
		col+=base*.24*stain;
	}
	// Skylight scattered up from the wet tiles reaches the brass tide marks.
	float under=1.0-smoothstep(3.75,5.35,world.y);
	col+=base*(.16+.088*grain)*under;
	if (world.z > 44.61 && world.y < 3.8 && abs(world.x - 30.) < 3.54) {
		col = col * vec3(.63,.68,.72) + vec3(.008,.014,.019);
	}
	float haze=1.0-exp(-0.006*length(world-CAMERA_POSITION_WORLD));
	if (lower_bay) {
		// Retain the station's original lead tracery. Quiet the lower panes
		// behind the fight without attenuating the directional key.
		vec3 pane = texture(tracery, UV).rgb;
		float value = dot(pane, vec3(.28,.48,.24));
		float glint = smoothstep(.047,.63,value);
		vec3 iron = vec3(.053,.080,.109);
		vec3 glass = mix(vec3(.215,.37,.47), vec3(.45,.38,.28), smoothstep(.12,.57,pane.r - pane.b));
		float frost = .77 + .12 * stain + .11 * grain;
		col = mix(iron, glass * frost, smoothstep(.053,.31,value)) + vec3(.095,.12,.13) * glint;
	}
	// Old smoke catches on the glass and dries into streaks along the ribs.
	vec4 soot = texture(scale_map, tex*.51);
	float blister = smoothstep(.43,.75,.56*soot.r+.34*soot.g+.10*soot.a);
	if (lower_bay || (id>1.5 && id<4.5)) {
		col *= 1.0 - .46*blister - .43*soot.b;
	} else if (id < 5.5) {
		col = mix(col, vec3(.253,.119,.062)*(.35+soot.a), .72*blister);
	}
	ALBEDO=mix(col,horizon,haze*(id>5.5?.18:.37));
}
