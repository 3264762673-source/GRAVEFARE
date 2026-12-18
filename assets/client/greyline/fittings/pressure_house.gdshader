shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// xy = shaft cosine and sine, z = released brake line, w = service bus.
uniform vec4 drive = vec4(1.0, 0.0, 0.0, 0.0);
#define DAWN_DRIVE
#include "res://assets/client/greyline/fittings/cast_enamel.gdshaderinc"
