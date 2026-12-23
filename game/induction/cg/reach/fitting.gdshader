shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Metric castings use UV2 for material ID and contact exposure. The
// fitted ribbon reuses the same rounded cross section along its guides.
uniform sampler2D iron : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D salt : repeat_enable, filter_linear_mipmap;
uniform bool neutral = true;
uniform float compression = 0.0;
uniform bool ribbon = false;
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
		vec3 up = normalize(cross(vec3(0., 0., 1.), dir));
		mat3 frame = mat3(dir, up, cross(dir, up));
		VERTEX = centre + frame * vec3(0., VERTEX.yz);
		NORMAL = frame * NORMAL;
	}
}

void fragment() {
	float layer = round(UV2.x);
	float grey = layer < 0.5 ? 0.31 : layer < 1.5 ? 0.5 : layer < 2.5 ? 0.14 :
			layer < 3.5 ? 0.27 : layer < 4.5 ? 0.64 : 0.18;
	ALBEDO = vec3(grey);
	ROUGHNESS = 0.73;
}
