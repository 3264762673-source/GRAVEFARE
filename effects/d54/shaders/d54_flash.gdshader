shader_type spatial;
// D54-VFX muzzle flash sprite on a MeshInstance3D QuadMesh (1 x 1), additive. The flame shape is
// the PNG atlas cell; the shader only places the quad.
//   orient 0: camera-facing at the node origin (front star);
//   orient 1: axial, long axis (quad X) along the node -Z (barrel direction), widest face toward
//             the camera (side flame); a QuadMesh center_offset of (0.5, 0, 0) roots it at the node.
// Node scale = sprite size in metres. z_clip_scale matches the first-person weapon (ViewModel).
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 grid = vec2(2.0, 2.0);
uniform int cell = 0;
uniform int orient : hint_range(0, 1) = 0;
uniform float spin = 0.0;
uniform vec4 tint : source_color = vec4(1.0);
uniform float intensity = 1.0;
uniform float z_clip_scale : hint_range(0.05, 1.0) = 0.6;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 world;
	if (orient == 1) {
		vec3 axis = -normalize(MODEL_MATRIX[2].xyz);
		vec3 side = cross(axis, normalize(cam - origin));
		side = length(side) < 0.001 ? normalize(INV_VIEW_MATRIX[1].xyz) : normalize(side);
		world = origin + axis * VERTEX.x * size + side * VERTEX.y * size;
	} else {
		vec3 right = normalize(INV_VIEW_MATRIX[0].xyz);
		vec3 up = normalize(INV_VIEW_MATRIX[1].xyz);
		vec2 v = mat2(vec2(cos(spin), sin(spin)), vec2(-sin(spin), cos(spin))) * VERTEX.xy;
		world = origin + (right * v.x + up * v.y) * size;
	}
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
	Z_CLIP_SCALE = z_clip_scale;
}

void fragment() {
	float c = float(cell);
	vec2 cell_xy = vec2(mod(c, grid.x), floor(c / grid.x));
	vec4 t = texture(atlas, (cell_xy + clamp(UV, vec2(0.002), vec2(0.998))) / grid);
	ALBEDO = t.rgb * tint.rgb * intensity;
	ALPHA = clamp(t.a * tint.a, 0.0, 1.0);
}
