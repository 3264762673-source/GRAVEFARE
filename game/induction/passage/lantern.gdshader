shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Passage variant of pier_lantern. Only the unlit casing picks up corrosion.
#include "res://assets/client/greyline/breakage/age.gdshaderinc"

// The same cage is round at a bridge pier and compressed across the
// narrow passenger walk. Store both the shell and the eye in lamp space.
uniform sampler2D tooth : filter_linear_mipmap, repeat_enable;
uniform sampler2D knurl : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float lamp_gain : hint_range(.35, 1.6) = 1.;
uniform float bounce_gain : hint_range(.0, 1.6) = 1.;

varying vec3 p;
varying vec3 ray_to_eye;
varying vec2 grain;

void vertex() {
	p = VERTEX;
	mat3 frame = mat3(MODEL_MATRIX);
	vec3 axes = vec3(dot(frame[0], frame[0]), dot(frame[1], frame[1]), dot(frame[2], frame[2]));
	vec3 eye = (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz) * frame / max(axes, vec3(.0001));
	ray_to_eye = eye - p;
	grain = vec2(p.x + .61 * p.z, p.y + .46 * p.x - .26 * p.z) * 1.23;
}

// Short incandescent tube behind the curved glass. Find the closest
// point between the view ray and the capped luminous axis.
float filament(vec3 v) {
	float travel = dot(p.xz, v.xz) / max(.001, dot(v.xz, v.xz));
	float y = clamp(p.y - travel * v.y, .497, .705);
	vec3 d = p - vec3(0., y, 0.);
	return length(d - v * max(0., dot(d, v)));
}

void fragment() {
	float dirt = texture(tooth, grain).g;
	vec2 scratches = texture(knurl, grain * 1.52).xy * 2. - 1.;
	vec3 reflection = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
	float facing = clamp(dot(NORMAL, VIEW), 0., 1.);
	float slope = clamp(length(fwidth(p)) * 3.3, .0, 1.);
	float soft = min(.28, length(fwidth(reflection)) * .55);
	float door = abs(reflection.x * .858 + reflection.z * .514 - .09);
	float streak = (1. - smoothstep(.012, .044 + soft, door)) * (1. - slope);
	float arch = (1. - smoothstep(.017, .086 + soft, abs(reflection.y - .47)));
	vec3 glint = vec3(.63,.81,1.) * streak * smoothstep(-.52,.36,reflection.y);
	glint += vec3(.37,.44,.52) * arch * (1. - slope);
	if (UV.x > 10.5) {
		float d = filament(normalize(ray_to_eye));
		float wick = 1. - smoothstep(.018, .071 + slope * .045, d);
		float spread = 1. - smoothstep(.027, .23, d);
		float rim = 1. - smoothstep(.0, .74, facing);
		float collar = smoothstep(.403, .475, p.y) * (1. - smoothstep(.79, .856, p.y));
		vec3 amber = mix(vec3(.52,.12,.012), vec3(1.22,.515,.085), spread);
		vec3 core = amber + wick * vec3(.95,1.03,.88);
		core *= (.73 + .27 * collar) * (.917 + .155 * dirt);
		ALBEDO = vec3(.125,.041,.009) * (.61 + .39 * collar);
		EMISSION = core * lamp_gain + glint * .92 + rim * rim * vec3(.21,.21,.18);
		ROUGHNESS = .16 + .11 * slope;
		METALLIC = .075;
	} else {
		float edge = clamp((UV.y - 1.) * 6., .0, 1.);
		float ao = clamp(UV.y, .0, 1.);
		vec3 finish = UV.x > 2.5 ? vec3(.495,.258,.111) : vec3(.138,.162,.191);
		if (UV.x > 1.5 && UV.x < 2.5) finish = vec3(.065,.212,.195);
		vec3 enamel = mix(finish, vec3(.61,.47,.32), edge * .29);
		enamel *= (.78 + .43 * dirt) * (.46 + .54 * ao);
		float ring = length(vec2(length(p.xz) - .206, max(0., max(.439 - p.y, p.y - .76))));
		float bounce = 1. - smoothstep(.024, .25, ring);
		vec4 ore = weather_at(grain*3.2 + vec2(3.3,.23));
		float scales = smoothstep(.41,.69,ore.x*.48 + ore.w*.39 + ore.y*.13 + .18*edge);
		enamel = mix(enamel, vec3(.31,.117,.054)*(.42+ore.a), scales*.78);
		vec3 sky = enamel * vec3(.305,.37,.46) + vec3(.027,.03,.036);
		vec3 warm = vec3(.151,.057,.009) * (.65 + .35 * dirt) * bounce;
		NORMAL = normalize(NORMAL + .095 * (TANGENT * scratches.x + BINORMAL * scratches.y));
		ALBEDO = enamel;
		EMISSION = (sky + warm) * bounce_gain + glint * .24 + edge * vec3(.08,.044,.011);
		ROUGHNESS = clamp(.395 + .15 * dirt - .126 * edge + .2 * slope, .22,.64);
		METALLIC = .70 - .49*scales;
		ROUGHNESS = mix(ROUGHNESS, .81, scales);
	}
}
