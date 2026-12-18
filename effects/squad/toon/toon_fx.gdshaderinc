// Per-instance combat feedback for toon_body.gdshader (owner: SQ-VFX2, D-35 board §2.3–2.4).
// Instance uniform names are the D-35 contract; set them through SquadToonFx.
//   hit_flash 0..1      white (flash_color) body flash on hit
//   dissolve 0..1       stepped noise death dissolve with a glowing edge
//   windup_glow 0..1    attack wind-up glow (fresnel weighted)
//   camera_fade 0..1    screen-door see-through while the camera is inside / close to a large
//                       body (D36-READ; driven by game/squad/camera/camera_enemy_fade.gd). It is a
//                       4x4 ordered dither discard, so the material stays in the opaque pipeline.

instance uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
instance uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
instance uniform float dissolve : hint_range(0.0, 1.0) = 0.0;
instance uniform vec4 dissolve_edge_color : source_color = vec4(0.35, 1.0, 1.0, 1.0);
instance uniform float windup_glow : hint_range(0.0, 1.0) = 0.0;
instance uniform vec4 windup_color : source_color = vec4(1.0, 0.16, 0.22, 1.0);
instance uniform float camera_fade : hint_range(0.0, 1.0) = 0.0;

// Metres per dissolve noise cell and the width (in noise units) of the glowing edge.
uniform float dissolve_cell : hint_range(0.01, 0.5) = 0.09;
uniform float dissolve_edge_width : hint_range(0.0, 0.5) = 0.08;
uniform float dissolve_edge_energy : hint_range(0.0, 8.0) = 3.0;
uniform float flash_energy : hint_range(0.0, 4.0) = 1.2;

float toon_fx_hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float toon_fx_noise(vec3 local_pos) {
	return toon_fx_hash(floor(local_pos / dissolve_cell));
}

// 0 when the fragment has dissolved away (the caller discards it).
float toon_fx_keep(vec3 local_pos) {
	if (dissolve <= 0.0) {
		return 1.0;
	}
	return step(dissolve, toon_fx_noise(local_pos));
}

// 0 when the fragment is dropped by the camera see-through dither (the caller discards it).
float toon_fx_camera_keep(vec2 frag_coord) {
	if (camera_fade <= 0.0) {
		return 1.0;
	}
	float bayer[16] = { 0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0 };
	int x = int(mod(frag_coord.x, 4.0));
	int y = int(mod(frag_coord.y, 4.0));
	float threshold = (bayer[y * 4 + x] + 0.5) / 16.0;
	return step(camera_fade, threshold);
}

vec3 toon_fx_albedo(vec3 albedo) {
	return mix(albedo, flash_color.rgb, clamp(hit_flash, 0.0, 1.0));
}

vec3 toon_fx_emission(vec3 local_pos, vec3 normal_v, vec3 view_v) {
	vec3 e = flash_color.rgb * hit_flash * flash_energy;
	if (dissolve > 0.0) {
		float n = toon_fx_noise(local_pos);
		float edge = 1.0 - smoothstep(0.0, max(dissolve_edge_width, 0.001), n - dissolve);
		e += dissolve_edge_color.rgb * edge * dissolve_edge_energy;
	}
	if (windup_glow > 0.0) {
		float fres = pow(1.0 - clamp(dot(normal_v, view_v), 0.0, 1.0), 2.0);
		e += windup_color.rgb * windup_glow * (0.35 + fres * 1.6);
	}
	return e;
}
