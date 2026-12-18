shader_type spatial;
// FX-03 laser-axe energy blade (WPN-LASERAXE Model/BladeEnergy).
// Cyan-white hot core on faces that look at the camera, magenta rim at grazing angles and
// along the deploy front, flowing pixel energy bands in object space and noise flicker.
// `deploy` 0..1 grows the blade outward from `deploy_origin` (overclock unfold); `boost`
// brightens it during a swing. Writes Z_CLIP_SCALE like the view model's BaseMaterial3D
// copies (ViewModel.z_clip_scale = 0.6) so the blade never sinks into walls or detaches
// from the handle. Set z_clip_scale = 1 for a world (non first-person) copy.
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;

uniform vec4 core_color : source_color = vec4(0.75, 1.0, 1.0, 1.0);
uniform vec4 body_color : source_color = vec4(0.0, 0.85, 1.0, 1.0);
uniform vec4 rim_color : source_color = vec4(1.0, 0.1, 0.8, 1.0);
uniform float energy : hint_range(0.0, 8.0) = 2.6;
uniform float rim_power : hint_range(0.5, 8.0) = 2.2;
uniform float flow_speed : hint_range(-8.0, 8.0) = 2.4;
uniform float flow_scale : hint_range(1.0, 60.0) = 16.0;
uniform float pixel_size : hint_range(0.002, 0.05) = 0.012;
uniform float flicker : hint_range(0.0, 1.0) = 0.18;
uniform float deploy : hint_range(0.0, 1.0) = 1.0;
uniform vec3 deploy_origin = vec3(0.0, 0.78, 0.0);
uniform float deploy_radius : hint_range(0.05, 2.0) = 0.48;
uniform float boost : hint_range(0.0, 3.0) = 0.0;
uniform float z_clip_scale : hint_range(0.05, 1.0) = 0.6;

varying vec3 obj;

float h21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	obj = VERTEX;
	Z_CLIP_SCALE = z_clip_scale;
}

void fragment() {
	vec3 q = floor(obj / pixel_size) * pixel_size;
	float d = length(q - deploy_origin) / deploy_radius;
	float front = deploy * 1.08;
	if (d > front) {
		discard;
	}
	float front_glow = deploy < 0.999 ? smoothstep(front - 0.18, front, d) : 0.0;
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float rim = pow(1.0 - facing, rim_power);
	// Flowing energy bands running from the handle to the edge.
	float flow = fract(d * flow_scale * 0.25 - TIME * flow_speed * 0.5 + h21(floor(q.yz / (pixel_size * 4.0))) * 0.15);
	float band = step(0.82, flow);
	float spark = step(0.985, h21(floor(q.yz / pixel_size) + floor(TIME * 18.0)));
	float flick = 1.0 - flicker * step(0.7, h21(vec2(floor(TIME * 24.0), 3.0)));
	vec3 col = mix(body_color.rgb, core_color.rgb, smoothstep(0.35, 0.9, facing));
	col = mix(col, rim_color.rgb, clamp(rim * 1.4 + front_glow, 0.0, 1.0));
	col += core_color.rgb * band * 0.6 + vec3(1.0) * spark;
	// Outer edge of the blade (far from the handle) gets a magenta lip.
	col = mix(col, rim_color.rgb, smoothstep(0.86, 1.0, d) * 0.7);
	ALBEDO = col * energy * flick * (1.0 + boost);
}
