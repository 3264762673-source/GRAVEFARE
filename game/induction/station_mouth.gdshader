shader_type spatial;
render_mode unshaded,cull_disabled;
uniform sampler2D surface_texture : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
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
	// The vault is compressed along its length. Project in metres on the
	// major face and keep the light strips independent of the weathering.
	vec3 q = p * vec3(1.,1.,.7);
	vec3 a = abs(normal);
	vec2 plate = a.y > max(a.x,a.z) ? q.xz : (a.x > a.z ? q.zy : q.xy);
	float grain = dot(texture(surface_texture, plate*.64).rgb,vec3(.25,.6,.15));
	iron *= .61 + .39 * clamp(grain / (OUTPUT_IS_SRGB ? .273 : .062), .32, 1.63);
	vec3 col=iron*(.75+rim)+vec3(.22,.108,.034)*lamp*(.34+rim);
	if(UV.x>.5)col=COLOR.rgb*vec3(1.5,1.04,.56);
	ALBEDO=mix(col,vec3(.12,.19,.26),smoothstep(-24.,40.,-p.z)*.74);
}
