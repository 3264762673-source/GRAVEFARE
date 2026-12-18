shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Low banks of vapour rising from the rail trench and the station vents.
// Soft mesh edges keep the puffs off the player's route and reticle.
uniform sampler2D wisps : filter_linear_mipmap, repeat_enable;
varying vec4 smoke;
varying float phase;

void vertex() {
	smoke = INSTANCE_CUSTOM;
	phase = fract(0.41421 * float(INSTANCE_ID));
	VERTEX.x += 0.036 * sin(TIME * 0.43 + phase * 7.2) * (1.0 - UV.y);
}

void fragment() {
	vec2 uv = UV * vec2(0.88, 0.49) + vec2(phase - TIME * 0.006, TIME * 0.042);
	float density = texture(wisps, uv).r;
	vec2 p = (UV - 0.5) * 2.0;
	float softness = max(0.0, 1.0 - dot(p, p));
	ALBEDO = smoke.rgb;
	ALPHA = smoke.a * softness * softness * smoothstep(0.13, 0.72, density);
}
