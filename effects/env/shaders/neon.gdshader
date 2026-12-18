shader_type spatial;
// FX-03 neon tube / light panel. Unshaded emissive (does not light the room; level lights do).
// Slow breathing, rare flicker drop-outs and an optional flow pulse along UV.x.
// Each instance gets its own phase from its world position.
render_mode unshaded, cull_back, depth_draw_opaque, shadows_disabled;

#include "res://effects/env/shaders/env_common.gdshaderinc"

uniform vec4 color : source_color = vec4(0.0, 0.9, 1.0, 1.0);
// Brightness multiplier; values above ~1 feed the level's glow.
uniform float energy : hint_range(0.0, 8.0) = 2.4;
// Whitening of faces that point at the camera (hot tube core).
uniform float core_white : hint_range(0.0, 1.0) = 0.45;
uniform float breathe_speed : hint_range(0.0, 4.0) = 0.35;
uniform float breathe_amount : hint_range(0.0, 1.0) = 0.18;
// Expected flicker bursts per second (0 = never).
uniform float flicker_rate : hint_range(0.0, 1.5) = 0.06;
// Brightness left during a flicker drop-out.
uniform float flicker_floor : hint_range(0.0, 1.0) = 0.15;
// 0 = stable, 1 = constantly stuttering (broken lamp).
uniform float fault : hint_range(0.0, 1.0) = 0.0;
uniform float flow_amount : hint_range(0.0, 1.0) = 0.0;
uniform float flow_speed : hint_range(-4.0, 4.0) = 0.6;
uniform float flow_scale : hint_range(0.1, 16.0) = 3.0;

float flicker(float t, float phase) {
	// Time is cut into 1/20 s slots; a burst covers one 2/3 s window.
	float slot = floor(t * 20.0);
	float burst = floor(t * 1.5 + phase * 13.0);
	float burst_on = step(1.0 - flicker_rate / 1.5, env_hash11(burst * 7.13 + phase * 91.0));
	float stutter = step(0.45, env_hash11(slot * 3.71 + phase * 17.0));
	float drop = burst_on * stutter;
	float fault_drop = step(1.0 - fault * 0.6, env_hash11(slot * 1.93 + phase * 29.0));
	float level = 1.0 - max(drop, fault_drop) * (1.0 - flicker_floor);
	// A faulty lamp also hums between dim and full.
	level *= 1.0 - fault * 0.25 * (0.5 + 0.5 * sin(t * 47.0 + phase * 6.28));
	return level;
}

void fragment() {
	float phase = env_instance_phase(NODE_POSITION_WORLD);
	float t = TIME + phase * 37.0;
	float breathe = 1.0 - breathe_amount * (0.5 + 0.5 * sin(t * breathe_speed * 6.2832));
	float level = breathe * flicker(TIME, phase);
	float pulse = 0.0;
	if (flow_amount > 0.0) {
		float f = fract(UV.x * flow_scale - TIME * flow_speed);
		pulse = smoothstep(0.75, 1.0, f) * flow_amount;
	}
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	vec3 hot = mix(color.rgb, vec3(1.0), core_white * facing * facing);
	ALBEDO = hot * energy * (level + pulse);
}
