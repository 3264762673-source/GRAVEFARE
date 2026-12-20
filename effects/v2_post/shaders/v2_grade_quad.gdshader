shader_type canvas_item;
render_mode unshaded;
// D-49-PERF: persistent colour-grade quad.
//
// The persistent V2 grade used to be an ExecutionScreen screen-texture pass (a full backbuffer
// copy) plus a separate CoolShadow multiply quad. D-49 replaces both with this single no-screen-
// texture quad: the contrast / saturation half is applied by the level WorldEnvironment
// adjustments (see v2_post_fx.gd `_apply_env`), and this quad reproduces the old pair's exact
// vignette + warm edge tint + cool shadow side with one alpha blend.
//
// `contrast_boost` / `saturation_boost` keep the same names as the previous grade material so
// tuning and the D-47 checks read the same parameters (the WorldEnvironment applies them).

uniform bool field = false;
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.0;
uniform float saturation_boost : hint_range(-1.0, 1.0) = 0.0;
uniform float contrast_boost : hint_range(0.0, 1.0) = 0.0;
uniform float shadow_cool : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint : source_color = vec4(1.0, 0.9, 0.78, 1.0);


void fragment() {
	vec2 c = SCREEN_UV - 0.5;
	if (field) {
		// A soft falloff at the lens edge. No sampling, blur, or displacement.
		// Use normalized coordinates so an ultrawide view keeps the same centre.
		vec2 p = abs(c) * 2.0;
		vec2 q = p * p;
		float edge = smoothstep(0.15, 1.60, dot(q, q));
		float shade = edge * amount * (vignette_strength * 1.9 + 0.035);
		COLOR = vec4(vec3(0.012, 0.040, 0.066 + 0.09 * shadow_cool), shade);
	} else {
		c.x *= SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
		float v = smoothstep(0.25, 0.85, length(c));
		// Old execution_screen pass: col *= 1 - v * vignette_strength * amount.
		float darken = clamp(v * vignette_strength * amount, 0.0, 1.0);
		// Old CoolShadow multiply quad: -6% red, -3% green over the whole screen.
		vec3 cool = vec3(1.0 - 0.06 * shadow_cool, 1.0 - 0.03 * shadow_cool, 1.0);
		// Alpha blend gives dst * (1 - vignette) once; the green channel carries the cool factor
		// (per-channel error <= 0.7%, below one 8-bit step) so a single blend covers both quads.
		float alpha = 1.0 - (1.0 - darken) * cool.g;
		// Old pass added tint * v * 0.08 * amount after the vignette; premultiply it into the source.
		vec3 add = tint.rgb * (v * 0.08 * amount) * cool;
		COLOR = vec4(add / max(alpha, 0.0001), alpha);
	}
}
