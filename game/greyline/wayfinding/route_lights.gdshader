shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform float clock = 0.0;
uniform float gain = 0.0;
uniform vec3 signal_color : source_color = vec3(1.0, 0.79, 0.35);
uniform vec3 branch_color : source_color = vec3(0.48, 0.74, 0.80);
varying vec2 lane;

void vertex() {
	lane = INSTANCE_CUSTOM.xy;
}

void fragment() {
	// Two enamel chevrons. A soft traveling light gives direction without
	// requiring a flashing objective icon in the player's line of fire.
	vec2 p = UV * 2.0 - 1.0;
	float x = abs(p.x);
	float stem = p.y - 0.68 * x;
	float tip = max(abs(stem + 0.51) - 0.126, x - 0.84);
	float tail = max(abs(stem - 0.07) - 0.067, x - 0.53);
	// A single, quieter vane distinguishes a detour even without colour.
	float d = mix(min(tip, tail), tip, lane.y);
	float aa = clamp(fwidth(d), 0.02, 0.16);
	float face = 1.0 - smoothstep(0.0, aa, d);
	float trim = 1.0 - smoothstep(0.065, 0.065 + aa, d);
	float wave = pow(0.5 + 0.5 * cos(6.283185 * (clock * 0.75 - lane.x)), 3.0);
	vec3 enamel = mix(signal_color, branch_color, lane.y);
	ALBEDO = mix(vec3(0.008, 0.018, 0.025), enamel * (0.77 + wave * 0.45), face);
	EMISSION = enamel * face * (0.16 + 0.3 * wave);
	ALPHA = gain * (0.63 * trim + 0.24 * face) * (1.0 - smoothstep(0.75, 1.08, lane.x));
}
