shader_type spatial;
render_mode unshaded,cull_back,depth_draw_never,fog_disabled;
uniform float arrival;
uniform float glance;
varying vec3 p;
varying vec3 n;
void vertex(){
	p=VERTEX;
	n=NORMAL;
	float hood=smoothstep(.159,.226,p.y)*(1.-smoothstep(.105,.122,abs(p.x)));
	VERTEX.x+=glance*(p.z+.041)*.22*hood;
	VERTEX.y+=glance*(p.z+.07)*.133*hood;
}
void fragment(){
	float code=round(UV2.y);
	float stamp=smoothstep(.018,.020,p.z)*(1.-smoothstep(.153,.193,abs(p.x)))*(1.-smoothstep(.024,.034,p.y));
	float plate=(1.-smoothstep(.15,.271,abs(p.x)))*(1.-smoothstep(.113,.19,abs(p.y)));
	float opacity=.362+.23*plate+.57*stamp;
	float fade=smoothstep(-.18,-.081,p.y)*(1.-smoothstep(.243,.494,p.y));
	vec3 nn=normalize(n);
	float edge=pow(clamp(1.-abs(nn.z),0.,1.),3.);
	vec3 shade=COLOR.rgb*mix(.414,1.061,stamp);
	shade+=vec3(.36,.22,.149)*edge*max(0.,nn.y);
	if (code==7.) {
		shade=vec3(.54,.93,1.);
		opacity+=.42;
	}
	if (code==1.) shade+=vec3(.126,.049,.018);
	ALBEDO=shade;
	ALPHA=min(opacity,1.)*arrival*fade;
}
