shader_type spatial;
render_mode unshaded, fog_disabled;
uniform sampler2D surface_texture : source_color,filter_linear_mipmap,repeat_enable;
varying vec3 pos;
varying vec3 face;
varying float dist;
void vertex(){
	pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	face=NORMAL;
	dist=length(MODEL_MATRIX[3].xyz-CAMERA_POSITION_WORLD);
}
float hash(vec2 p) {
	vec3 q=fract(p.xyx*vec3(.1031,.103,.0973));
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
void fragment(){
	float x=abs(face.x)>.5?pos.z:pos.x;
	vec2 g=vec2(x*2.95,pos.y*1.82);
	vec2 f=fract(g);
	float seed=hash(floor(g));
	float zone=hash(floor(g/vec2(6.,3.)));
	vec2 edge=clamp(fwidth(g)*.5,vec2(.03),vec2(.33));
	vec2 pane=1.-smoothstep(vec2(.21,.25)-edge,vec2(.21,.25)+edge,abs(f-.5));
	float glass=pane.x*pane.y*step(abs(face.y),.1);
	float on=step(.55+zone*.24,seed);
	float fog=smoothstep(24.,145.,dist);
	vec3 base=mix(vec3(.028,.046,.088),vec3(.075,.126,.18),abs(face.x)+.2*step(.91,f.x));
	vec2 masonry = abs(face.y) > .5 ? pos.xz : vec2(x,pos.y);
	float course = dot(texture(surface_texture,masonry*.285).rgb,vec3(.25,.6,.15));
	base *= .48 + .52 * clamp(course/(OUTPUT_IS_SRGB ? .387 : .124), .37, 1.82);
	vec3 windows=mix(vec3(1.,.56,.18),vec3(.36,.74,.95),step(.71,zone))*(.23+.62*seed);
	vec3 col=base+glass*(.034+on*windows*(1.-.53*fog));
	col=mix(col,vec3(.165,.245,.354),fog*.78);
	col=mix(col,vec3(.15,.225,.30),.85*exp(-max(0.,pos.y+90.)*.17));
	float sash = smoothstep(.025,.07,abs(f.x-.5)+edge.x);
	float curtain = .7+.3*smoothstep(.12,.45,f.y);
	float occupied = glass*on*sash*curtain*(1.-.75*fog);
	ALBEDO=col-glass*on*windows*.42*(1.-fog);
	EMISSION=windows*occupied*(.53+.85*step(.92,seed));
}
