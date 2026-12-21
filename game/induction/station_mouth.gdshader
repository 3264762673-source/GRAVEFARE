shader_type spatial;
render_mode unshaded,cull_disabled;
varying vec3 p;
varying vec3 normal;
void vertex(){
	p=VERTEX;
	normal=NORMAL;
}
void fragment(){
	if(p.z>34.) discard;
	float lamp=pow(max(0.,cos(1.047*p.z)),4.);
	float rim=abs(normal.y)*.45+.54*abs(normal.z);
	vec3 iron=mix(vec3(.041,.085,.135),COLOR.rgb*vec3(.42,.59,.82),.68);
	vec3 col=iron*(.75+rim)+vec3(.22,.108,.034)*lamp*(.34+rim);
	if(UV.x>.5)col=COLOR.rgb*vec3(1.5,1.04,.56);
	ALBEDO=mix(col,vec3(.12,.19,.26),smoothstep(-24.,40.,-p.z)*.74);
}
