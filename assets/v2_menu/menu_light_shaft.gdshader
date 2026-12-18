shader_type spatial;
// D40-MENUFIX: cold light shaft from the menu chapel's stained glass. The Compatibility renderer
// has no volumetric fog or FogVolume, so the volume is a few additive cards. Each card fades out
// when seen edge-on (no flat slab) and toward its ends, with slow drifting dust in it.
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 shaft_color : source_color = vec4(0.45, 0.62, 1.0, 1.0);
uniform float strength = 0.18;
// Fade with view angle: 0 when the card is edge-on, full at `face_full` (cosine of the angle).
uniform float face_full = 0.55;
// UV.y 0 = at the window, 1 = far end; brightest near the window.
uniform float near_fade = 0.08;
uniform float far_fade = 0.75;
uniform float edge_soft = 0.3;
uniform float dust_scale = 7.0;
uniform float dust_speed = 0.04;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	float facing = abs(dot(NORMAL, VIEW));
	float view_k = smoothstep(0.08, face_full, facing);
	float along = smoothstep(0.0, near_fade, UV.y) * (1.0 - smoothstep(far_fade, 1.0, UV.y)) * (1.0 - 0.6 * UV.y);
	float across = smoothstep(0.0, edge_soft, UV.x) * smoothstep(0.0, edge_soft, 1.0 - UV.x);
	float dust = 0.75 + 0.5 * noise(UV * dust_scale + vec2(0.0, TIME * dust_speed));
	ALBEDO = shaft_color.rgb * strength * view_k * along * across * dust;
}
