shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/scale.gdshaderinc"

// Unsubdivided loading plates use metre dimensions in their local frame.
// Keep the wear tracks parallel as the surface pitches and reverses.
uniform sampler2D forge : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool landing = false;
uniform bool departure = false;
varying vec2 plate;
varying vec2 half_size;
varying vec2 sample_at;
varying vec3 sky;
varying float upward;

void vertex() {
	vec3 p = VERTEX;
	upward = NORMAL.y;
	plate = p.xz;
	half_size = abs(plate);
	vec2 projection = abs(NORMAL.y) > .6 ? p.xz : (abs(NORMAL.x) > .5 ? p.zy : p.xy);
	sample_at = projection + MODEL_MATRIX[3].xz;
	vec3 n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	sky = mix(vec3(.132,.143,.144), vec3(.254,.338,.393), max(0.,n.y));
}

// The band is measured along the normal of a groove. Fade the relief
// before it aliases into moving bars during a sprint.
float groove(float d, float width, float aa) {
	return (1. - smoothstep(width, width + max(.001, aa), d))
			* (1. - smoothstep(width*1.4, width*7.0, aa));
}

void fragment() {
	vec4 wear = weather_at(sample_at);
	vec3 forge_grain = texture(forge, sample_at * vec2(.49,.401)).rgb;
	vec2 delta = max(fwidth(plate), vec2(.001));
	float grit = .46*wear.x + .29*wear.w + .25*forge_grain.r;
	float oxide = smoothstep(.27,.59,grit + .18*(wear.y-.43));
	vec3 blue = departure ? vec3(.284,.231,.176) : vec3(.162,.241,.251);
	vec3 paint = mix(blue, vec3(.408,.179,.091), oxide * .83);
	float bright = 0.;
	float relief = 0.;
	float tar = 0.;
	float skin = 0.;
	if (upward > .6) {
		vec2 uv = plate;
		vec2 edge = half_size - abs(uv);
		float width = landing ? 1.25 : max(.6,half_size.x-.225);
		float bay = landing ? 1.822 : .897;
		vec2 gaps = abs(fract((uv+half_size)/vec2(width,bay)+.5)-.5)*vec2(width,bay);
		gaps.x = landing ? gaps.x : abs(uv.x);
		float joint = max(groove(gaps.x,.007,delta.x),groove(gaps.y,.009,delta.y));
		float lip = max(groove(gaps.x,.019,delta.x),groove(gaps.y,.019,delta.y));
		// Four staggered diamonds per rolled cell. Alternate the direction
		// of the raised lozenges and soften their tips at the tread lanes.
		vec2 cell = uv*vec2(12.5,12.5);
		vec2 f = fract(cell) - .5;
		float turn = mod(floor(cell.x)+floor(cell.y),2.)*2.-1.;
		float rhombus = abs(f.x + turn*f.y) + .27*abs(f.y - turn*f.x);
		float aa = (delta.x+delta.y)*12.5;
		float knurl = (1.-smoothstep(.159,.236+.21*aa,rhombus))*(1.-smoothstep(.24,.82,aa));
		float lateral = abs(uv.x);
		float track = abs(lateral - (landing ? 1.151 : .49*half_size.x));
		float roll = 1.-smoothstep(.068,.276,track + .18*(wear.w-.5));
		float border = min(edge.x,edge.y);
		float channel = 1.-smoothstep(.137,.151+delta.x,edge.x);
		float rim = groove(abs(border-.037),.016,max(delta.x,delta.y));
		float yard = (1.-smoothstep(.18,.197+delta.x,edge.x))*(1.-smoothstep(.0,.34,wear.z));
		float along = uv.y*2.31 + edge.x*2.16*sign(uv.x);
		float hazard = smoothstep(.425,.51,fract(along))*(1.-smoothstep(.89,1.,fract(along)));
		hazard = mix(hazard,.46,smoothstep(.12,.56,delta.y*2.31+delta.x*2.16));
		vec3 yellow = departure ? vec3(.64,.396,.149) : vec3(.84,.525,.138);
		float fleck = smoothstep(.28,.46,wear.x + .45*wear.w - .27*oxide);
		paint *= .82 + .16*wear.y + .24*knurl;
		paint = mix(paint, vec3(.132,.129,.124), roll*.56);
		paint = mix(paint, mix(vec3(.068,.073,.073),yellow,hazard),yard*fleck);
		float catch = groove(abs(edge.x-.205),.01,delta.x);
		float lug = length(vec2(edge.x-.081,abs(fract(uv.y/.46+.5)-.5)*.46));
		float rivets = groove(lug,.018,max(delta.x,delta.y));
		float tread = abs(fract(uv.y/.243+.5)-.5)*.243;
		float bar = landing ? 0. : groove(tread,.013,delta.y)*(1.-yard);
		bright = clamp(.52*rim+.74*rivets+.47*catch+.56*bar+.48*(lip-joint)+.29*roll*knurl,0.,1.);
		tar = max(joint, groove(abs(edge.x-.153),.007,delta.x));
		relief = .005 * knurl * (1.-channel) + .016*bar - .012*tar + .009*rivets;
		skin = (1.-roll*.55)*(1.-knurl)*(1.-tar) * smoothstep(.51,.84,wear.y+.16*wear.w);
	}
	paint = mix(paint,vec3(.474,.498,.45),bright*(1.-.54*oxide));
	paint *= (.49+.55*wear.w+.61*forge_grain.r)*(1.-.74*tar)*(1.-.39*skin);
	NORMAL = pitted(VERTEX,NORMAL,relief+.004*(grit-.42*wear.z));
	float fresnel = 1.-clamp(dot(NORMAL,VIEW),0.,1.);
	ALBEDO = paint;
	METALLIC = clamp(.65-.52*oxide+.31*bright, .09,.92);
	ROUGHNESS = clamp(.53+.31*oxide-.28*bright-.36*skin-.16*wear.w,.195,.96);
	vec3 reflection = departure ? vec3(.49,.245,.107) : vec3(.11,.229,.308);
	EMISSION = paint * sky + reflection*fresnel*fresnel*(.09+.51*skin+.32*bright);
}
