// D54-VFX shared particle code: textured atlas sprites for CPUParticles3D (MultiMesh instances).
// The look comes from the PNG atlas; the shader only places the quad and picks the atlas cell.
// INSTANCE_CUSTOM (CPUParticles3D): x = particle angle (random when angle_max > 0), y = lifetime
// phase 0..1. The particle basis scale multiplies the QuadMesh size (metres).
//   orient 0: camera-facing sprite, rotated by the particle angle;
//   orient 1: axial sprite, long axis (quad X) along the particle +Y (use particle_flag_align_y so
//             +Y follows the velocity), widest face toward the camera. A QuadMesh center_offset of
//             (size.x / 2, 0, 0) puts the sprite root (cell left edge) at the particle origin.
//   cell_mode 0: flipbook, cell = cell_min + floor(phase * cell_count) (sequence frames);
//   cell_mode 1: random cell per particle from cell_min .. cell_min + cell_count - 1.
// Near-camera fade: fully visible beyond near_fade_start metres, gone at near_fade_end.
// color_mix: share of the particle colour (palette ramp) applied on top of the painted texture.

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 grid = vec2(2.0, 2.0);
uniform int cell_mode : hint_range(0, 1) = 1;
uniform int cell_min = 0;
uniform int cell_count = 4;
uniform int orient : hint_range(0, 1) = 0;
uniform vec4 tint : source_color = vec4(1.0);
uniform float brightness = 1.0;
uniform float color_mix : hint_range(0.0, 1.0) = 0.35;
uniform float desaturate : hint_range(0.0, 1.0) = 0.0;
uniform float alpha_scale = 1.0;
uniform float near_fade_start = 0.8;
uniform float near_fade_end = 0.35;
uniform float end_fade : hint_range(0.0, 1.0) = 0.35;
uniform float z_clip_scale : hint_range(0.05, 1.0) = 1.0;

varying float v_cell;
varying float v_alpha;

float d54_hash(float p) {
	return fract(sin(p * 91.3458 + 17.17) * 47453.5453);
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 to_cam = normalize(cam - origin);
	float ang = INSTANCE_CUSTOM.x;
	// Per-particle constant: the MultiMesh slot (stable while the particle flies) and its angle.
	float rnd = d54_hash(float(INSTANCE_ID) * 1.618 + ang);
	vec3 world;
	if (orient == 1) {
		vec3 axis = normalize(MODEL_MATRIX[1].xyz);
		vec3 side = cross(axis, to_cam);
		side = length(side) < 0.001 ? normalize(INV_VIEW_MATRIX[0].xyz) : normalize(side);
		float flip = rnd < 0.5 ? 1.0 : -1.0;
		world = origin + axis * VERTEX.x * size + side * VERTEX.y * size * flip;
	} else {
		vec3 right = normalize(INV_VIEW_MATRIX[0].xyz);
		vec3 up = normalize(INV_VIEW_MATRIX[1].xyz);
		float c = cos(ang);
		float s = sin(ang);
		vec2 v = vec2(c * VERTEX.x - s * VERTEX.y, s * VERTEX.x + c * VERTEX.y);
		world = origin + (right * v.x + up * v.y) * size;
	}
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
	float phase = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	float count = float(max(cell_count, 1));
	if (cell_mode == 0) {
		v_cell = float(cell_min) + min(floor(phase * count), count - 1.0);
	} else {
		v_cell = float(cell_min) + min(floor(d54_hash(rnd * 7.31 + 0.5) * count), count - 1.0);
	}
	float dist = distance(origin, cam);
	v_alpha = smoothstep(near_fade_end, near_fade_start, dist) * (1.0 - smoothstep(1.0 - end_fade, 1.0, phase));
	Z_CLIP_SCALE = z_clip_scale;
}

void fragment() {
	float cell = floor(v_cell + 0.5);
	vec2 cell_xy = vec2(mod(cell, grid.x), floor(cell / grid.x));
	vec2 uv = (cell_xy + clamp(UV, vec2(0.002), vec2(0.998))) / grid;
	vec4 t = texture(atlas, uv);
	vec3 rgb = t.rgb;
	float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
	rgb = mix(rgb, vec3(luma), desaturate);
	ALBEDO = rgb * tint.rgb * mix(vec3(1.0), COLOR.rgb, color_mix) * brightness;
	ALPHA = clamp(t.a * tint.a * COLOR.a * v_alpha * alpha_scale, 0.0, 1.0);
}
