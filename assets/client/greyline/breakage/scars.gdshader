shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

// One static surface per room. These marks never enter the gameplay
// impact pool. The UV band selects soot, oil, a tyre pair, or a chip.
uniform sampler2D scale_map : filter_linear_mipmap, repeat_enable;
varying vec2 at;
varying float kind;
varying vec2 axis;

void vertex() {
	kind = floor(UV.x * .5);
	at = vec2(UV.x-kind*2., UV.y)*2.-1.;
	vec3 p = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	axis = vec2(p.x+.72*p.y,p.z+.95*p.y);
}

void fragment() {
	vec4 crust = texture(scale_map,axis*.61);
	vec4 g = texture(scale_map,axis*.178+vec2(.24,.61));
	float r = length(at);
	float grit = .42*crust.r + .32*g.r + .26*crust.a;
	float blot = r + .81*(grit-.5);
	vec3 tint = vec3(.018,.013,.011);
	float alpha = 1.-smoothstep(.16,.98,blot);
	if (kind<.5) {
		// Ground contact. The dark core sits under the pile, the perimeter
		// breaks into dusty islands with the local grain of the concrete.
		float powder = smoothstep(.22,.54,r) * smoothstep(.31,.59,crust.a);
		tint = mix(tint,vec3(.285,.189,.119),powder);
		alpha = mix(1.-smoothstep(.14,.91,r),alpha,.48)*.86;
	} else if (kind<1.5) {
		float scale = smoothstep(.32,.54,g.r+.13*(crust.a-.5));
		float pool = 1.-smoothstep(.47,.57,r+.94*(grit-.5));
		tint = mix(vec3(.097,.059,.026),vec3(.012,.021,.026),pool);
		tint += vec3(.039,.063,.079) * scale * pool * crust.a;
		alpha = (.64*pool+.36*alpha)*(.51+.44*crust.a);
	} else if (kind<2.5) {
		// The rear set drifts out across the foreground.
		float lat = at.x-.24*(at.y*at.y-.54);
		float x = abs(lat);
		float line = abs(x-.58);
		float tyre = 1.-smoothstep(.076,.105,line+.029*(grit-.5));
		float tread = at.y*26.+line*3.7;
		float rib = smoothstep(.12,.33,abs(fract(tread)-.5));
		float fade = 1.-smoothstep(.12,.92,fwidth(tread));
		alpha = tyre*(.52+.48*mix(.41,rib,fade))*smoothstep(.22,.66,grit)*.9;
	} else if (kind<3.5) {
		// Exposed aggregate, chipped rim, black cavity.
		float d = r+.83*(crust.a-.5)+.46*(crust.g-.5);
		d += .16 * sin(at.x*13.0+at.y*7.0) * cos(at.y*8.0);
		float hole = 1.-smoothstep(.13,.34,d);
		float flake = 1.-smoothstep(.4,.55,d);
		tint = mix(vec3(.056,.039,.026),vec3(.31,.267,.219)*(.53+.59*crust.a+.58*at.y),flake);
		tint = mix(tint,vec3(.011,.007,.005),hole);
		alpha = 1.-smoothstep(.42,.89,d);
	} else {
		// A fire scar fans up the plaster from a single black foot.
		float flare = abs(at.x+.17*at.y);
		float smoke = flare+.71*grit-.48*at.y;
		tint = vec3(.039,.033,.028);
		alpha = (1.-smoothstep(.43,1.12,smoke))*(.5+.5*g.g);
	}
	ALBEDO = tint;
	ALPHA = alpha * (1.-smoothstep(.79,1.,max(abs(at.x),abs(at.y))))
		* (1.-smoothstep(19.,33.,length(VERTEX)));
}
