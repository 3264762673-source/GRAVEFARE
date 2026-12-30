// Steam-darkened east glazing, in the same world coordinates for the
// windows, the shafts and the floor. One clean bay in every three spans.
float clear_span(float z) {
	float offset = abs(fract((z - 10.5) / 18.0) - 0.5);
	return 1.0 - smoothstep(0.08, 0.43, offset);
}

// The west wall is 2 cm behind the panes. Project to its datum so all the
// receiver materials and the two projected pier silhouettes stay registered.
const vec3 RELAY_TO_WINDOW = vec3(-1.0, 0.49, 0.52);
const vec3 RELAY_SKY = vec3(0.78, 0.89, 1.0);

vec2 relay_pane(vec3 p) {
	return p.zy + (p.x - 18.0) * RELAY_TO_WINDOW.zy;
}

// Only two piers intersect this bay. In window space the west return
// ends at 36 + 6*0.52 = 39.12. High rays clear the 5.4 m parapet.
// The east return clips the lower edge as the ray enters the next pier.
float relay_sun(vec3 p) {
	vec2 q = relay_pane(p);
	float aperture = 1.0 - smoothstep(1.25, 2.30, abs(q.x - 39.50));
	aperture *= smoothstep(5.25, 5.95, q.y) * (1.0 - smoothstep(9.65, 10.25, q.y));
	if (aperture == 0.0) {
		return 0.0;
	}
	float west = 1.0 - smoothstep(38.84, 39.40, q.x);
	west *= 1.0 - smoothstep(8.12, 8.56, q.y);
	west *= smoothstep(23.91, 24.09, p.x);
	// Avoid shadowing the scout's vec4 edge uniform in generated RD code.
	float pier_edge = 30.0 + 0.52 * (min(39.0, p.x) - 18.0);
	float east = (1.0 - smoothstep(pier_edge - 0.13, pier_edge + 0.13, q.x)) * smoothstep(36.0, 36.10, p.x);
	float boundary = smoothstep(18.0, 18.16, p.x) * (1.0 - smoothstep(41.93, 42.0, p.x));
	return aperture * boundary * (1.0 - west) * (1.0 - east);
}

// Three broad panes form one light band. Fade the divisions under a pixel
// footprint. Leave a low-frequency fill where frosted glass scatters light.
float relay_bars(vec2 q, float blur) {
	vec2 periods = vec2(1.50, 1.10);
	vec2 local = (q - vec2(39.75, 7.425)) / periods;
	vec2 d = (0.5 - abs(fract(local + 0.5) - 0.5)) * periods;
	vec2 open = smoothstep(vec2(-blur + 0.046), vec2(blur + 0.046), d);
	return 0.21 + 0.79 * open.x * open.y;
}

// Diffuse light returning from the entrance apron, side gallery and dais.
// Give the cue to the wall behind the entrance, never to the frame itself.
float relay_spill(vec3 p) {
	vec2 sill = (p.xz - vec2(30.0, 42.1)) * vec2(0.29, 0.48);
	float entry = max(0.0, 1.0 - dot(sill, sill));
	float west = 1.0 - smoothstep(7.5, 13.0, p.x);
	float gallery = 1.0 - smoothstep(1.1, 4.9, abs(p.z - 39.5));
	float bay = 1.0 - smoothstep(12.0, 16.5, p.z);
	float far_side = west * max(gallery, bay);
	float ramp = 1.0 - smoothstep(0.35, 2.0, abs(p.z - 13.5));
	ramp *= 1.0 - smoothstep(2.5, 5.0, abs(p.x - 30.0));
	return (0.63 * entry + 0.49 * far_side + 0.31 * ramp) * (1.0 - smoothstep(2.05, 4.15, p.y));
}
