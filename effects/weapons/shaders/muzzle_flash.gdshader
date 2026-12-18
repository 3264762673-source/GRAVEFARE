shader_type spatial;
// FX-03 muzzle flash: hard-edged pixel shapes, no soft fluid.
// part 0 = camera-facing core (frame 0 round disc, later frames N-point star);
// part 1 = flame tongue on a quad whose length runs along local -Z (from the muzzle).
// View-model safe: writes the Z_CLIP_SCALE built-in (same as BaseMaterial3D.use_z_clip_scale),
// so the flash is not hidden when the barrel is pushed into a wall. Use 1.0 for world flashes.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;

uniform int part : hint_range(0, 1) = 0;
uniform int shape : hint_range(0, 1) = 0;
uniform float points : hint_range(3.0, 12.0) = 6.0;
uniform float seed = 0.0;
uniform float intensity : hint_range(0.0, 1.0) = 1.0;
uniform vec4 color_core : source_color = vec4(1.0, 0.98, 0.85, 1.0);
uniform vec4 color_mid : source_color = vec4(1.0, 0.78, 0.25, 1.0);
uniform vec4 color_edge : source_color = vec4(1.0, 0.38, 0.08, 1.0);
uniform float energy : hint_range(0.0, 8.0) = 3.0;
uniform float pixels : hint_range(4.0, 64.0) = 20.0;
uniform float spike_jitter : hint_range(0.0, 1.0) = 0.35;
uniform float z_clip_scale : hint_range(0.05, 1.0) = 0.6;

float h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	if (part == 0) {
		vec3 center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		float s = length(MODEL_MATRIX[0].xyz);
		float a = seed * 6.2832;
		vec2 v = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * VERTEX.xy;
		VERTEX = center + vec3(v * s, 0.0);
	} else {
		VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	}
	Z_CLIP_SCALE = z_clip_scale;
}

void fragment() {
	vec2 uv = (floor(UV * pixels) + 0.5) / pixels;
	vec3 col;
	float inside;
	if (part == 0) {
		vec2 p = uv * 2.0 - 1.0;
		float r = length(p);
		if (shape == 0) {
			inside = step(r, 0.62);
			col = mix(color_core.rgb, color_mid.rgb, smoothstep(0.25, 0.62, r));
		} else {
			float ang = atan(p.y, p.x) / 6.2832 + 0.5;
			float sector = floor(ang * points);
			float local = fract(ang * points) - 0.5;
			float len = mix(1.0 - spike_jitter, 1.0, h11(sector + seed * 97.0));
			float spike = mix(0.32, len, pow(1.0 - abs(local) * 2.0, 2.2));
			inside = step(r, spike * 0.98);
			float t = r / max(spike, 0.001);
			col = mix(color_core.rgb, color_mid.rgb, smoothstep(0.15, 0.55, t));
			col = mix(col, color_edge.rgb, smoothstep(0.6, 0.95, t));
		}
	} else {
		float along = 1.0 - uv.y;
		float x = abs(uv.x - 0.5) * 2.0;
		float row = floor(along * pixels);
		float jag = (h11(row + seed * 53.0) - 0.5) * 0.35;
		float w = (0.95 * pow(1.0 - along, 0.75) * smoothstep(0.0, 0.18, along) + 0.25 * (1.0 - along)) + jag;
		inside = step(x, w);
		float t = max(along, x / max(w, 0.001) * 0.7);
		col = mix(color_core.rgb, color_mid.rgb, smoothstep(0.1, 0.5, t));
		col = mix(col, color_edge.rgb, smoothstep(0.55, 0.9, t));
	}
	if (inside < 0.5 || intensity <= 0.001) {
		discard;
	}
	ALBEDO = col * energy * mix(0.4, 1.0, intensity);
}
