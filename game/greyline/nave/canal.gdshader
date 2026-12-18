shader_type spatial;
render_mode unshaded, cull_back;

uniform sampler2D current : repeat_enable, filter_linear_mipmap;
uniform vec3 abyss : source_color = vec3(0.033,0.107,0.142);
uniform vec3 sky : source_color = vec3(0.507,0.668,0.709);
uniform float ripple : hint_range(0.0,0.4) = 0.19;
varying vec3 world;

void vertex() {
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}

void fragment() {
	vec2 uv=world.xz;
	vec2 flow=vec2(TIME*0.073,TIME*0.011);
	vec2 r=texture(current,uv*vec2(.19,.31)-flow).rg;
	vec2 s=texture(current,uv.yx*vec2(.48,.29)+flow.yx*.46).rg;
	vec2 surface=(r+s-1.)*ripple;
	vec3 eye=normalize(CAMERA_POSITION_WORLD-world);
	vec3 normal=normalize(vec3(surface.x,1.0,surface.y));
	vec3 reflect_dir=reflect(-eye,normal);
	float glancing=pow(1.-clamp(dot(normal,eye),0.,1.),3.);
	// Reflect the long glazed roof and its transverse braces, down to the water.
	vec2 roof=uv+(16.75-world.y)*reflect_dir.xz/max(.1,reflect_dir.y);
	vec2 c=abs(fract(roof*vec2(.188,.166667))-.5);
	float frame=smoothstep(.432,.482,max(c.x,c.y));
	float open=1.-smoothstep(11.9,13.1,abs(roof.x-30.0));
	open*=smoothstep(5.0,7.0,roof.y)*(1.-smoothstep(42.,45.,roof.y));
	vec3 col=mix(abyss,sky*(.65-.43*frame),(.22+.56*glancing)*open);
	vec2 streak=uv*vec2(.18,1.7)-flow*1.47;
	float wave=texture(current,streak).r*0.45+texture(current,streak*vec2(.89,1.2)+flow).r*.55;
	float sheen=smoothstep(.56,.84,wave);
	col+=vec3(.084,.13,.135)*sheen*open;
	col*=.68+.47*wave;
	float edge=min(3.-abs(uv.y-24.),12.-abs(uv.x-30.));
	float foam=1.-smoothstep(.055,.57,edge+.45*(r.x+s.x-1.03));
	col+=vec3(.21,.36,.36)*foam*pow(wave,1.18);
	float spill=smoothstep(7.,12.,abs(uv.x-30.0));
	col+=vec3(.52,.22,.07)*pow(spill*r.x,2.);
	float glitter=pow(max(0.,dot(normalize(vec3(.68,.53,-.31)),reflect_dir)),128.);
	ALBEDO=col+glitter*vec3(1.,.82,.52);
}
