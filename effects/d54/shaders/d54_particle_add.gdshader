shader_type spatial;
// D54-VFX textured particle sprite, additive (contact sparks, spark streaks).
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;

#include "res://effects/d54/shaders/d54_particle.gdshaderinc"
