shader_type spatial;
render_mode cull_disabled;

// One indexed surface per unit. UV stores integer part and finish codes.
// Vertex alpha is the coating left on the casting. No alpha blending.
// All animation is sampled on the pausable gameplay clock.
uniform int kind = 0;
uniform sampler2D wear : repeat_enable, filter_linear_mipmap;
uniform vec4 motion = vec4(0.0, 0.0, 0.0, 0.0); // activation, age, rotor, lamp
uniform vec2 force = vec2(0.0);
uniform bool reverse_signal = false;
varying vec3 rest;
varying float finish;

mat2 spin(float a) {
	return mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
}

void vertex() {
	rest = VERTEX;
	finish = UV.y;
	float g = UV.x;
	float f = motion.x;
	float age = motion.y;
	float a = motion.z;
	float burst = motion.w;
	vec3 v = rest;
	vec3 n = NORMAL;
	if (kind == 0 && g > 0.5) {
		// A travelling bend starts above the ferrule. The root stays
		// clamped even at full contact and the copper glint follows the fold.
		float h = max(0.0, rest.y - 0.127);
		float root = 0.102 / (0.102 + h);
		float travel = h * (1.0 - root);
		float slope = 1.0 - root * root;
		float phase = 12.4 * age + g * 0.149 - h * 1.5;
		float curl = 0.625 * f + 0.91 * burst * cos(phase);
		float drop = clamp(dot(force, force) * (0.243 * f + 0.26 * burst), 0.0, 0.72);
		v.xz += force * (travel * curl);
		v.y -= travel * drop;
		// Inverse transpose of the height-dependent shear and compression.
		float shear = slope * curl + 1.365 * travel * burst * sin(phase);
		n.y = (n.y - dot(n.xz, force) * shear) / (1.0 - slope * drop);
		n = normalize(n);
	} else if (kind == 1 && g > 0.5 && f>0.) {
		// The pallet stays level. Fourteen solid fragments fall in two
		// ballistic arcs, with different moments of first floor contact.
		float pos = mod(g,2.0)>0.5 ? 1.:-1.;
		vec3 pivot;
		if (g<6.5) {
			pivot = vec3(0.,0.218+floor((g-1.)*0.5)*0.198,0.366*pos);
		} else if (g<8.5) {
			pivot = vec3(pos*0.425,0.427,0.);
		} else if (g<12.5) {
			pivot = vec3(pos*0.414,0.41,g<10.5?0.366:-0.366);
		} else {
			pivot = vec3(pos*0.233,0.757,0.);
		}
		float k = fract(g*0.618033);
		float flight = clamp(age/(0.39+0.19*k),0.,1.);
		float hop = clamp((age-0.39-0.19*k)/0.23,0.,1.);
		float launch = flight*(1.-flight)*(1.2+k)+0.48*hop*(1.-hop);
		float slide = 1.-(1.-flight)*(1.-flight);
		v -= pivot;
		if (g < 6.5 || (g > 8.5 && g < 12.5)) {
			mat2 roll = spin(-pos * 1.5708 * flight);
			v.yz = roll * v.yz;
			n.yz = roll * n.yz;
		} else if (g<8.5) {
			mat2 roll = spin(-pos * 1.5708 * flight);
			v.xy = roll * v.xy;
			n.xy = roll * n.xy;
		}
		mat2 twist = spin((k-0.5)*4.76*slide);
		v.xz = twist * v.xz;
		n.xz = twist * n.xz;
		v.xz += pivot.xz + (force * (0.36 + k * 0.61) + vec2(cos(g*2.1),sin(g*2.1)) * 0.56) * slide;
		v.y += mix(pivot.y,0.057 + 0.034*k,flight)+launch;
	} else if (kind == 2 && g > 0.5) {
		mat2 sway = spin(a);
		v.xy = vec2(0.,3.63) + sway * (rest.xy-vec2(0.,3.63));
		n.xy = sway*n.xy;
	} else if (kind == 4 && g > 0.5) {
		mat2 wheel = spin(a);
		v.xy = vec2(0.,0.89) + wheel*(rest.xy-vec2(0.,0.89));
		n.xy = wheel*n.xy;
	} else if (kind == 5 && g > 0.5) {
		v.y -= f*0.043;
	} else if (kind == 7 && g > 0.5) {
		mat2 needle = spin(2.15-3.78*f+0.62*burst*sin(age*18.4));
		v.xy = vec2(0.,1.33) + needle*(rest.xy-vec2(0.,1.33));
		n.xy = needle*n.xy;
	} else if (kind == 8 && g > 0.5) {
		float t = clamp((age-0.022*g)/(1.16+0.043*g),0.,1.);
		float rise = 4.*t*(1.-t)*burst;
		mat2 flutter = spin(rise*sin(9.*age+2.6*g)*0.42);
		v.yz = flutter*v.yz;
		n.yz = flutter*n.yz;
		v.xz += rise*(force * 0.64 + vec2(sin(g),cos(g))*0.21);
		v.y += rise*(0.47+0.063*g);
	} else if (kind == 9 && g > 0.5) {
		mat2 wheel = spin(a);
		v.xy = vec2(0.,1.68) + wheel*(rest.xy-vec2(0.,1.68));
		n.xy = wheel*n.xy;
	} else if (kind == 10 && g > 0.5) {
		if (reverse_signal && g>1.5) {
			v.x = -v.x;
			n.x = -n.x;
		}
		mat2 tilt = spin(3.14159*f+0.13*burst*sin(age*18.));
		v.yz = vec2(1.57,0.) + tilt * (rest.yz-vec2(1.57,0.));
		n.yz = tilt*n.yz;
	} else if (kind == 11 && g > 0.5) {
		mat2 wheel = spin(a);
		v.xz = wheel*v.xz;
		n.xz = wheel*n.xz;
	} else if (kind == 12 && g > 0.5) {
		v.y -= 1.05*f;
	}
	VERTEX = v;
	NORMAL = n;
}

void fragment(){
	vec2 uv = rest.xz + vec2(0.28,0.89)*rest.y;
	float dirt = texture(wear,uv*1.3).r;
	float fine = texture(wear,uv*5.13).r;
	float glaze = step(3.5,finish);
	float tide = rest.y+0.07*(dirt-0.5)-0.256;
	float dry = smoothstep(-0.017,0.014,tide);
	float lime = 1.0-smoothstep(0.003,0.029,abs(tide));
	float rust = smoothstep(0.55,0.92,0.78*dirt+0.24*fine)*(1.0-glaze);
	// Bare bevels follow the moving part. Patches of coating break the
	// highlight instead of drawing a uniform bright line around each face.
	float lip = (1.0-COLOR.a) * (1.0-glaze);
	float polish = lip * smoothstep(0.28,0.65,dirt*0.63+fine*0.37);
	vec3 metal = mix(COLOR.rgb * (0.64+0.52*dirt),vec3(0.43,0.18,0.09),rust*0.81);
	metal = mix(metal, vec3(0.36,0.385,0.395), 0.33*polish);
	if (kind == 1 && finish > 2.5 && finish < 3.5) {
		float timber = texture(wear, vec2(rest.x+rest.z,rest.y*9.)+dirt*0.08).r;
		metal *= 0.81+0.49*timber;
	}
	if (kind!=8) {
		metal *= 0.74+0.26*dry;
		metal += vec3(0.24,0.26,0.25)*lime;
	}
	float rim = 1.0-clamp(abs(dot(NORMAL,VIEW)),0.0,1.0);
	float edge = pow(rim,3.0);
	float up = dot(NORMAL,VIEW_MATRIX[1].xyz);
	float bounce = 0.11 * max(-up, 0.0) + 0.052 * (1.0 - abs(up));
	vec3 glow = metal * (0.24 + 0.09*max(0.,up) + bounce)+vec3(0.06,0.1,0.135)*edge;
	if (finish < 0.5 || finish > 2.5) {
		// Soft arch above and a narrower reflection of the wet floor.
		// Use the normal after articulation, including the swinging chain.
		float height = dot(reflect(-VIEW,NORMAL),VIEW_MATRIX[1].xyz);
		float arch = smoothstep(0.13,0.84,height);
		float floor_band = 1.0-smoothstep(0.05,0.36,abs(height+0.53));
		vec3 sky = mix(vec3(0.009,0.016,0.025), vec3(0.13,0.18,0.23), arch);
		vec3 deck = vec3(0.113,0.071,0.045) * floor_band * (0.4 + 0.6 * dry);
		float steel = (1.0 - glaze) * (1.0 - rust*0.65) * (kind == 8 ? 0.0 : 1.0);
		glow += (sky + deck) * steel * (0.39 + polish * 0.86 + 0.22 * rim);
		if (kind == 0) {
			// A high window reflected in both the curved porcelain and the
			// pressed folds. Keep the return broad enough for a moving phone.
			float window = dot(reflect(-VIEW,NORMAL), VIEW_MATRIX[0].xyz) + 0.42 * height;
			float streak = 1.0 - smoothstep(0.055, 0.33, abs(window - 0.28));
			float crown = smoothstep(0.143, 0.23, rest.y);
			float patina = crown * smoothstep(0.022, 0.15, COLOR.b - COLOR.r);
			vec3 tint = mix(vec3(0.156,0.086,0.036), vec3(0.024,0.125,0.112), patina);
			glow += tint * (0.24 * crown + 0.36 * patina + 0.52 * polish);
			glow += vec3(0.125,0.19,0.213) * streak * (0.37 + 0.62 * glaze + 0.37 * polish);
		}
	}
	if (finish>0.5 && finish<2.5) {
		float brightness = 0.56;
		vec3 enamel=COLOR.rgb;
		if (finish>1.5) {
			enamel = mix(enamel,vec3(0.42,0.97,0.93),smoothstep(0.26,0.82,motion.x));
			brightness = 0.27 + 0.65*motion.x;
		}
		if (kind==0) { brightness += 0.49*motion.w; }
		if (kind==1) { brightness *= 1.-motion.x; }
		if (kind==3) {
			float shade = smoothstep(0.10,0.24,abs(rest.y-1.78));
			brightness = (0.80 - 0.22 * shade) * (0.87 + 0.16 * fine) * motion.w;
		}
		if (kind==11) { brightness = 0.24 + 0.79*motion.x; }
		glow = enamel*brightness;
		metal *= 0.47;
	}
	ALBEDO = metal;
	ROUGHNESS = clamp(0.13+dry*0.23+dirt*0.37+rust*0.22-glaze*0.18-0.19*polish,0.18,0.91);
	METALLIC = kind==8 || glaze>0.5 ? 0.08 : 0.48 + 0.39 * polish;
	EMISSION = glow;
}
