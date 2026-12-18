shader_type spatial;
render_mode unshaded,blend_add,cull_disabled,depth_draw_never,fog_disabled;

// Every dome shares this draw and the same step curve as the carriage.
uniform float current;
varying float lit;
void vertex(){
	vec3 pivot=VERTEX-vec3(UV*.51,0.);
	float nearest=floor(pivot.x/1.6+.5)*1.6;
	float step_index=clamp(abs(nearest)*.16,.0,1.);
	lit=smoothstep(.0,.115,current-.02-step_index*.82);
	vec4 eye=(MODELVIEW_MATRIX*vec4(pivot,1.));
	eye.xyz+=vec3(UV*.51,.133);
	POSITION=PROJECTION_MATRIX*eye;
}
void fragment(){
	float d=dot(UV,UV);
	float falloff=max(0.,1.-d);
	float core=exp(-17.*d);
	float streak=exp(-24.*abs(UV.y));
	ALBEDO=vec3(1.,.592,.282);
	ALPHA=lit*falloff*(.429*core+.148*falloff+.053*streak);
}
