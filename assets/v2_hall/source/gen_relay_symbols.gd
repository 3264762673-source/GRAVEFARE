extends SceneTree
## D54-HALL: deterministic local textures for the relay console (no network, no external source).
##   engine-cli check run --project <game> --script res://assets/v2_hall/source/gen_relay_symbols.gd --headless
## v2_relay_symbol_idle.png: power/restart glyph (ring open at the top + bar), white on alpha.
## v2_relay_symbol_done.png: closed ring with a check mark, white on alpha.
## v2_relay_symbol_paused.png: ring with two pause bars (interrupted), white on alpha.
## v2_relay_panel_albedo.png: dark blue-grey screen glass with fine scanlines, a thin inner rule
## and corner brackets (non-emissive; the glyph is the only lit part of the screen).
## The relay material tints the white glyphs by state (relay_console.gd).

const OUT := "res://assets/v2_hall/textures/"
const N := 256


func _initialize() -> void:
	_run.call_deferred()


func _cover(d: float, half_px: float) -> float:
	# d = signed distance in pixels (negative inside); 1 px antialias edge.
	return clampf(0.5 - d / maxf(half_px, 1.0), 0.0, 1.0)


func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _glyph(kind: String) -> Image:
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var c := Vector2(N, N) * 0.5
	var ring_r := N * 0.36
	var ring_w := N * 0.055
	for y in N:
		for x in N:
			var p := Vector2(x + 0.5, y + 0.5)
			var v := p - c
			var r := v.length()
			var ang := rad_to_deg(atan2(v.x, -v.y))  # 0 = up, clockwise positive
			var ring := absf(r - ring_r) - ring_w
			var a := 0.0
			match kind:
				"idle":
					var ring_cov := _cover(ring, 1.0)
					if absf(ang) < 38.0:
						ring_cov = 0.0
					var bar := _seg_dist(p, c + Vector2(0, -N * 0.42), c + Vector2(0, -N * 0.05)) - ring_w
					a = maxf(ring_cov, _cover(bar, 1.0))
				"done":
					var check := minf(
						_seg_dist(p, c + Vector2(-N * 0.17, N * 0.0), c + Vector2(-N * 0.04, N * 0.13)),
						_seg_dist(p, c + Vector2(-N * 0.04, N * 0.13), c + Vector2(N * 0.19, -N * 0.12))) - ring_w * 0.95
					a = maxf(_cover(ring, 1.0), _cover(check, 1.0))
				"paused":
					var b1 := _seg_dist(p, c + Vector2(-N * 0.08, -N * 0.14), c + Vector2(-N * 0.08, N * 0.14)) - ring_w * 0.9
					var b2 := _seg_dist(p, c + Vector2(N * 0.08, -N * 0.14), c + Vector2(N * 0.08, N * 0.14)) - ring_w * 0.9
					a = maxf(_cover(ring, 1.0), maxf(_cover(b1, 1.0), _cover(b2, 1.0)))
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return img


func _panel() -> Image:
	var w := 512
	var h := 288
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5401
	for y in h:
		for x in w:
			var base := Color(0.055, 0.065, 0.08)
			# Fine scanlines and a faint vertical falloff (darker at the bottom).
			if y % 4 == 0:
				base = base.darkened(0.25)
			base = base.lerp(Color(0.03, 0.035, 0.045), float(y) / float(h) * 0.5)
			var n := rng.randf_range(-0.008, 0.008)
			base = Color(base.r + n, base.g + n, base.b + n)
			# Thin inner rule 14 px in.
			var inset := 14
			var on_rule := (x == inset or x == w - 1 - inset or y == inset or y == h - 1 - inset) \
					and x >= inset and x <= w - 1 - inset and y >= inset and y <= h - 1 - inset
			if on_rule:
				base = Color(0.16, 0.19, 0.22)
			# Corner brackets 6 px in, 40 px long, 3 px thick.
			var bx := mini(x, w - 1 - x)
			var by := mini(y, h - 1 - y)
			if (bx >= 6 and bx < 9 and by >= 6 and by < 46) or (by >= 6 and by < 9 and bx >= 6 and bx < 46):
				base = Color(0.26, 0.29, 0.31)
			img.set_pixel(x, y, base)
	return img


func _run() -> void:
	var ok := true
	for kind in ["idle", "done", "paused"]:
		ok = ok and _glyph(kind).save_png(ProjectSettings.globalize_path(OUT + "v2_relay_symbol_%s.png" % kind)) == OK
	ok = ok and _panel().save_png(ProjectSettings.globalize_path(OUT + "v2_relay_panel_albedo.png")) == OK
	print("V2_RELAY_SYMBOLS_RESULT ok=%s" % ok)
	quit()
