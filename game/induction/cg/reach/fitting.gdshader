shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Metric castings use UV2 for material ID and contact exposure. The
// fitted ribbon reuses the same rounded cross section along its guides.
uniform sampler2D iron : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D salt : repeat_enable, filter_linear_mipmap;
uniform bool neutral = false;
uniform float compression = 0.0;
uniform bool ribbon = false;
uniform bool shoulder = false;
uniform float grip = 0.0;
uniform vec3 fold = vec3(0.101, 0.059, 0.0);
uniform vec3 bend = vec3(0.018, 0., 0.);
uniform vec3 turn = vec3(0.036, 0., 0.);
uniform vec3 socket = vec3(0.054, 0., 0.);
varying vec3 local;

void vertex() {
	local = VERTEX;
	if (ribbon) {
		float t = clamp(VERTEX.x, 0.0, 1.0);
		float s = 1.0 - t;
		vec3 centre = 3. * (s*s*t*bend + s*t*t*turn) + t*t*t*socket;
		vec3 dir = normalize(s*s*bend + 2.*s*t*(turn-bend) + t*t*(socket-turn));
		float roll = 0.0;
		float padding = 0.42 * smoothstep(0.54, 0.86, t);
		if (shoulder) {
			// Rigid through the double keeper, padded on the chest side.
			float u = max(0., (t - 0.25) / 0.75);
			float v = 1. - u;
			vec3 p = vec3(0.043, 0., 0.);
			centre = t < 0.25 ? p * (4. * t) :
					v*v*v*p + 3.*(v*v*u*bend + v*u*u*turn) + u*u*u*socket;
			dir = normalize(v*v*(bend-p) + 2.*u*v*(turn-bend) + u*u*(socket-turn));
			padding = 0.78 * smoothstep(0.25, 0.43, t);
			roll = 0.48 * padding;
		} else if (grip > 0.0) {
			// The centre span of the ribbon is held flat and on edge.
			// Bend out of the guide, between the finger pads, then down.
			float u = t * 4.;
			vec3 a = vec3(0.);
			vec3 b = vec3(0.027, 0., 0.);
			vec3 d = fold - vec3(0.03, 0., 0.);
			vec3 c = d - vec3(0.019, 0., 0.);
			if (t > 0.25 && t < 0.5) {
				u -= 1.;
				a = d;
				b = a + vec3(0.020, 0., 0.);
				c = b + vec3(0.020, 0., 0.);
				d = c + vec3(0.020, 0., 0.);
			} else if (t >= 0.5) {
				u = (t - 0.5) * 2.;
				a = fold + vec3(0.03, 0., 0.);
				b = a + vec3(0.084, 0., 0.);
				c = mix(b, socket, 0.75);
				d = socket;
			}
			float v = 1. - u;
			vec3 held = v*v*v*a + 3.*(v*v*u*b + v*u*u*c) + u*u*u*d;
			vec3 tangent = normalize(v*v*(b-a) + 2.*u*v*(c-b) + u*u*(d-c));
			centre = mix(centre, held, grip);
			dir = normalize(mix(dir, tangent, grip));
			roll = 1.570796 * grip * smoothstep(0., 0.25, t) * (1. - smoothstep(0.5, 1., t));
		}
		vec3 up = normalize(cross(vec3(0., 0., 1.), dir));
		up = up * cos(roll) + cross(dir, up) * sin(roll);
		mat3 frame = mat3(dir, up, cross(dir, up));
		VERTEX = centre + frame * vec3(0., VERTEX.y * (1. + padding * 1.85), VERTEX.z * (1. + padding));
		NORMAL = frame * NORMAL;
	}
}

void fragment() {
	float layer = round(UV2.x);
	// Material IDs are authored per face. Both the rolled edges and the
	// torn enamel expose metal with a different colour and roughness.
	vec2 uv = ribbon ? vec2(local.x * 0.325, local.z) : UV;
	float grain = texture(salt, uv * vec2(42., 26.)).r;
	float mottling = texture(salt, uv * vec2(14., 21.) + 0.17).r;
	float scuff = texture(iron, uv * 4.38).r;
	float exposed = smoothstep(0.53, 0.8, grain * 0.57 + mottling * 0.31 +
			UV2.y * 0.30 + 0.24 * scuff - 0.09);
	float stain = smoothstep(0.23, 0.76, mottling);
	vec3 colour = mix(vec3(0.106, 0.179, 0.176), vec3(0.22, 0.285, 0.274), scuff);
	float metal = 0.19;
	float rough = 0.51;
	float relief = 0.11;
	if (layer < 0.5) {
		colour = mix(colour, vec3(0.49, 0.442, 0.389), exposed);
		metal = mix(metal, 0.82, exposed);
		rough = mix(rough, 0.35, exposed);
	} else if (layer < 1.5) {
		colour = mix(vec3(0.435, 0.274, 0.164), vec3(0.71, 0.541, 0.332), exposed);
		metal = 0.74;
		rough = 0.49 - 0.18 * exposed;
	} else if (layer < 2.5) {
		colour = vec3(0.095, 0.091, 0.082);
		metal = 0.;
		rough = 0.81;
	} else if (layer < 3.5) {
		colour = mix(vec3(0.177, 0.176, 0.16), vec3(0.43, 0.392, 0.344), exposed);
		metal = 0.63;
	} else if (layer < 4.5) {
		vec2 cap = abs(local.xz);
		float thumb = 1. - smoothstep(0.26, 1., length(cap * vec2(52., 74.)));
		float rib = smoothstep(0.17, 0.67, cos(uv.x * 1730.)) * (1. - smoothstep(0.008, 0.010, cap.y));
		rib *= 1. - smoothstep(0.00051, 0.002, fwidth(uv.x));
		colour = mix(vec3(0.516, 0.205, 0.094), vec3(0.33, 0.145, 0.093), exposed);
		colour *= 1. - 0.14 * rib - thumb * compression * 0.60;
		metal = 0.08;
		rough = 0.56 - 0.16 * thumb + 0.09 * rib;
	} else {
		float edge = smoothstep(0.010, 0.013, abs(local.z));
		float weave = cos(3600. * uv.x + sin(4700. * uv.y)) * sin(5100. * uv.y);
		weave *= 1. - smoothstep(0.00027, 0.00092, max(fwidth(uv.x), fwidth(uv.y)));
		float stitch = abs(abs(local.z) - 0.0104);
		float seam = 1. - smoothstep(0.00038, 0.00104, stitch);
		seam *= smoothstep(-0.43, 0.25, sin(890. * uv.x));
		float binding = 1. - smoothstep(0.00024, 0.00075, abs(abs(local.z) - 0.008));
		colour = mix(vec3(0.238, 0.211, 0.151), vec3(0.118, 0.107, 0.085), edge);
		colour += vec3(0.034 * weave + 0.146 * seam - 0.062 * binding);
		colour *= 1. - 0.45 * smoothstep(0.001, 0.0017, 0.002 - abs(local.y));
		metal = 0.;
		rough = 0.83 - weave * 0.061;
		relief = 0.17;
	}
	colour *= 0.88 + grain * 0.27 + 0.09 * scuff;
	colour = mix(colour, vec3(0.171, 0.117, 0.092), 0.19 * stain);
	rough = clamp(rough + 0.018 - 0.15 * stain, 0.24, 0.91);
	vec2 eroded = vec2(dFdx(grain), dFdy(grain));
	if (neutral) {
		float grey = layer < 0.5 ? 0.25 : layer < 1.5 ? 0.37 : layer < 2.5 ? 0.11 :
				layer < 3.5 ? 0.2 : layer < 4.5 ? 0.42 : 0.16;
		colour = vec3(grey);
		rough = 0.73;
		metal = 0.;
		relief = 0.;
	}
	ALBEDO = OUTPUT_IS_SRGB ? colour : pow(colour, vec3(2.2));
	ROUGHNESS = rough;
	METALLIC = metal;
	NORMAL = normalize(NORMAL + vec3(-eroded.x, eroded.y, 0.) * relief);
}
