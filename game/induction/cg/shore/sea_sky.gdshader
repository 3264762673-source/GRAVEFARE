shader_type sky;

// Intersect the original 134 m dome in Defence coordinates. Moving the
// camera from the crane to the beach keeps the moon and cloud parallax.
uniform vec3 shore_origin = vec3(160.0, -90.0, 146.1);
uniform float radius = 134.0;

#include "res://game/induction/cg/shore/calder_clouds.gdshaderinc"

void sky(){
	vec3 origin = POSITION - shore_origin;
	float along = dot(origin, EYEDIR);
	float chord = sqrt(max(0., along * along + radius * radius - dot(origin, origin)));
	vec3 d = normalize(origin + EYEDIR * (chord - along)) * vec3(-1., 1., -1.);
	vec3 glow;
	// The original unshaded dome on Compatibility presents its albedo.
	// Summing the emission output again would brighten the moon's halo.
	COLOR = calder_clouds(d, glow);
}
