shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform, fog_disabled;

// Pairs of final, camera-relative positions from the actual animated edge.
// Timestamp and contact weight travel with their own pair. A new hit cannot
// retroactively brighten the approach to an enemy.
uniform vec4 knots[32];
uniform int newest = 0;
uniform int count = 0;
uniform float clock_s = 0.0;
uniform float life_s = 0.080;
uniform float strength : hint_range(0.0, 1.0) = 1.0;

varying vec2 centre;
varying vec2 age_power;

void vertex() {
	// A fixed 15-cell PlaneMesh. Collapse all unused cells to the oldest
	// sample instead of allocating or uploading mesh surfaces in a fight.
	int column = min(int(UV.x * 15.0 + 0.5), max(0, count - 1));
	int slot = ((newest - column + 16) % 16) * 2;
	vec4 root = knots[slot];
	vec4 tip = knots[slot + 1];
	float span = mix(0.24, 0.44, strength);
	VERTEX = mix(root.xyz, tip.xyz, 1.0 - span * (1.0 - UV.y));
	age_power = vec2((clock_s - root.w) / life_s, tip.w);
	centre = VERTEX.xy * PROJECTION_MATRIX[1][1] / max(0.001, -2.0 * VERTEX.z);
	Z_CLIP_SCALE = 0.6;
}

void fragment() {
	float wake = max(0.0, 1.0 - age_power.x);
	float y = UV.y;
	float edge = 1.0 - smoothstep(0.021, 0.11, abs(y - 0.902));
	float thread = 1.0 - smoothstep(0.018, 0.075, abs(y - 0.595));
	float soft = y * y * (1.0 - smoothstep(0.78, 1.0, y));
	float opening = smoothstep(0.067, 0.124, length(centre));
	vec3 steel = vec3(0.42, 0.67, 0.73) * (soft * 0.57 + thread * 0.24);
	vec3 bronze = vec3(1.0, 0.85, 0.59) * edge;
	ALBEDO = steel + bronze;
	ALPHA = strength * opening * age_power.y * wake * (0.64 + 0.36 * wake);
}
