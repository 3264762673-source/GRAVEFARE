shader_type spatial;
// FX-03 flat unshaded particle material: vertex/particle colour times energy, optional
// camera billboard, chunky pixel blob cut-out and dithered alpha fade (no soft blending).
// Used by sparks, debris, smoke and energy shards.
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;

uniform float energy : hint_range(0.0, 8.0) = 1.0;
// Below this particle alpha the fragment is dropped in a dithered pixel pattern (smoke fade).
uniform bool dither_alpha = false;
// Face the camera (for QuadMesh particles).
uniform bool billboard = false;
// Cut the quad into a ragged pixel blob (smoke puffs); 0 = keep the full quad.
uniform float blob_pixels : hint_range(0.0, 32.0) = 0.0;
// Pulled toward the camera like BaseMaterial3D.use_z_clip_scale (1 = off).
uniform float z_clip_scale : hint_range(0.05, 1.0) = 1.0;

varying float seed;

void vertex() {
	seed = fract(sin(dot(MODEL_MATRIX[3].xyz, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
	if (billboard) {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(MAIN_CAM_INV_VIEW_MATRIX[0], MAIN_CAM_INV_VIEW_MATRIX[1], MAIN_CAM_INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
			vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
			vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
	Z_CLIP_SCALE = z_clip_scale;
}

float bayer4(vec2 p) {
	ivec2 i = ivec2(mod(p, 4.0));
	int idx = i.x + i.y * 4;
	float m[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (m[idx] + 0.5) / 16.0;
}

void fragment() {
	if (blob_pixels > 0.0) {
		vec2 cell = floor(UV * blob_pixels);
		vec2 p = (cell + 0.5) / blob_pixels * 2.0 - 1.0;
		float n = fract(sin(dot(cell + seed * 17.0, vec2(41.3, 289.1))) * 15731.7);
		if (length(p) > 0.75 + (n - 0.5) * 0.45) {
			discard;
		}
	}
	if (dither_alpha && COLOR.a < bayer4(floor(FRAGCOORD.xy / 2.0))) {
		discard;
	}
	ALBEDO = COLOR.rgb * energy;
}
