shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, skip_vertex_transform;

// Source is the lower edge of the open mouth in the catchment's local
// metre frame. Flight, impact and capillary waves share one launch time.
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform vec3 source;
uniform vec4 reflection : source_color;
uniform float reach = 26.;
uniform float elapsed = 0.;

varying vec2 uv;
varying float phase;
varying float stage;
varying float fade;
varying vec2 wetting;
varying float release;
varying float noise_key;

float hash(float n) {
	return fract(sin(n * 154.493 + 7.19)*365.619);
}

void vertex() {
	uv = VERTEX.xy;
	vec3 seat = MODEL_MATRIX[3].xyz;
	float patch = hash(dot(floor(seat.xz*2.), vec2(.137,.273)));
	float d = length(CAMERA_POSITION_WORLD-seat);
	fade = (1.-smoothstep(reach*.63,reach,d));
	stage = -1.;
	phase = 0.;
	release = 0.;
	noise_key = patch;
	wetting = uv + seat.xz*.73;
	vec3 local = vec3(uv.x*1.148,0.,uv.y*.934);
	int n = INSTANCE_ID-13;
	if (INSTANCE_ID > 0 && n < 0) {
		// Twelve connected sections follow the same ballistic arc. Travel
		// time carries the upstream pulse down the line before breakup.
		stage = 4.;
		float s = (float(INSTANCE_ID-1)+.5+.5*uv.y)/12.;
		phase = s;
		float flight = (sqrt(.64+19.62*source.y)-.8)/9.81;
		float t = s*flight;
		release = elapsed+2.*patch-t;
		float wobble = sin(release*12.56637);
		vec3 v = vec3(-source.x/flight,-.8,-source.z/flight);
		local = source + t*v - vec3(0.,4.905*t*t,0.);
		local.xz += s*vec2(.052*wobble,.044*cos(release*15.70796));
		v.y -= 9.81*t;
		vec3 eye = (MODELVIEW_MATRIX*vec4(local,1.)).xyz;
		vec2 dir = (MODELVIEW_MATRIX*vec4(v,0.)).xy;
		vec2 side = vec2(dir.y,-dir.x)/max(length(dir),.001);
		float width = (.033-.014*s)*(.87+.13*wobble)*clamp(d*.14,1.,1.66);
		VERTEX = eye + vec3(uv.x*side*width,0.);
		fade *= smoothstep(.37,1.06,-eye.z);
	} else if (n >= 0) {
		float i = float(n / 4);
		stage = float(n % 4);
		float a = hash(i+1.23+patch);
		float b = hash(i+8.7);
		float c = hash(i+51.7);
		noise_key = a;
		float clock = mod(elapsed+patch*2.+i*.377+.125*b,2.);
		float speed = .43 + .67*c;
		float flight = (sqrt(speed*speed+19.62*source.y)-speed)/9.81;
		vec2 impact = vec2(a-.5,b-.5) * vec2(.252,.339);
		phase = clock-flight;
		if (stage > 2.5) {
			// Clipped to a single small disturbance on the receiving plate.
			float r = .054 + .441*clamp(phase*1.58,0.,1.);
			local = vec3(impact.x+uv.x*r,.003,impact.y+uv.y*r);
			fade *= smoothstep(.0,.043,phase)*(1.-smoothstep(.125,.626,phase));
			if (fade < .001) local = vec3(0.);
		} else {
			vec3 velocity;
			vec2 size;
			if (stage < .5) {
				float t = min(flight,clock);
				velocity = vec3((impact.x-source.x)/flight,-speed,(impact.y-source.z)/flight);
				local = source + t*velocity - vec3(0.,4.905*t*t,0.);
				velocity.y -= 9.81*t;
				size = vec2(.011+.008*a,.023+.016*length(velocity));
				fade *= smoothstep(.0,.04,clock)*(1.-smoothstep(-.032,.006,phase));
			} else {
				float angle = a*6.283 + stage*2.429;
				float force = .86 + .734*hash(stage+c);
				float t = clamp(phase,0.,.4);
				velocity = vec3(cos(angle)*.676,force,sin(angle)*.676);
				local = vec3(impact.x,0.,impact.y) + t*velocity - vec3(0.,4.905*t*t,0.);
				velocity.y -= 9.81*t;
				size = vec2(.008+.008*b,.015+.014*force);
				fade *= smoothstep(.0,.013,phase)*(1.-smoothstep(.05,.24,phase))
					*smoothstep(.0,.015,local.y);
			}
			vec3 eye = (MODELVIEW_MATRIX * vec4(local,1.)).xyz;
			vec2 tangent = (MODELVIEW_MATRIX * vec4(velocity,0.)).xy;
			tangent /= max(.001,length(tangent));
			vec2 side = vec2(tangent.y,-tangent.x);
			float far_scale = clamp(d*.122,1.,2.05);
			vec2 turn = side*uv.x*size.x*far_scale + tangent*uv.y*size.y;
			fade *= smoothstep(.43,1.13,-eye.z);
			VERTEX = eye + vec3(turn * step(.001,fade),0.);
		}
	}
	if (stage < -.5 || (stage > 2.5 && stage < 3.5)) {
		VERTEX = (MODELVIEW_MATRIX * vec4(local,1.)).xyz;
	}
}

void fragment() {
	float alpha = 0.;
	vec3 shade = reflection.rgb;
	if (stage < -.5) {
		vec4 soot = texture(grain,wetting*.71);
		float r = length(uv) + .42*(soot.r-.48) - .095*soot.b;
		float pool = 1.-smoothstep(.492,.613,r);
		float ground = 1.-smoothstep(.344,.97,r);
		vec2 facing = normalize(vec2(.001,.001)+INV_VIEW_MATRIX[2].xz);
		float path = dot(uv,facing);
		float glint = (1.-smoothstep(.03,.25,abs(uv.x-.22*path+.39*(soot.g-.5))))
			*smoothstep(.36,.72,soot.r+.21*soot.a);
		shade = mix(vec3(.044,.036,.028),reflection.rgb*(.083+.31*glint),pool);
		alpha = (.37*ground+.31*pool)*(.84+.25*soot.a);
	} else if (stage > 3.5) {
		float pressure = .56+.33*sin(release*6.283185)+.21*sin(release*15.70796);
		float flow = smoothstep(.19,.56,pressure);
		float fringe = abs(uv.x-.29*sin(release*37.699));
		float split = .56+.26*sin(release*75.398)+.16*cos(release*103.673);
		float bright = 1.-smoothstep(.02,.48,fringe);
		float liquid = mix(1.,smoothstep(.19,.82,split),phase);
		shade = mix(reflection.rgb*.46,vec3(.91,.949,.99),bright*split);
		alpha = (1.-smoothstep(.49,.995,abs(uv.x)))*flow*liquid*(.32+.34*bright);
	} else if (stage > 2.5) {
		vec2 p = uv;
		float r = length(p);
		float footprint = clamp(fwidth(r),.016,.18);
		float wave = abs(r-.818);
		float second = abs(r-.54+.37*phase);
		float arc = smoothstep(.04,.87,.52+.36*sin(5.2*p.x+noise_key*6.2)+.32*p.y);
		float ring = 1.-smoothstep(.007,.035+footprint,wave);
		ring += .57*(1.-smoothstep(.009,.044+footprint,second));
		float lip = 1.-smoothstep(.0,.053+footprint,abs(r-.718));
		shade = mix(reflection.rgb,vec3(.018,.039,.051),.96*lip);
		alpha = arc*(.58*ring+.3*lip)*(.98-2.*footprint)*(1.-smoothstep(.911,.993,r));
	} else {
		float taper = max(.11,.56-.34*uv.y);
		float grain_shape = length(vec2(uv.x/taper,uv.y));
		float glint = 1.-smoothstep(.06,.97,grain_shape);
		shade = mix(reflection.rgb,vec3(.961,.985,1.),.41*glint);
		alpha = glint*(.776+.168*noise_key);
	}
	ALBEDO = shade;
	ALPHA = alpha*fade;
}
