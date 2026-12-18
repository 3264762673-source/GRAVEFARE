shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;

uniform sampler2D vortices : filter_linear_mipmap, repeat_enable;
uniform bool upper = true;
uniform vec3 flow = vec3(0.0, 0.0, 0.87); // shot seconds, water fill, opacity
varying vec2 field;
varying vec3 plume;

void vertex() {
	float s = UV.x;
	float v = 1.0 - 2.0 * UV.y;
	bool inner = INSTANCE_ID == 1;
	float clock = flow.x + (inner ? 1.81 : 0.0) + (upper ? 0.0 : 7.31);
	float pulse = sin(clock * 4.3) * 0.08 + sin(clock * 7.15) * 0.045;
	float surge = 4.0 * flow.y * (1.0 - flow.y);
	float span = (upper ? 1.34 : 1.19) + pulse + surge * 0.29;
	// A narrow stream rolls up as it loses momentum. Let the bottom jet
	// dip under the sight glass, then rise into the backlight.
	float bend = (upper ? 0.4 : 0.57) * s * s + (upper ? 0.095 : -0.29) * s;
	float roll = sin(s * 10.0 - clock * 6.2) + 0.44 * cos(s * 23.0 - clock * 12.0);
	float lift = bend + s * (0.069 * roll + flow.y * 0.28);
	float width = 0.031 + s * (0.43 + pulse + 0.10 * surge) + s * s * 0.17;
	if (inner) {
		// The inboard jets slip behind the handwheel and below the sight
		// tube. Let the steel occlude the vapour through the spokes.
		span *= 0.59;
		lift = 0.024 * roll * s + (upper ? 0.16 : -0.47) * s + 0.1 * s * s;
		width *= 0.51;
	}
	VERTEX = vec3(s * span, lift + width * v, inner ? -0.082 * s : -s * (0.24 + s * 0.15));
	field = vec2(s * (0.98 + 0.45 * s) - clock * 0.86, v * (0.06 + s * 0.46) + clock * 0.019);
	plume = vec3(s, v, inner ? 0.73 : 1.0);
}

void fragment() {
	float curl = texture(vortices, field).r - 0.5;
	float fine = texture(vortices, field.yx * 2.31 + vec2(curl * 0.45, flow.x * 0.53)).r - 0.5;
	float s = plume.x;
	float v = plume.y;
	float eddy = curl * 1.47 + fine * 0.7;
	float edge = abs(v + eddy * 0.39);
	float density = 1.0 - smoothstep(0.05, 0.97, edge - eddy * 0.49);
	float core = (1.0 - smoothstep(0.0, 0.48, edge)) * (1.0 - smoothstep(0.01, 0.38, s));
	// Once the handwheel closes, the leading edge keeps travelling. The
	// seam clears before the last cloud lifts off the hot pipe.
	float front = smoothstep(0.35, 1.0, flow.y);
	float tail = smoothstep(-0.135, 0.025, s - 1.14 * front);
	float body = density * clamp(0.53 + eddy * 1.36 - 0.24 * s, 0.04, 1.0);
	float fade = 1.0 - smoothstep(0.31, 1.0, s);
	vec3 light = mix(vec3(1.0, 0.71, 0.45), vec3(0.78, 0.92, 1.0), 0.6 + 0.4 * v);
	vec3 color = mix(light * (0.96 + 0.45 * fine), vec3(0.92, 0.97, 1.0), core);
	ALBEDO = OUTPUT_IS_SRGB ? color : pow(color, vec3(2.2));
	ALPHA = min(1.0, body + core * 0.55) * fade * tail * flow.z * plume.z;
}
