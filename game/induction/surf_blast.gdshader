shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float age;
float hash(vec2 p) {
	vec3 q = fract(p.xyx * vec3(.1031,.103,.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f*f*(3.-2.*f);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
void fragment() {
	vec2 p = vec2(UV.x-.5,1.-UV.y);
	vec2 q = p * vec2(8.,6.) + vec2(0.,-age*2.);
	float n = noise(q)*.52+noise(q*2.2)*.28+noise(q*5.)*.14+noise(q*11.)*.06;
	float r = length(vec2(p.x*2.5,(p.y-.32)*1.55)) + .65*(.5-n);
	float heat = 1.-smoothstep(.12,.98,r+age*1.42);
	vec3 smoke = mix(vec3(.045,.06,.08),vec3(.36,.39,.42),n);
	ALBEDO = mix(smoke,vec3(1.,.31,.045),heat);
	EMISSION = vec3(3.2,1.3,.28)*heat*heat;
	ALPHA = (1.-smoothstep(.47,.89,r))*smoothstep(0.,.09,p.y)*(1.-smoothstep(.19,1.7,age));
}
