shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;

// A narrow, optically broken filament along the projected view-model axis.
// Screen-height units keep its footprint bounded at the tightest field of view.
uniform float strength : hint_range(0.,1.) = 1.;
uniform float z_clip_scale : hint_range(.05,1.) = .6;
uniform float variation = .5;
uniform float progress : hint_range(0.,1.) = 0.;

void vertex(){
	vec3 origin=MODELVIEW_MATRIX[3].xyz;
	vec3 forward=-MODELVIEW_MATRIX[2].xyz;
	vec2 direction=forward.xy-origin.xy*forward.z/min(-.001,origin.z);
	vec2 axis=dot(direction,direction)>.00001 ? normalize(direction) : vec2(0.,1.);
	vec2 side=vec2(axis.y,-axis.x);
	float height=max(.001,-origin.z)*2./PROJECTION_MATRIX[1][1];
	float length_scale=mix(.173,.106,progress)*(.94+.12*variation);
	float width_scale=mix(.093,.057,progress);
	vec2 along=axis*length_scale*(VERTEX.y+.235);
	VERTEX=origin+vec3((along+side*width_scale*VERTEX.x)*height,0.);
	Z_CLIP_SCALE=z_clip_scale;
}

void fragment(){
	float t=1.-UV.y;
	float x=UV.x*2.-1.;
	float base=t-.257;
	float fork=.027*sin(27.*t+variation*TAU)+.017*cos(t*72.-variation*4.);
	float line=abs(x-fork*smoothstep(.18,.83,t));
	float flow=smoothstep(.11,.26,t)*(1.-smoothstep(.33,1.,t));
	float needle=flow*(1.-smoothstep(.013,.09+.12*flow,line));
	float halo=max(0.,1.-dot(vec2(x,base*3.95),vec2(x,base*3.95)));
	float wake=flow*(1.-smoothstep(.06,.41,line))*.31;
	float core=halo*halo*halo;
	vec3 warmth=vec3(.96,.62,.31)*core*.79;
	vec3 glint=mix(vec3(.35,.76,.88),vec3(1.,.96,.81),needle);
	ALBEDO=(warmth+glint*(needle+core*.42+wake))*(1.-.72*progress);
	ALPHA=strength;
}
