shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, fog_disabled, cull_disabled;
void vertex(){
	vec3 center=(MODELVIEW_MATRIX*vec4(0.,0.,0.,1.)).xyz;
	center.z+=.16;
	POSITION=PROJECTION_MATRIX*vec4(center+VERTEX,1.);
}
void fragment(){
	vec2 d=UV-.5;
	float r=length(d);
	float core=exp(-r*16.);
	float mist=exp(-r*6.)*(1.-smoothstep(.24,.5,r));
	float flare=exp(-abs(d.y)*180.)*exp(-abs(d.x)*12.);
	ALBEDO=vec3(1.,.42,.105);
	ALPHA=.42*core+.22*mist+.23*flare;
}
