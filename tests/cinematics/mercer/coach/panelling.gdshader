shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D surface_texture : filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D pitting : filter_linear_mipmap,repeat_enable;
uniform float shelter = 0.0;
uniform bool clay = false;
uniform bool yard = false;
varying vec3 local;
varying vec3 world;
void vertex() {
	local = VERTEX;
	world = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
}
void fragment() {
	vec2 grain = local.xy+local.z*vec2(.29,.86);
	float lap = texture(surface_texture,grain*3.4).g;
	float grit = texture(pitting,grain*6.3).r;
	float key = round(UV2.y);
	float metal = 1.-step(.5,abs(key-1.));
	float leather = 1.-step(.5,abs(key-4.));
	float knit = max(1.-step(.5,abs(key-5.)),step(13.,key));
	vec3 base = COLOR.rgb*(.55+.33*lap+.24*grit);
	base *= mix(vec3(1.),vec3(.86,.81,.78),knit);
	float tooth = .5+.5*cos(grain.y*1810.)*sin(grain.x*1850.);
	float weave = (1.-smoothstep(.003,.006,length(fwidth(grain))))*knit;
	base *= (1.-.18*tooth*weave);
	float occlusion = .36+.64*UV2.x;
	float cast = (1.-smoothstep(.7,1.25,length((local.xz-vec2(.29,.38))*vec2(4.75,7.7))))*shelter;
	cast *= 1.-smoothstep(.03,.125,abs(local.y-.46));
	base *= (1.-.74*cast)*occlusion;
    // The floor under the bench is screened by the shell. Keep its
    // alternating grain, with a softer contrast inside the glass.
    if (local.y<.15 && !clay) {
        float bounce=.25+.75*smoothstep(.032,.15,local.y);
        vec3 darkened=mix(vec3(.048,.064,.072),base*.52,.47);
        base=mix(darkened,base,bounce);
    }
	ALBEDO = clay ? vec3(.61)*occlusion : base;
	METALLIC = clay ? 0. : .53*metal;
	ROUGHNESS = clamp(.54-.28*metal-.12*leather+.18*knit+.28*(grit-.5),.19,.86);
	AO = occlusion;
	if (yard) {
		float opening = smoothstep(.33,.80,COLOR.r);
		EMISSION = vec3(.36,.067,.026)*opening;
	}
}
