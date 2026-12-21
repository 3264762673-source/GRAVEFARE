shader_type spatial;
render_mode unshaded,cull_disabled,depth_draw_never;
uniform float clock;
varying float phase;
void vertex(){
	phase=float(INSTANCE_ID)*4.37;
	float a=UV.x*6.2831853;
	float h=1.-UV.y;
	float beat=clock*9.+phase;
	float spray=.4+.28*sin(beat+3.*a)+.21*sin(11.*a+phase)+.13*cos(17.*a+beat);
	float r=.21+h*(.51+.09*sin(7.*a+phase+beat));
	VERTEX=vec3(cos(a)*r,h*spray*.59,sin(a)*r);
}
void fragment(){
	float a=UV.x*6.2831853;
	float bubbles=.5+.24*cos(21.*a+phase)+.22*sin(38.*a-clock*7.+phase+UV.y*5.);
	ALBEDO=mix(vec3(.23,.52,.64),vec3(.87,.94,1.),bubbles);
	ALPHA=smoothstep(.0,.73,UV.y)*(.26+.58*bubbles)*(1.-smoothstep(.84,1.,UV.y));
}
