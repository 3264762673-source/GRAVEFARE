shader_type spatial;
// Ground warning under a red (unblockable) brute attack (docs/design_v2.md §16.2), D54-VFX look:
// a crisp ground-hugging border at the true hit range, a low-alpha inner fill so the floor stays
// readable, and a chevron texture (effects/d54/textures/hazard_chevron.png) that scrolls toward
// the attack direction (outward for fan / circle, forward along the strip for the charge).
// The progress fill closes in on the border; the warning hides on the frame the hit resolves.
// The quad spans -1..1 in UV space; shape_id 0 = fan, 1 = line, 2 = circle.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

uniform vec4 color : source_color = vec4(1.0, 0.22, 0.05, 1.0);
uniform int shape_id = 0;
uniform float half_angle = 1.047;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float pulse : hint_range(0.0, 1.0) = 0.0;
uniform float edge = 0.06;
uniform sampler2D chevrons : source_color, filter_linear_mipmap, repeat_enable;
// Chevron tiles across / along the shape and their scroll speed (tiles per second).
uniform vec2 chevron_tiles = vec2(2.0, 3.0);
uniform float chevron_speed = 1.6;
uniform float chevron_alpha = 0.32;
uniform float fill_alpha = 0.1;
uniform float progress_alpha = 0.16;
uniform float border_alpha = 0.85;
// Size in metres of the shape's long side (scales the border so it stays ~12 cm wide).
uniform float world_size = 4.0;
uniform float border_m = 0.12;

void fragment() {
	// q.y points forward (-Z of the owner), q.x to the right.
	vec2 q = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
	float bw = clamp(border_m / max(world_size, 0.5), 0.01, 0.2);
	float a = 0.0;
	vec2 cuv;
	if (shape_id == 1) {
		float along = (q.y + 1.0) * 0.5;
		float side = abs(q.x);
		float border = max(step(1.0 - bw * 2.0, side), max(step(1.0 - bw * 0.5, along), step(along, bw * 0.5)));
		float fill = step(along, progress);
		cuv = vec2(q.x * 0.5 + 0.5, along) * chevron_tiles;
		cuv.y -= TIME * chevron_speed;
		float chev = texture(chevrons, vec2(cuv.x, -cuv.y)).a * (1.0 - border);
		a = max(border * border_alpha, fill_alpha + progress_alpha * fill + chevron_alpha * chev);
	} else {
		float r = length(q);
		if (r > 1.0) {
			discard;
		}
		float ang = abs(atan(q.x, q.y));
		if (shape_id == 0 && ang > half_angle) {
			discard;
		}
		float border = step(1.0 - bw, r);
		if (shape_id == 0) {
			border = max(border, step(half_angle - bw / max(r, 0.05), ang));
		}
		float fill = step(r, progress);
		// Chevrons run outward: x across the angle, y along the radius.
		float span = shape_id == 0 ? max(half_angle, 0.2) : 3.14159;
		float signed_ang = atan(q.x, q.y);
		cuv = vec2((signed_ang / span) * 0.5 + 0.5, r) * vec2(chevron_tiles.x * (shape_id == 0 ? 1.0 : 4.0), chevron_tiles.y);
		cuv.y -= TIME * chevron_speed;
		float chev = texture(chevrons, vec2(cuv.x, -cuv.y)).a * (1.0 - border) * smoothstep(0.08, 0.25, r);
		a = max(border * border_alpha, fill_alpha + progress_alpha * fill + chevron_alpha * chev);
	}
	ALBEDO = color.rgb * (1.3 + pulse * 0.5);
	ALPHA = clamp(a * (0.85 + pulse * 0.15), 0.0, 1.0) * color.a;
}
