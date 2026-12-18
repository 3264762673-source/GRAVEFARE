shader_type canvas_item;
render_mode unshaded;

// Darken the ironwork behind the timetable and let light through at the visor.
// One alpha layer for the rails, corners and footer, without a screen copy.
uniform vec4 shadow : source_color = vec4(0.012, 0.022, 0.032, 1.0);
uniform float rail_width = 635.0;
varying vec2 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	vec2 edge = abs(UV - vec2(0.58, 0.46));
	float shade = 0.52 * smoothstep(0.12, 0.46, dot(edge, edge));
	float iron = 1.0 - smoothstep(rail_width * 0.54, rail_width * 1.08, local.x);
	float dusk = 0.84 * smoothstep(0.72, 1.02, UV.y);
	float canopy = 0.37 * (1.0 - smoothstep(0.0, 0.27, UV.y));
	float light = (1.0 - shade) * (1.0 - dusk) * (1.0 - canopy) * (1.0 - 0.88 * iron);
	COLOR = vec4(shadow.rgb, 1.0 - light);
}
