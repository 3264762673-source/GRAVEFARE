shader_type spatial;
// FX-03 "data void" seen through the chapter 1 observation windows.
// Needs no UVs: the view ray through each pixel is turned into a world direction and the
// scene is drawn "at infinity" (like a skybox), so it reads correctly wherever the window is.
// Layers: deep navy gradient, glowing perspective grid floor, drifting chat bubbles / like
// icons, falling data streams, faint stars. The grid scrolls toward the viewer.
// Also usable on any large inward-facing mesh as a backdrop.
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;

#include "res://effects/env/shaders/env_common.gdshaderinc"

uniform vec4 sky_top : source_color = vec4(0.005, 0.008, 0.03, 1.0);
uniform vec4 sky_horizon : source_color = vec4(0.03, 0.05, 0.16, 1.0);
uniform vec4 floor_color : source_color = vec4(0.004, 0.006, 0.02, 1.0);
uniform vec4 grid_color : source_color = vec4(0.1, 0.85, 1.0, 1.0);
uniform vec4 horizon_glow : source_color = vec4(0.65, 0.15, 1.0, 1.0);
uniform vec4 icon_color_a : source_color = vec4(0.15, 0.75, 1.0, 1.0);
uniform vec4 icon_color_b : source_color = vec4(1.0, 0.2, 0.75, 1.0);
uniform vec4 stream_color : source_color = vec4(0.2, 1.0, 0.9, 1.0);
uniform float energy : hint_range(0.0, 6.0) = 1.8;
// Height of the eye above the grid plane, in metres (bigger = flatter grid).
uniform float grid_depth : hint_range(1.0, 200.0) = 18.0;
uniform float grid_cell : hint_range(0.5, 50.0) = 6.0;
uniform float grid_speed : hint_range(0.0, 20.0) = 2.5;
// Pitch (radians) where the horizon sits; slightly below eye level looks like a balcony view.
uniform float horizon_pitch : hint_range(-0.6, 0.6) = -0.06;
// Angular size of an icon cell (radians).
uniform float icon_cell : hint_range(0.05, 0.8) = 0.2;
uniform float icon_density : hint_range(0.0, 1.0) = 0.3;
uniform float icon_rise : hint_range(0.0, 0.2) = 0.02;
uniform float stream_density : hint_range(0.0, 1.0) = 0.22;
// How much the camera position shifts the grid (0 = pure skybox).
uniform float parallax : hint_range(0.0, 1.0) = 0.6;
// Pixelation of the whole view in angular steps (radians per pixel, 0 = off).
uniform float pixel_step : hint_range(0.0, 0.02) = 0.004;

// 8x7 icon bitmaps: 0 = thumbs-up, 1 = chat bubble, 2 = heart, 3 = "..." bubble.
float icon_bit(int icon, ivec2 p) {
	if (p.x < 0 || p.x > 7 || p.y < 0 || p.y > 6) {
		return 0.0;
	}
	int rows[28] = int[28](
		// thumbs-up
		0x08, 0x18, 0x18, 0x7E, 0xFE, 0xFE, 0x7E,
		// chat bubble
		0xFF, 0x81, 0xBD, 0x81, 0xFF, 0x30, 0x20,
		// heart
		0x66, 0xFF, 0xFF, 0xFF, 0x7E, 0x3C, 0x18,
		// dots bubble
		0xFF, 0x81, 0xA5, 0x81, 0xFF, 0x0C, 0x04
	);
	int r = rows[icon * 7 + p.y];
	return float((r >> (7 - p.x)) & 1);
}

float grid_lines(vec2 p, float width) {
	vec2 f = abs(fract(p) - 0.5);
	vec2 w = fwidth(p) * 1.2 + width;
	vec2 l = smoothstep(vec2(0.5) - w, vec2(0.5), f);
	return max(l.x, l.y);
}

void fragment() {
	vec3 dir_view = -VIEW;
	vec3 dir = normalize((INV_VIEW_MATRIX * vec4(dir_view, 0.0)).xyz);
	vec3 cam = CAMERA_POSITION_WORLD;
	float yaw = atan(dir.x, -dir.z);
	float pitch = asin(clamp(dir.y, -1.0, 1.0));
	if (pixel_step > 0.0) {
		yaw = floor(yaw / pixel_step) * pixel_step;
		pitch = floor(pitch / pixel_step) * pixel_step;
		dir = vec3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch));
	}
	float rel = pitch - horizon_pitch;
	// Sky gradient.
	float up = clamp(rel / 0.9, 0.0, 1.0);
	vec3 col = mix(sky_horizon.rgb, sky_top.rgb, sqrt(up));
	float glow = exp(-abs(rel) * 14.0);
	col += horizon_glow.rgb * glow * 0.35 * energy;
	// Stars.
	vec2 star_cell = floor(vec2(yaw, pitch) / 0.012);
	float star = step(0.993, env_hash21(star_cell)) * step(0.0, rel);
	col += vec3(0.6, 0.8, 1.0) * star * (0.4 + 0.6 * env_hash11(star_cell.x + floor(TIME * 2.0)));
	// Perspective grid floor below the horizon.
	if (rel < 0.0) {
		float s = sin(-rel);
		float t = grid_depth / max(s, 0.0005);
		vec2 flat_dir = normalize(vec2(dir.x, dir.z) + 1e-5);
		vec2 p = flat_dir * t * cos(rel);
		p += cam.xz * parallax;
		p.y -= TIME * grid_speed;
		float lines = grid_lines(p / grid_cell, 0.015);
		float fade = exp(-t * 0.004);
		col = mix(col, floor_color.rgb, smoothstep(0.0, 0.03, -rel));
		col += grid_color.rgb * lines * fade * energy;
		col += horizon_glow.rgb * glow * 0.5 * energy;
	}
	// Data streams: thin vertical columns of falling pixels.
	float col_w = 0.035;
	float col_id = floor(yaw / col_w);
	float has_stream = step(1.0 - stream_density, env_hash11(col_id * 3.17));
	if (has_stream > 0.5) {
		float speed = mix(0.15, 0.5, env_hash11(col_id * 7.3));
		float seg = floor((pitch + TIME * speed) / 0.018);
		float bit = step(0.55, env_hash21(vec2(col_id, seg)));
		float head = fract((pitch + TIME * speed) * 0.7 + env_hash11(col_id));
		float in_x = step(abs(fract(yaw / col_w) - 0.5), 0.18);
		float alive = smoothstep(0.0, 0.3, head) * step(-0.35, rel) * step(rel, 0.7);
		col += stream_color.rgb * bit * in_x * alive * 0.35 * energy;
	}
	// Floating icons above the horizon, rising slowly.
	vec2 ip = vec2(yaw, rel - TIME * icon_rise) / icon_cell;
	vec2 icell = floor(ip);
	float present = step(1.0 - icon_density, env_hash21(icell * 1.13 + 5.0));
	if (present > 0.5 && rel > -0.05) {
		vec2 jitter = vec2(env_hash21(icell + 9.0), env_hash21(icell + 19.0)) * 0.3;
		vec2 local = fract(ip) - 0.2 - jitter;
		float size = mix(0.35, 0.55, env_hash21(icell + 29.0));
		ivec2 px = ivec2(floor(local / size * vec2(8.0, -7.0) + vec2(0.0, 7.0)));
		int icon = int(floor(env_hash21(icell + 39.0) * 4.0));
		float bit = icon_bit(icon, px);
		vec3 ic = mix(icon_color_a.rgb, icon_color_b.rgb, step(0.6, env_hash21(icell + 49.0)));
		float fade_in = smoothstep(-0.05, 0.12, rel);
		col += ic * bit * fade_in * energy * 0.9;
	}
	ALBEDO = col;
}
