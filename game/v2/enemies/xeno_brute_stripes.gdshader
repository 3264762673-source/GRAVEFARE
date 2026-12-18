shader_type spatial;
// Boss "突击巨兽" red back-armour stripes (docs/design_v2.md §16.4), drawn as a next_pass over
// the V2-BRUTE surface so hit-flash overlays keep working. XenoBrute._apply_armor_look() sets
// back_local (the brute's back in mesh space) and base_offset (metres from the mesh origin to
// the stripe start) once; the pattern itself is in world metres.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;

uniform vec4 stripe_color : source_color = vec4(1.0, 0.08, 0.03, 1.0);
uniform float stripe_period = 0.24;
uniform float stripe_width = 0.32;
uniform float strength = 0.9;
uniform vec3 back_local = vec3(0.0, 0.0, -1.0);
uniform float base_offset = 1.2;
uniform float pulse_hz = 0.8;

varying vec3 v_world;
varying vec3 v_world_normal;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 back = normalize((MODEL_MATRIX * vec4(back_local, 0.0)).xyz);
	vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), back));
	vec3 rel = v_world - NODE_POSITION_WORLD;
	float facing = clamp(dot(normalize(v_world_normal), back) * 1.6 - 0.3, 0.0, 1.0);
	float band = fract((rel.y + dot(rel, side) * 0.35) / stripe_period);
	float stripe = 1.0 - smoothstep(stripe_width - 0.06, stripe_width, band);
	float above = smoothstep(base_offset - 0.12, base_offset, rel.y);
	float pulse = 0.75 + 0.25 * sin(TIME * TAU * pulse_hz);
	float a = facing * stripe * above * strength * pulse;
	ALBEDO = stripe_color.rgb * a;
	ALPHA = 1.0;
}
