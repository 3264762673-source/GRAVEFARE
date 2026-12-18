shader_type spatial;
// FXT-01 hit starburst / kill energy flash (copied from FX-03 effects/weapons/shaders/muzzle_flash
// .gdshader, part 0, then tuned): a camera-facing, hard-edged pixel star with a white core and a
// chapter-coloured rim. `inner` sets how thick the spikes are at their base; `fade` erodes the
// star in a dithered pixel pattern for multi-frame flashes.
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, skip_vertex_transform;

uniform float points : hint_range(3.0, 16.0) = 5.0;
uniform float seed = 0.0;
uniform vec4 color_core : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 color_mid : source_color = vec4(1.0, 0.75, 0.95, 1.0);
uniform vec4 color_edge : source_color = vec4(1.0, 0.1, 0.8, 1.0);
uniform float energy : hint_range(0.0, 8.0) = 2.4;
uniform float pixels : hint_range(4.0, 64.0) = 20.0;
uniform float spike_jitter : hint_range(0.0, 1.0) = 0.4;
// Spike base radius (0.32 = chunky star, 0.12 = thin energy streaks).
uniform float inner : hint_range(0.02, 0.6) = 0.3;
uniform float fade : hint_range(0.0, 1.0) = 0.0;
// Size of the core share that stays white.
uniform float core_share : hint_range(0.0, 1.0) = 0.35;
// FXT-04: outer contour band. A dark rim keeps the star readable on a same-hue chapter
// background (chapter 2 amber); 0 disables it (chapter 1 keeps its baseline look).
uniform vec4 color_outline : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float outline_share : hint_range(0.0, 0.5) = 0.0;
// FXT-04: a few chapter-accent pixels sprinkled over the outer band (chapter 2 phosphor green).
uniform vec4 color_accent : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float accent_share : hint_range(0.0, 0.5) = 0.0;

float h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	vec3 center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float s = length(MODEL_MATRIX[0].xyz);
	float a = seed * 6.2832;
	vec2 v = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * VERTEX.xy;
	VERTEX = center + vec3(v * s, 0.0);
}

void fragment() {
	vec2 cell = floor(UV * pixels);
	vec2 p = (cell + 0.5) / pixels * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x) / 6.2832 + 0.5;
	float sector = floor(ang * points);
	float local = fract(ang * points) - 0.5;
	float len = mix(1.0 - spike_jitter, 1.0, h11(sector + seed * 97.0));
	float spike = mix(inner, len, pow(1.0 - abs(local) * 2.0, 2.2));
	if (r > spike * 0.98) {
		discard;
	}
	if (fade > 0.0 && h11(cell.x * 7.1 + cell.y * 13.7 + seed * 31.0) < fade * (0.4 + r)) {
		discard;
	}
	float t = r / max(spike, 0.001);
	vec3 col = mix(color_core.rgb, color_mid.rgb, smoothstep(core_share * 0.5, core_share + 0.25, t));
	col = mix(col, color_edge.rgb, smoothstep(0.6, 0.92, t));
	if (outline_share > 0.0) {
		col = mix(col, color_outline.rgb, smoothstep(1.0 - outline_share, 0.99, t));
	}
	if (accent_share > 0.0 && t > 1.0 - max(outline_share, 0.12)
			&& h11(cell.x * 3.7 + cell.y * 11.3 + seed * 53.0) < accent_share) {
		col = color_accent.rgb;
	}
	ALBEDO = col * energy;
}
