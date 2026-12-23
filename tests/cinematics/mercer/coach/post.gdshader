shader_type spatial;
// Scene-local adaptation of assets/client/greyline/fittings/livery.gdshader.
// The original tooth texture is the surface colour sampler.
render_mode diffuse_burley, specular_schlick_ggx;

#define tooth surface_texture
#include "res://assets/client/greyline/fittings/cast_enamel.gdshaderinc"
