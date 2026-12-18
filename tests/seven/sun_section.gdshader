shader_type canvas_item;
render_mode unshaded;

#include "res://game/greyline/nave/daybreak.gdshaderinc"

// The plan covers x=17..43 and z=22..48. Inspect secondary return, direct
// light and divided panes independently of occlusion by the camera props.
uniform float sample_y = 0.02;

void fragment() {
	vec2 floor_point = vec2(17.0, 22.0) + 26.0 * UV;
	vec3 p = vec3(floor_point.x, sample_y, floor_point.y);
	float key = relay_sun(p);
	COLOR = vec4(relay_spill(p), key, key * relay_bars(relay_pane(p), 0.13), 1.0);
}
