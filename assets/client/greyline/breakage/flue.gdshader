shader_type spatial;
render_mode unshaded, blend_mix, cull_back, shadows_disabled, depth_draw_never;

// Wind has one direction in world space even when the player turns back
// from the raised siding. The foot stays down inside the broken collar.
uniform sampler2D drift : repeat_enable, filter_linear_mipmap;
varying float phase;
varying float edge;

void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	phase = fract(dot(base.xz,vec2(.129,.347)));
	vec3 right = normalize(vec3(INV_VIEW_MATRIX[0].x,0.,INV_VIEW_MATRIX[0].z));
	float h = 1.0 - UV.y;
	vec3 p = right * VERTEX.x * (.21 + h * .79);
	p.y = h * 23.;
	p += vec3(-14.,0.,3.)*h*h;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(base+p,1.);
	edge = smoothstep(4.0, 16.0, length(base-CAMERA_POSITION_WORLD));
}

void fragment() {
	float y = 1.0 - UV.y;
	vec2 scroll = vec2(phase, phase + TIME*.037);
	float base = texture(drift, vec2(UV.x*.93,UV.y*.89) + scroll).r;
	float billow = texture(drift, vec2(UV.x,UV.y*2.6) + scroll*2.34 + vec2(TIME*.008,0.)).r;
	float ash = .66*base+.34*billow;
	float line = abs(2.0*UV.x - 1.0 + (base-.5)*.49);
	float body = 1.0 - smoothstep(.17,.92,line+.73*(.54-ash));
	float gain = (1.0-smoothstep(.34,1.,y))*smoothstep(.0,.072,y);
	ALBEDO = mix(vec3(.053,.055,.061),vec3(.24,.218,.19),billow);
	ALPHA = body * gain * edge * (.24+.56*ash) * (1.-smoothstep(.8,.996,abs(UV.x*2.-1.)));
}
