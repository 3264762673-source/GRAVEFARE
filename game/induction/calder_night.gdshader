shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;

#include "res://game/induction/cg/shore/calder_clouds.gdshaderinc"

// Keep the original depth boundary behind the port. The seaward half
// opens onto the matching environment sky and its moonlit horizon.
varying vec3 dir;

void vertex() {
	dir = VERTEX;
}

void fragment() {
	if (dir.z < 0.0) {
		discard;
	}
	vec3 glow;
	ALBEDO = calder_clouds(normalize(dir), glow);
	EMISSION = glow;
}
