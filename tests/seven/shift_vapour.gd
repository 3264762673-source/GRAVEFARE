extends "res://tests/seven/edge_pixels.gd"
## Rendered field smoke regression. Reuse the actual boot, input, settings,
## timed FX pool and watch fixture. Snapshot only after the delayed puff.

func _report_name() -> String:
	return "SHIFT_VAPOUR_RESULT"


func _exercise() -> void:
	u.check(_draw, "rendered view required")
	if not _draw:
		return
	_record = "record" in OS.get_cmdline_user_args()
	var canvas: int = root.canvas_cull_mask
	var detail: bool = game.settings.impact_detail
	root.canvas_cull_mask = 0
	_face(player.global_position + Vector3(0.0, 1.27, -5.15))
	await u.frames(18)
	await _salvo("short", 3, 1.0, true, 1.0)
	await _salvo("full", 4, 1.0, true, 1.0)
	await _salvo("quarter", 4, 0.25, true, 1.0)
	await _salvo("quiet", 4, 1.0, false, 1.0)
	await _salvo("muted", 4, 1.0, true, 0.0)
	game.settings.impact_detail = detail
	game.settings.changed.emit(&"impact_detail")
	root.canvas_cull_mask = canvas


func _salvo(label: String, reports: int, gain: float, detail: bool, release: float) -> void:
	game.settings.impact_detail = detail
	game.settings.changed.emit(&"impact_detail")
	_strength(gain)
	var slot: int = _legacy._smoke_next
	var before: int = player.weapons.rounds()
	_begin(label)
	intent.fire = true
	intent.fire_pressed = true
	for step in 160:
		await RenderingServer.frame_post_draw
		if _shots >= reports:
			break
	intent.clear()
	_strength(release)
	_phase = ""
	u.check(_shots == reports and player.weapons.rounds() == before - reports, "reports " + label)
	u.check(_legacy._smoke_next == slot, "no premature wake " + label)
	for step in 120:
		await RenderingServer.frame_post_draw
		if not _legacy._bursts.has(&"bolter"):
			break
	u.check(not _legacy._bursts.has(&"bolter"), "settled " + label)
	if label not in ["full", "quarter"]:
		u.check(_legacy._smoke_next == slot, "no wake " + label)
		return
	var puff: CPUParticles3D = _legacy._smokes[slot]
	var expected: int = (slot + 1) % _legacy._smokes.size()
	u.check(_legacy._smoke_next == expected, "one delayed wake " + label)
	u.check(puff.material_override == _edge_fx.burst_vapour and puff.emitting, "field slot " + label)
	var alpha: float = 0.85 * lerpf(0.35, 1.0, reports * 0.06) * gain
	u.check(absf(puff.color.a - alpha) < 0.001, "issue cap " + label)
	if label == "full":
		# The first wisps can still be behind the barrel on a narrow viewport.
		# Compare both materials at the same three ages, including the original sample.
		var previous: int = 0
		var visible_pairs: int = 0
		for age: int in [8, 20, 28]:
			await u.frames(age - previous)
			previous = age
			var suffix: String = "" if age == 8 else "_%d" % age
			# Pausing nodes alone leaves the station's shader lights ticking.
			var speed: float = Engine.time_scale
			paused = true
			Engine.time_scale = 0.0
			puff.hide()
			var baseline: Image = await _read("control" + suffix)
			puff.show()
			var now: Image = await _read("wake" + suffix)
			puff.material_override = null
			var legacy: Image = await _read("checker" + suffix)
			puff.hide()
			var blank: Image = await _read("without" + suffix)
			puff.material_override = _edge_fx.burst_vapour
			puff.show()
			Engine.time_scale = speed
			paused = false
			if _compare_wake(now, legacy, blank, baseline, suffix):
				visible_pairs += 1
		u.check(visible_pairs > 0, "both materials visible during the burst")


func _compare_wake(
		now: Image, legacy: Image, blank: Image, baseline: Image, suffix: String
) -> bool:
	var h: int = blank.get_height()
	var w: int = blank.get_width()
	var centre: Vector2 = Vector2(w, h) * 0.5
	var drift: int = 0
	var light: int = 0
	var original: int = 0
	var count: int = 0
	var sight: int = 0
	for y in range(floori(h * 0.24), ceili(h * 0.81)):
		for x in range(floori(w * 0.31), ceili(w * 0.77)):
			var luma: float = blank.get_pixel(x, y).get_luminance()
			var diff: float = absf(now.get_pixel(x, y).get_luminance() - luma)
			drift += int(absf(baseline.get_pixel(x, y).get_luminance() - luma) > 0.007)
			original += int(absf(legacy.get_pixel(x, y).get_luminance() - luma) > 0.20)
			light += int(diff > 0.20)
			count += int(diff > 0.007)
			sight += int(diff > 0.035 and Vector2(x, y).distance_to(centre) < 0.044 * h)
	var key: String = "wake" + suffix
	u.data[key] = {
		"full": count, "bright": light, "legacy_bright": original, "sight": sight, "drift": drift
	}
	u.check(drift == 0, "stable smoke-free background " + key)
	u.check(sight < 0.00008 * h * h, "sight clear " + key)
	if original == 0 and count == 0:
		return false
	u.check(original > 0 and count > 0, "both materials visible " + key)
	u.check(light < original, "fewer harsh cells " + key)
	return original > 0 and count > 0
