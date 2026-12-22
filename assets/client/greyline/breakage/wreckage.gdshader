shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://game/greyline/paving/scale.gdshaderinc"

uniform sampler2D scale_map : filter_linear_mipmap, repeat_enable;

varying vec2 plane;
varying vec4 pigment;
varying vec3 skylight;
varying float kind;

// Finish code and cavity light travel with the mesh. Large corrosion follows
// gravity, chips are evaluated on each projected face in metres.
void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	vec3 side = abs(n);
	plane = side.y > max(side.x, side.z) ? p.xz : vec2(side.x > side.z ? p.z : p.x, p.y);
	kind = UV.x;
	pigment = vec4(.085,.077,.069,0.);
	if (kind == 1.) pigment = vec4(.31,.34,.36,.79);
	if (kind == 2.) pigment = vec4(.43,.206,.119,.47);
	if (kind == 3.) pigment = vec4(.23,.39,.363,.32);
	if (kind == 4.) pigment = vec4(.91,.55,.145,.23);
	if (kind == 5.) pigment = vec4(.69,.674,.536,.23);
	if (kind == 6.) pigment = vec4(.151,.245,.264,.05);
	if (kind == 7.) pigment = vec4(.81,.85,.72,0.);
	if (kind == 8.) pigment = vec4(.496,.31,.163,0.);
	if (kind == 9.) pigment = vec4(.61,.53,.39,0.);
	if (kind == 10.) pigment = vec4(.49,.244,.16,0.);
	if (kind == 11.) pigment = vec4(.41,.411,.38,0.);
	if (kind == 12.) pigment = vec4(.62,.528,.37,0.);
	if (kind == 13.) pigment = vec4(.125,.112,.104,.04);
	if (kind == 14.) pigment = vec4(.62,.607,.532,.78);
	if (kind == 15.) pigment = vec4(.60,.34,.17,.64);
	if (kind == 16.) pigment = vec4(.89,.451,.085,.36);
	if (kind == 17.) pigment = vec4(.132,.138,.152,.025);
	if (kind == 18.) pigment = vec4(.97,.627,.29,.02);
	if (kind == 19.) pigment = vec4(.738,.688,.541,.205);
	float top = max(0., dot(n, vec3(-.335,.86,.385)));
	skylight = mix(vec3(.157,.146,.136), vec3(.37,.465,.52), top);
}

void fragment() {
	vec4 grain = texture(scale_map, plane * .417);
	vec4 cloud = texture(scale_map, plane.yx * .124);
	float tooth = .63 * grain.r + .23 * grain.a + .14 * cloud.r;
	float weather = smoothstep(.41,.62, tooth + .36*(grain.g-.5));
	float metal = pigment.a;
	float corrosion = weather * smoothstep(.05,.27,metal);
	float scratch = smoothstep(.67,.81,tooth) * step(.15,metal);
	vec3 paint = pigment.rgb;
	if (kind > 3.5 && kind < 4.5) {
		// Surviving strips of the service warning paint.
		float line = plane.x * 2.26 - plane.y * 1.55;
		float band = smoothstep(.41,.53,fract(line)) * (1.0 - smoothstep(.91,1.,fract(line)));
		paint *= mix(1.0 - .81 * band,.61,smoothstep(.18,.68,fwidth(line)));
	}
	if (kind > 7.5 && kind < 8.5) {
		paint *= .65 + .63 * texture(scale_map, plane.yx * vec2(1.65,.22)).g;
	}
	if (kind > 11.5 && kind < 12.5) {
		float lines = abs(fract(plane.y * 55.) - .5);
		paint *= 1.0 - .48 * (1.0-smoothstep(.14,.22,lines)) * smoothstep(.31,.65,grain.r)
			* (1.0-smoothstep(.13,.63,fwidth(plane.y)*55.));
	}
	paint = mix(paint, vec3(.416,.169,.071), corrosion*.87);
	paint = mix(paint, vec3(.52,.493,.434), scratch*.78);
	float dirt = clamp(.62 + .65*tooth + .49*(cloud.r-.5) - .23*grain.b, .23, 1.28);
	vec3 body = paint * UV.y * dirt;
	float fresnel = 1.0 - max(0.0, dot(NORMAL, VIEW));
	NORMAL = pitted(VERTEX, NORMAL, .004 * (tooth - .39 * weather - .47 * grain.b));
	ALBEDO = body;
	METALLIC = mix(metal * (1. - .88 * corrosion), .83, scratch);
	ROUGHNESS = clamp(.89 - metal*.61 + .32*corrosion - .21*scratch + .18*(grain.a-.5), .27, .99);
	EMISSION = body * skylight + vec3(.12,.149,.187) * fresnel*fresnel * METALLIC;
	if (kind > 5.5 && kind < 6.5) {
		ROUGHNESS = .25 + weather*.3;
		EMISSION += vec3(.079,.159,.197) * (1. - .6 * weather) * (.53 + fresnel);
	}
	if (kind > 6.5 && kind < 7.5) {
		EMISSION = vec3(.77,.866,.76) * (1.18 - .73 * weather);
	}
	if (kind > 17.5 && kind < 18.5) {
		EMISSION = vec3(.96,.483,.143) * (.61 + .54 * tooth);
	}
}
