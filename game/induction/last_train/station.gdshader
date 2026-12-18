shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;

uniform float distance_run = 0.0;
uniform float water = 0.018;
uniform float go = 0.0;
uniform float jaw : hint_range(0.0, 1.0) = 0.;
uniform float clock = 0.0;
uniform bool mirror = false;
varying vec3 pos;
varying vec3 n;
varying vec3 eye;
varying float surface_height;

mat2 hinge(float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return mat2(vec2(c,s),vec2(-s,c));
}

float wiper_angle() {
	return mix(-.184, 1.28, smoothstep(.02, .98, .5 + .5*cos(3.38*clock)));
}

void vertex() {
	vec3 p = VERTEX;
	n = NORMAL;
	if (UV.x > 15.5) {
		float center = .694*sign(p.x);
		vec2 axis = vec2(center+.316*round((p.x-center)/.316),2.854);
		float swing = sin(clock*5. + p.x)*.075 + go*(.34-2.*(axis.x-center));
		p.xy = axis + hinge(swing)*(p.xy-axis);
		n.xy = hinge(swing)*n.xy;
	} else if (UV.x > 12.5 && UV.x < 14.5) {
		float angle = wiper_angle();
		vec2 pivot = vec2((UV.x < 13.5 ? .694 : -.694) + .237, 2.769);
		p.xy = pivot + hinge(angle) * (p.xy - pivot);
		n.xy = hinge(angle) * n.xy;
	} else if (UV.x > 11.5 && UV.x < 12.5) {
		float raised = 1.-smoothstep(3.82,4.44,clock) + smoothstep(6.25,6.94,clock) - smoothstep(9.18,9.91,clock);
		float angle = 1.092 * (1. - raised) + .012 * sin(clock * 5.3) - .12*raised;
		vec2 elbow = vec2(.509,2.867);
		p.xy = elbow + hinge(angle) * (p.xy - elbow);
		n.xy = hinge(angle) * n.xy;
	} else if (UV.x > 10.5) {
		if(UV.x > 14.5) {
			p.y += min(.0,p.y - 3.097) * jaw * 1.43;
			p.z += .005*jaw;
		}
		float look = smoothstep(2.59,3.33,clock) - smoothstep(3.87,4.67,clock);
		float up = smoothstep(6.84,7.3,clock) - smoothstep(7.44,7.96,clock);
		float yaw = .20 - .60*look - .61*up + .04*sin(clock*3.);
		float nod = .011 + .096*look + .038*cos(clock*6.35) - .18*up;
		vec3 neck = vec3(.71,3.067,.156);
		p -= neck;
		p.xz = hinge(yaw) * p.xz;
		p.yz = hinge(nod) * p.yz;
		n.xz = hinge(yaw) * n.xz;
		n.yz = hinge(nod) * n.yz;
		p += neck;
	} else if (UV.x > 9.5) {
		// A rolling wheel travels one circumference per revolution.
		float turn = distance_run / 0.605;
		mat2 spin = mat2(vec2(cos(turn),sin(turn)),vec2(-sin(turn),cos(turn)));
		vec2 hub = vec2(0.705, UV.y);
		p.yz = hub + spin * (p.yz - hub);
		n.yz = spin * n.yz;
	}
	pos = p;
	eye = (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz) - p;
	surface_height = p.y - water;
	if (mirror) {
		p.y -= 2.0 * surface_height;
		p.z += 0.014*sin(18.0*p.x + p.y*16.0 + clock*3.0);
	}
	VERTEX = p;
}

float wet_finger(vec2 q, vec2 a, vec2 b, float width) {
	vec2 line = b - a;
	float along = clamp(dot(q-a,line)/dot(line,line),0.,1.);
	float joint = 1.-smoothstep(.0,.19,abs(along-.55));
	return length(q-a-line*along) - width*(1.-.29*along+.13*joint);
}

// A cold palm compresses the beads on contact, leaving a thinning print
// that slips down the glass. All positions are in the windscreen plane.
vec3 wet_print(vec3 behind, vec2 pane, float age, float drops, float grit) {
	float hold = smoothstep(-.084,.014,age) * (1.-smoothstep(.17,.51,age));
	float stain = smoothstep(-.03,.016,age) * (1.-smoothstep(.33,.97,age));
	float slip = smoothstep(.12,.78,age);
	float grasp = smoothstep(.046,.36,age);
	float reach = smoothstep(.13,.42,age);
	float second = step(3.5,clock);
	vec2 q = hinge(.12-.20*slip+.14*second) * (pane - vec2(.382+.027*slip,3.023-.092*slip));
	q *= 1.12 - .15*hold;
	// Gather the little finger first. The longest fingers drag and leave
	// pressure islands along the knuckles before their tips come away.
	q.x += (.006-.021*grasp)*smoothstep(.12,.21,q.y);
	float heel = length((q-vec2(-.011,-.038))*vec2(1.16,.96))-.067;
	float shape = min(heel,length((q-vec2(-.006,.031))*vec2(.84,1.))-.067);
	shape = min(shape,wet_finger(q,vec2(-.066,.050),vec2(-.124+.047*grasp,.151-.061*grasp),.016));
	shape = min(shape,wet_finger(q,vec2(-.028,.079),vec2(-.061+.024*grasp,.208-.073*grasp),.019));
	shape = min(shape,wet_finger(q,vec2(.010,.076),vec2(.019-.020*reach,.242-.047*reach),.021));
	shape = min(shape,wet_finger(q,vec2(.048,.058),vec2(.098-.044*reach,.199-.054*reach),.018));
	shape = min(shape,wet_finger(q,vec2(.033,-.040),vec2(.103,.012),.034));
	shape = min(shape,wet_finger(q,vec2(.09,.007),vec2(.143-.025*reach,.084-.029*grasp),.024));
	float grain = fract(53.49*fract(dot(floor(pane*vec2(118.,79.)),vec2(.037,.18))));
	shape += .006*(grit-.5)+.004*drops+.003*(grain-.5);
	float palm = 1.-smoothstep(-.011,.011+.009*(1.-hold),shape);
	float wet = 1.-smoothstep(.0,.012,abs(shape));
	// The hollow stays translucent and the heel peels away first.
	float hollow = length((q-vec2(.001,.007))*vec2(1.,1.42));
	float crease = abs(length(q-vec2(.068,-.067))-.074);
	float grain_line = abs(q.y-.038+.25*q.x+2.8*q.x*q.x);
	float folds = (1.-smoothstep(.0,.007,min(crease,grain_line)))*(1.-smoothstep(.040,.081,hollow));
	float pads = smoothstep(.008,.063,hollow) * smoothstep(-.119,-.022,q.y);
	float contact = clamp(.54+.40*pads-.35*folds+.18*(grain-.5)-.13*drops,.15,1.);
	float wave = abs(length(q)-.065-.74*max(age,0.));
	float ripple = (1.-smoothstep(.0,.014,wave))*hold*(1.-smoothstep(.03,.25,age));
	vec3 cold = vec3(.27,.58,.62);
	vec3 col = mix(behind,vec3(.014,.026,.037)+cold*.058*grit,palm*contact*(.84*hold+.15*stain));
	float residue = stain*(wet*(.16+.25*grain)+palm*(.16*folds+.25*drops));
	return col + cold*(residue + (.21+.43*drops)*ripple);
}

void fragment() {
	if (surface_height < 0.0) {
		discard;
	}
	vec3 N = normalize(n);
	vec3 view_ray = normalize(eye);
	float depth = length(VERTEX);
	float range_factor = smoothstep(5.,44.,depth);
	vec3 tint = COLOR.rgb;
	float h = max(0., N.y);
	float rim = pow(clamp(1.-abs(dot(N,view_ray)),0.,1.),3.);

	float pool = max(0.,0.55 + 0.37*cos((pos.z + 1.72)*1.047));
	vec3 sun = normalize(vec3(-0.56,0.72,0.43));
	vec3 key = vec3(0.87,0.68,0.425)*max(0.,dot(N,sun));
	vec3 bounce = vec3(0.19,0.47,0.7)*max(0.,dot(N,vec3(0.81,0.32,-0.39)));
	vec3 fill = vec3(0.58,0.65,0.87) + h*0.24;
	float gloss = pow(max(0.,dot(N,normalize(view_ray+sun))),14.);
	vec3 col = tint*(fill + key + bounce) + (0.245*gloss + 0.145*rim)*vec3(0.67,0.82,1.);
	col *= 0.92 + pool * 0.22;
	col *= 0.56 + 0.44*smoothstep(0.,1.76,pos.y);
	// Sodium pool along the passenger windows and cool top light.
	col += vec3(0.2,0.078,0.016)*exp(-abs(pos.y-2.93)*2.56)*smoothstep(0.02,1.54,abs(pos.x));
	col += vec3(0.027,0.14,0.28)*exp(-abs(pos.y-6.03)*1.31)*pool;
	float grit = fract(52.982 * fract(dot(floor(pos.xy*104.)+floor(pos.z*104.),vec2(0.06711,0.00583))));
	col *= (0.963 + 0.074*grit);
	col = pow(max(col,vec3(0.0)),vec3(1.21))*vec3(0.60,0.49,0.43);
	col += vec3(0.052,0.059,0.086);
	if (pos.y < 1.35 && UV.x > 9.5) {
		// The cool reflection from the flooded deck follows the turning
		// facets. Keep the lower tread dark at its contact with the rail.
		float low = max(0., dot(N,vec3(.55,-.78,.29)));
		vec3 glint = vec3(.063,.105,.164) * (.24 + low);
		col = col * .70 + glint * (.19 + tint.b) * smoothstep(.24,.64,pos.y);
	}
	col = mix(col,col*vec3(1.28,.92,.80),smoothstep(1.82,3.55,pos.y));
	if (UV.x > 0.5 && UV.x < 6.) {
		float light = 1.;
		if (UV.x>1.5 && UV.x<2.5) { light=0.94+0.21*go; }
		if (UV.x>2.5 && UV.x<3.5) { light=1.-go; }
		if (UV.x>3.5 && UV.x<4.5) { light=go; }
		col = tint * mix(0.12,1.04,light);
		if (UV.x < 1.5) {
			vec3 warm = vec3(1.0,.71,.40);
			if (tint.r > .8) {
				col *= mix(warm,vec3(1.),.74*smoothstep(2.8,3.51,pos.y));
			} else {
				col *= vec3(.63,.62,.68);
			}
		}
		// Signal housings share the headlamp profile. The red channel carries
		// glass transmission, independent of the stop and departure colours.
		if (UV.x>2.5 && UV.x<3.5) { col=vec3(1.,.12,.055)*tint.r*mix(.16,.92,light); }
		if (UV.x>3.5 && UV.x<4.5) { col=vec3(.01,1.,.93)*tint.r*mix(.13,.91,light); }
	}
	// Tungsten light behind the rain-swept windscreen, with runoff
	// outside the blade arcs. The actor and both wipers are solid geometry.
	if (UV.x == 6.) {
		float amber = smoothstep(2.78,3.31,pos.y) + .18*cos(pos.x*3.);
		col = mix(vec3(.50,.27,.15),vec3(.9,.729,.48),amber);
		// Falloff under the metal hood and at the side channels.
		float edge_x = abs(abs(pos.x) - .694);
		float shade = max(smoothstep(.19,.53,edge_x),smoothstep(3.185,3.405,pos.y));
		col *= mix(vec3(.85,.81,.75),vec3(.46,.41,.42),shade);
		// The upper service rail interrupts the backlight behind the operator.
		float rail = 1. - smoothstep(.008,.056,abs(pos.y - 3.266));
		col *= 1. - .24 * rail;
		col += .029*grit;
	} else if (UV.x == 7.) {
		// The coat sits inside the cab. Keep direct sodium off the wool and
		// leave a pool of shade under the scarf and along the console.
		float stud = smoothstep(.18,.43,tint.r-tint.b);
		float collar = 1. - smoothstep(.035,.12,length((pos.xy-vec2(.718,3.049))*vec2(.62,1.)));
		float cuff = smoothstep(2.80,2.99,pos.y);
		col = tint * (vec3(.38,.46,.60) + .72*key + .40*bounce) * (.955+.09*grit);
		col += vec3(.55,.37,.23) * (.14 + .66*stud) * gloss;
		col += vec3(.04,.105,.15)*rim;
		col *= (.66+.34*cuff) * (1.-.52*collar);
	} else if (UV.y > 3.0 && UV.x >= 11. && UV.x < 15.5) {
		// The face uses its own rest height, including the moving lower lip.
		// Hold the eye sockets in shade while the amber key rolls over the jaw.
		float brim = smoothstep(3.13, 3.223, UV.y);
		float chin = smoothstep(3.044, 3.102, UV.y);
		float wrap = smoothstep(-.36,.89,dot(N, vec3(-.76,.33,.55)));
		float rail = max(0., dot(N, vec3(.79,.34,.35)));
		vec3 skin = tint * (vec3(.37,.39,.48) + vec3(.78,.66,.49) * wrap);
		skin += vec3(.13,.064,.039) * gloss + vec3(.05,.137,.204) * rail * rail;
		col = skin * (1.-.46*brim) * (.72+.28*chin);
		col += vec3(.29,.145,.071) * rim * max(0., -N.x);
	} else if (UV.x >= 11. && UV.x < 12.5) {
		float brass = smoothstep(.19,.4,tint.r - tint.b);
		col = .011 + tint * (vec3(.45,.49,.57)+.64*key+.52*rim);
		col += mix(.048,.26,brass) * gloss * vec3(1.,.86,.67);
		col += vec3(.273,.173,.105)*rim*max(0.,-N.x);
		col += vec3(.042,.14,.14)*go*max(0.,N.x);
		// Cool platform light grazes the shadow side. Occlude the
		// underside of the peak and keep the radio grille legible.
		float edge_light = max(0.,dot(N,vec3(.74,.37,.29)));
		col += vec3(.034,.083,.135)*edge_light*(.55+rim);
		col *= .84+.16*smoothstep(-.8,.08,N.y);
		if (UV.x > 11.20 && UV.x < 11.30) {
			// A narrow strip of window light tracks the convex glass as
			// the driver turns towards the open signal.
			vec3 reflected = reflect(-view_ray, N);
			float stripe = 1. - smoothstep(.04,.33,abs(reflected.y + .22 * reflected.x - .30));
			vec3 glass = tint * (.30 + .44 * max(0.,reflected.y));
			float mullion = smoothstep(.012,.09,abs(reflected.x + .19));
			float sill = 1.-smoothstep(.026,.19,abs(reflected.y + .48));
			col = glass + (.38 * stripe * mullion + .13 * rim) * mix(vec3(.97,.84,.66),vec3(.41,.92,.98),go);
			col += vec3(.071,.124,.17) * sill;
		}
	}
	if(pos.z > .015 && pos.z < .383 && abs(pos.x)<1.26 && pos.y>2.775 && pos.y<3.43 && view_ray.z>.12){
		// Intersect the sight line with the actual plane ahead of the cab.
		// The driver, handset and glazing share the same refraction field.
		vec2 pane = pos.xy + view_ray.xy*((.383-pos.z)/view_ray.z);
		vec2 from_hinge = pane-vec2(.694*sign(pane.x)+.237,2.769);
		vec2 local = hinge(-wiper_angle()) * from_hinge;
		float clear = (1.-smoothstep(.027,.27,abs(local.x)))*smoothstep(.09,.26,local.y);
		float column = pane.x*47.;
		float phase = fract(sin(floor(column)*13.21)*387.41);
		vec2 d = vec2((fract(column)-.51)*1.31, fract(pane.y*9.+phase+clock*(.28+.68*phase))-.5);
		float drops = (1.-smoothstep(.056,.24,length(d))) * smoothstep(.13,.57,phase);
		float streak = (1.-smoothstep(.07,.16,abs(d.x)))*smoothstep(.01,.48,d.y)*phase;
		float roof = 1.-smoothstep(.02,.13,abs(fract(pane.x*.91 + pane.y*.48 - .63*view_ray.x)-.47));
		float edge = smoothstep(.376,.536,abs(abs(pane.x)-.694));
		float rain = ((.16*drops+.076*streak) * (1.-clear)) + .096*roof + .045*edge;
		col += vec3(.62,.85,1.) * rain;
		float signal = pow(max(0.,1.-length(pane-vec2(1.34-.91*view_ray.x,3.17))*2.51),2.);
		col += mix(vec3(.29,.04,.019),vec3(.01,.22,.27),go)*signal;
		// On a tablet the gauntlet covers the inner pane. Use the clear
		// outer side of the same glass, away from the driver's eyeline.
		float glass_x = VIEWPORT_SIZE.x < 1.60*VIEWPORT_SIZE.y ? 1.36-pane.x : pane.x;
		if (clock>2.47 && clock<4.49 && glass_x>.14 && glass_x<.63) {
			float age = clock - (clock < 3.50 ? 2.58 : 3.59);
			vec2 impression = vec2(glass_x,pane.y) + (clock < 3.50 ? vec2(.0) : vec2(-.033,.037));
			col = wet_print(col, impression, age, drops, grit);
		}
	}
	if (mirror) {
		col *= vec3(0.45,0.55,0.67);
	}
	vec3 mist = vec3(0.059,0.126,0.202);
	col = mix(col,mist,range_factor*0.86);
	ALBEDO = col;
}
