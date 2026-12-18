shader_type spatial;
// Squad-mode cartoon impact starburst / hit flash (SQ-FX-A). Camera-facing, hard-edged pixel star
// with a white core, a coloured mid band and a bright rim. `points` and `inner` shape it: a few
// chunky spikes (star) or many short spikes (flash). `fade` erodes the star in a dithered pixel
// pattern for multi-frame flashes. Copied in approach from effects/gore/shaders/hit_star.gdshader,
// but this is the squad-owned material (colours are chosen per tier / weakpoint in script).
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, skip_vertex_transform;

uniform float points : hint_range(3.0, 24.0) = 6.0;
uniform float seed = 0.0;
uniform vec4 color_core : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 color_mid : source_color = vec4(0.62, 1.0, 1.0, 1.0);
uniform vec4 color_edge : source_color = vec4(0.25, 0.75, 1.0, 1.0);
uniform float energy : hint_range(0.0, 8.0) = 1.2;
uniform float pixels : hint_range(4.0, 64.0) = 22.0;
uniform float spike_jitter : hint_range(0.0, 1.0) = 0.35;
// Spike base radius: 0.32 = chunky star, 0.5+ = rounded blob (hit flash).
uniform float inner : hint_range(0.02, 0.9) = 0.3;
uniform float fade : hint_range(0.0, 1.0) = 0.0;
// Size of the core share that stays white.
uniform float core_share : hint_range(0.0, 1.0) = 0.4;
// SQ-VFX2: > 0 = cel bands (hard white core / mid / edge steps, no gradient). 0 = legacy blend.
uniform float hard_bands : hint_range(0.0, 1.0) = 1.0;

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
	vec3 col;
	if (hard_bands > 0.5) {
		// Three cel bands: white core, mid colour, edge colour.
		col = t < core_share ? color_core.rgb : (t < 0.74 ? color_mid.rgb : color_edge.rgb);
	} else {
		col = mix(color_core.rgb, color_mid.rgb, smoothstep(core_share * 0.5, core_share + 0.25, t));
		col = mix(col, color_edge.rgb, smoothstep(0.62, 0.95, t));
	}
	ALBEDO = col * energy;
}
