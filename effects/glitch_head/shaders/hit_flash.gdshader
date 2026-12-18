shader_type spatial;
// Enemy hit flash overlay (FX-02). Assign as MeshInstance3D.material_overlay for ~0.06 s.
// White body flash, chapter-coloured rim, and screen-space pixel blocks that flicker in the
// glitch colours so the flash reads as "data corruption" rather than a plain white blink.
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float flash_alpha : hint_range(0.0, 1.0) = 0.62;
uniform vec4 rim_color : source_color = vec4(0.21, 0.91, 1.0, 1.0);
uniform vec4 glitch_color : source_color = vec4(1.0, 0.17, 0.84, 1.0);
uniform float rim_power : hint_range(0.5, 8.0) = 2.2;
uniform float rim_strength : hint_range(0.0, 2.0) = 1.0;
// Screen-space pixel block size and the share of blocks shown in glitch colours.
uniform float block_px = 10.0;
uniform float glitch_amount : hint_range(0.0, 1.0) = 0.12;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float rim = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), rim_power) * rim_strength;
	vec2 block = floor(FRAGCOORD.xy / block_px);
	float tick = floor(TIME * 30.0);
	float n = hash(block + vec2(tick * 1.7, tick * 0.3));
	vec3 col = flash_color.rgb;
	float a = flash_alpha;
	if (n < glitch_amount * 0.5) {
		col = rim_color.rgb;
		a = 0.9;
	} else if (n < glitch_amount) {
		col = glitch_color.rgb;
		a = 0.9;
	}
	col = mix(col, rim_color.rgb, clamp(rim, 0.0, 1.0));
	ALBEDO = col * 1.3;
	ALPHA = clamp(a + rim * 0.4, 0.0, 1.0);
}
