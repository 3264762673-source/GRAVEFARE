shader_type spatial;
render_mode unshaded,blend_mix,depth_draw_never,cull_disabled;
void fragment(){
	float r=length(UV-.5)*2.;
	ALBEDO=vec3(.018,.024,.031);
	ALPHA=.67*(1.-smoothstep(.23,1.,r));
}
