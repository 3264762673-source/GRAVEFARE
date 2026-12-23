shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/scale.gdshaderinc"

uniform sampler2D surface_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform int finish : hint_enum("Iron", "Copper", "Red", "Cast", "Signal", "Vault") = 0;

// UV.x and UV.y are factory finish and occlusion data on the original
// Greyline castings. The exit gantry uses the gallery's four inlay codes.
const vec4 COATS[11] = {
	vec4(.047,.054,.065,.16), vec4(.175,.190,.209,.67), vec4(.069,.208,.205,.45),
	vec4(.456,.240,.136,.71), vec4(.496,.525,.570,.73), vec4(.750,.490,.252,.81),
	vec4(.265,.413,.390,.38), vec4(.047,.137,.177,.64), vec4(.247,.093,.079,.43),
	vec4(.235,.126,.087,.12), vec4(.76,.60,.38,.19)
};
varying vec3 p;
varying vec3 axis;
varying vec4 coat;
varying float cavity;
varying float rim;
varying float signal_mask;

void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	axis = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	coat = vec4(.112,.146,.17,.62);
	cavity = 1.;
	rim = 0.;
	signal_mask = 0.;
	if (finish == 1) {
		coat = vec4(.255,.135,.084,.63);
	} else if (finish == 2) {
		coat = vec4(.242,.058,.049,.30);
	} else if (finish == 3) {
		coat = COATS[clamp(int(UV.x+.5),0,10)];
		cavity = clamp(UV.y,0.,1.);
		rim = clamp((UV.y-1.)*5.,0.,1.);
	} else if (finish == 4) {
		coat = vec4(.029,.037,.042,.64);
		if (UV.x>.2) coat.rgb = vec3(.52,.206,.059);
		if (UV.x>.4) coat.rgb = vec3(.95,.61,.25);
		signal_mask = step(.6,UV.x);
	} else if (finish == 5) {
		coat = vec4(.155,.167,.169,.55);
	}
}

void fragment() {
	vec3 n = abs(normalize(axis));
	// Select the plane per fragment, so a cylinder never interpolates
	// projections from two unrelated axes through the same triangle.
	vec2 field = n.y > max(n.x,n.z) ? p.xz : vec2(n.x>n.z?p.z:p.x,p.y);
	vec2 map = field * vec2(1.,-1.);
	vec2 plane = field + vec2(.17 * p.x,.13 * p.z);
	vec4 age = weather_at(plane);
	vec4 scour = texture(scale_map,plane*.96);
	vec4 drips = texture(scale_map,plane*vec2(.85,.125));
	vec3 tooth = texture(surface_texture,map).rgb;
	float grooves = texture(grain,map).r;
	float wash = p.y-1.14+.17*(age.w-.5)+.053*(scour.a-.5);
	float sediment = 1.-smoothstep(-.26,.03,wash);
	float salt = (1.-smoothstep(.02,.105,abs(wash)))*scour.g;
	float runoff = smoothstep(.46,.73,.7*drips.g+.3*age.y);
	float attack = .34*age.x+.33*scour.r+.18*runoff+.15*scour.a;
	attack += .13*sediment+.12*(1.-cavity)+.19*age.z;
	float peel = smoothstep(.51,.67,attack+.10*rim);
	float rust = smoothstep(.59,.76,attack+.14*(grooves-.46));
	float bright = smoothstep(.54,.75,.33*scour.a+.42*age.w+.25*scour.g+.23*rim);
	float scab = smoothstep(.32,.56,age.z);
	vec3 face = coat.rgb * (.57+3.1*tooth+.30*scour.a);
	// Copper salts, ferric patches and dry mineral bloom have different
	// colour, specular response and relief; fresh breaks show bare steel.
	vec3 oxide = mix(vec3(.091,.035,.016),vec3(.398,.124,.041),scour.g);
	if (finish == 1) oxide = mix(oxide,vec3(.078,.253,.214),smoothstep(.34,.69,drips.r));
	vec3 bare = mix(vec3(.14,.159,.163),vec3(.53,.55,.51),bright);
	face = mix(face,bare,peel*.83);
	face = mix(face,oxide,rust*.94);
	face = mix(face,vec3(.36,.334,.239),salt*.78);
	face *= (.79+.32*scour.a)*(1.-.32*sediment-.31*scab);
	float metal = mix(coat.a,.76,peel)*(1.-.88*rust);
	float rough = clamp(.405+.27*grooves-.13*bright+.33*rust+.10*scab,.34,.94);
	// Keep the silhouette of the chip, not a field of moving highlights.
	vec3 relief = pitted(VERTEX,NORMAL,.001*grooves+.002*rust-.003*peel+.0004*scour.a);
	vec2 scratch = texture(normal_map,map).xy*2.-1.;
	float detail = 1.-smoothstep(.006,.038,length(fwidth(field)));
	vec3 cut = .14*(TANGENT*scratch.x+BINORMAL*scratch.y);
	NORMAL = normalize(NORMAL + (1.-signal_mask) * (cut + (.11+.17*detail)*(relief-NORMAL)));
	vec3 bounce = vec3(.116,.164,.213)*face*cavity;
	if (finish == 4) {
		bounce = face * (.10 + .07*step(.4,UV.x));
	}
	// The electrical strip is not part of the metal finish.
	vec3 amber = vec3(1.,.5705,.1065);
	ALBEDO = mix(face*cavity,amber*.46,signal_mask);
	METALLIC = mix(metal,.08,signal_mask);
	ROUGHNESS = mix(rough,.32,signal_mask);
	EMISSION = mix(bounce,amber*1.36,signal_mask);
}
