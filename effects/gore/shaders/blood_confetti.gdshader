shader_type spatial;
// FXT-01 "confetti" blood chunk (Hole Punch Cocktail look): a camera-facing flat polygon cut from
// a quad, filled with the particle colour, with a light highlight band on its upper rim and a dark
// lower edge. A small share of particles become square chapter glitch pixels.
// Shape and spin come from INSTANCE_ID, so a chunk keeps its outline while it flies.
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled, skip_vertex_transform;

uniform float pixels : hint_range(4.0, 32.0) = 10.0;
// Highlight colour mixed into the rim (pale pink keeps it "paper", not specular).
uniform vec4 rim_color : source_color = vec4(1.0, 0.72, 0.7, 1.0);
uniform float rim_amount : hint_range(0.0, 1.0) = 0.55;
uniform float edge_dark : hint_range(0.0, 1.0) = 0.45;
uniform float brightness : hint_range(0.0, 3.0) = 1.15;
uniform vec4 glitch_a : source_color = vec4(0.17, 0.95, 1.0, 1.0);
uniform vec4 glitch_b : source_color = vec4(0.96, 0.17, 0.85, 1.0);
uniform float glitch_share : hint_range(0.0, 0.5) = 0.08;
uniform float spin_speed : hint_range(0.0, 20.0) = 6.0;

varying float v_seed;

float h11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	v_seed = h11(float(INSTANCE_ID) * 1.618 + 0.37);
	float s = length(MODEL_MATRIX[0].xyz);
	float a = v_seed * 6.2832 + TIME * spin_speed * (h11(v_seed * 91.0) - 0.5);
	vec2 v = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * VERTEX.xy;
	vec3 center = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	// Slight squash per chunk so they read as torn paper, not discs.
	v *= vec2(1.0, mix(0.55, 1.0, h11(v_seed * 13.0)));
	VERTEX = center + vec3(v * s, 0.0);
}

void fragment() {
	vec2 cell = floor(UV * pixels);
	vec2 p = (cell + 0.5) / pixels * 2.0 - 1.0;
	bool glitch = v_seed < glitch_share;
	vec3 base = COLOR.rgb * brightness;
	if (glitch) {
		// Square glitch pixel, two-tone.
		if (max(abs(p.x), abs(p.y)) > 0.6) {
			discard;
		}
		base = h11(v_seed * 77.0) < 0.5 ? glitch_a.rgb : glitch_b.rgb;
		ALBEDO = base * (p.y < -0.2 ? 1.3 : 1.0);
	} else {
		// Irregular convex polygon with 4-6 corners.
		float n = floor(mix(4.0, 7.0, h11(v_seed * 5.3)));
		float ang = atan(p.y, p.x);
		float sector = floor((ang + 3.1416) / 6.2832 * n);
		float a0 = sector / n * 6.2832 - 3.1416;
		float a1 = (sector + 1.0) / n * 6.2832 - 3.1416;
		float r0 = mix(0.55, 0.95, h11(sector + v_seed * 31.0));
		float r1 = mix(0.55, 0.95, h11(mod(sector + 1.0, n) + v_seed * 31.0));
		vec2 c0 = vec2(cos(a0), sin(a0)) * r0;
		vec2 c1 = vec2(cos(a1), sin(a1)) * r1;
		// Inside test against the edge c0 -> c1.
		vec2 e = c1 - c0;
		float side = e.x * (p.y - c0.y) - e.y * (p.x - c0.x);
		if (side < 0.0) {
			discard;
		}
		float edge_dist = side / length(e);
		float rim = step(edge_dist, 0.22);
		// Upper rim (screen-up) catches the highlight, lower rim goes dark.
		vec2 mid = normalize(c0 + c1);
		float up = mid.y < 0.0 ? 1.0 : 0.0;
		vec3 col = base;
		col = mix(col, mix(base, rim_color.rgb, rim_amount), rim * up);
		col = mix(col, base * (1.0 - edge_dark), rim * (1.0 - up));
		ALBEDO = col;
	}
}
