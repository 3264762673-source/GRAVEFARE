shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

// The same beat can be revisited from either route or frozen on rotation.
// UV2.x holds the baked occlusion. UV2.y selects a rigid joint and a finish.
uniform vec3 eye;
uniform float current;
uniform float dawn;
uniform float clock;
uniform float sway;
uniform float arrival;
uniform sampler2D wear_map : filter_linear_mipmap, repeat_enable;
varying vec3 at;
varying vec3 normal_here;
varying vec3 weave;
varying flat float finish;
varying float occlusion;
varying float lit;

mat3 lean(float a) {
	float c = cos(a), s = sin(a);
	return mat3(vec3(c,s,0.),vec3(-s,c,0.),vec3(0.,0.,1.));
}
mat3 yaw(float a) {
	float c = cos(a), s = sin(a);
	return mat3(vec3(c,0.,-s),vec3(0.,1.,0.),vec3(s,0.,c));
}
mat3 nod(float a) {
	float c = cos(a), s = sin(a);
	return mat3(vec3(1.,0.,0.),vec3(0.,c,s),vec3(0.,-s,c));
}

void vertex() {
	weave = VERTEX;
	vec3 p = VERTEX;
	vec3 n = NORMAL;
	float selector = round(UV2.y);
	float bone = floor(selector * .125);
	finish = selector - 8.0 * bone;
	occlusion = UV2.x;
	bool distant = bone == 9. || bone == 10.;
	float x = distant ? 4.567 : 1.893;
	float child_turn = smoothstep(.29,1.42,clock);
	float greeting = smoothstep(.43,1.27,clock)*(1.-smoothstep(3.1,4.34,clock));
	float wave = sin(8.75*(clock-1.35));
	float breathe = sin(3.2*clock);
	float stop = sway*.21;
	float lit_at = distant ? .69 : .226;
	lit = smoothstep(lit_at,lit_at+.18,current);

	// Ankles and boots hang from the knees. The back of each thigh stays
	// fixed to the seat, avoiding gaps at the hip.
	if (bone == 1. || bone == 2.) {
		float w = 1.-smoothstep(.46,.53,p.y);
		float sign_side = (bone == 1.) ? -1. : 1.;
		float lift = .17+.15*sign_side*sin(5.4*clock+.7)+.12*greeting;
		mat3 pitch = nod(-w*lift);
		vec3 pin = vec3(1.307,.522,.69);
		p = pin + pitch*(p-pin);
		n = pitch*n;
	}

	if (bone == 3. || bone == 4. || bone == 5. || bone == 11.) {
		if (bone == 4.) {
			vec3 neck = vec3(1.307,.911,.425);
			float pitch = mix(.22,-.13,child_turn)+.091*sin(5.3*clock)*greeting;
			mat3 look = yaw(-.40-.42*child_turn+.05*breathe) * nod(pitch) * lean(.09*greeting);
			p = neck + look*(p-neck);
			n = look*n;
		}
		if (bone == 5.) {
			// The mitten first leaves the handle, tilts out, then settles back.
			vec3 elbow = vec3(1.497,.697,.518);
			float down = 1.07*(1.-greeting);
			mat3 forearm = lean(down+greeting*(.013+.231*wave))*nod(.57*(1.-greeting)-.28*greeting);
			p = elbow + forearm*(p-elbow);
			n = forearm*n;
		}
		if (bone == 11. && arrival < .5) {
			p = vec3(1.307,.74,.407);
		}
		vec3 hip = vec3(1.307,.51,.408);
		mat3 spine = lean(stop+.055*child_turn+.022*sin(4.2*clock))*nod(.054-.04*child_turn+.012*breathe);
		p = hip + spine*(p-hip);
		n = spine*n;
	}

	if (bone == 7. || bone == 8. || distant) {
		float wake = smoothstep(distant ? 1.81 : .98,distant ? 2.82 : 1.91,clock);
		if (bone == 8. || bone == 10.) {
			vec3 neck = vec3(x,1.068,.453);
			float agree = smoothstep(1.99,2.28,clock)-smoothstep(2.28,2.85,clock);
			mat3 look = yaw(mix(-.62,-.94,wake)+.046*sin(1.8*clock)) *
				nod(.307-.411*wake+agree*.177+.025*sin(3.3*clock));
			p = neck + look*(p-neck);
			n = look*n;
		}
		float breath = sin(2.6*clock+2.1*x);
		vec3 hip = vec3(x,.5,.4);
		mat3 spine = lean(stop*.55+.016*breath)*nod(.115-.109*wake+.017*breath);
		p = hip + spine*(p-hip);
		n = spine*n;
	}
	VERTEX = p;
	NORMAL = n;
	normal_here = n;
	at = p;
}

float sat(float v) { return clamp(v,0.,1.); }

void fragment() {
	vec3 N = normalize(normal_here);
	vec3 V = normalize(eye-at);
	vec3 L = normalize(vec3(-.66,1.,.35));
	vec3 rim_light = normalize(vec3(.16,.37,-.86));
	vec3 H = normalize(V+L);
	float f = pow(1.-sat(dot(N,V)),3.);
	float nap = texture(wear_map, weave.xy*3.15 + weave.zz*vec2(2.4,.8)).r;
	vec3 cloth = COLOR.rgb * (.84+.29*nap);
	float ao = .22+.78*occlusion;
	vec3 warm = vec3(1.,.702,.415);
	vec3 edge = vec3(.349,.681,.957);
	float ray = sat(dot(N,L));
	float back = sat(dot(N,rim_light));
	float dark = .13+.14*dawn;
	float reach = mix(.14,1.,lit)*smoothstep(.06,.89,at.y);
	if (weave.x < 1.48 && weave.y > 1.057 && finish == 0.) {
		// Raised vertical ribs in the woollen cap.
		float twist = atan(weave.z-.412,weave.x-1.307);
		cloth *= .926+.074*sin(37.*twist);
	}
	vec3 result = cloth*(dark*edge + (.16+.87*ray)*reach*warm);
	result += cloth*(.17+.09*ray)*lit*sat((at.y-.31)*1.7);
	result += f*(.048+.14*back)*edge + back*cloth*edge*(.24+.31*dawn);
	if (finish == 1.) {
		result += warm*reach*.83*pow(sat(dot(N,H)),24.);
		result += cloth*(.17+.09*ray)*lit*sat((at.y-.31)*1.7);
	result += f*.39*edge;
	} else if (finish == 2.) {
		vec3 sky = reflect(-V,N);
		float blink = exp(-26.*abs(sky.y-.12));
		// A pair of warm car lamps crosses the cool safety glass as the head turns.
		float lamp = smoothstep(.958,.998,dot(sky,normalize(vec3(-.32,.29,.96))));
		result += warm*lamp*(.19+.34*lit);
		result += vec3(.09,.35,.48) * (.16 + sat(.17+sky.y)) + f*.36*edge;
		result += warm*reach*(.84*blink + .29*pow(sat(dot(N,H)),18.));
	} else if (finish == 3.) {
		result = COLOR.rgb * (.45 + .66*lit);
	}
	ALBEDO = result*ao + vec3(.015,.023,.034);
}
