extends "res://tests/v2/v2_light_probe.gd"
## Test slot isolation and actual world contact, then inspect a single
## release around the east foot of the first playable station pier.

const RESULT := "SPANWATCH_PULSE_RESULT"
const ANCHOR := Vector3(36.48, 0.19, 36.77)
const EYES: Dictionary[String, Vector3] = {
	"front": Vector3(35.98, 1.64, 41.63),
	"behind": Vector3(35.76, 1.63, 31.13),
	"side": Vector3(40.72, 1.64, 38.07),
	"close": Vector3(36.46, 1.61, 38.13),
	"distant": Vector3(23.61, 1.64, 38.02),
}

var _bank: Node3D
var _lens: Camera3D
var _rows: Array[Dictionary] = []
var _radius: float


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/pulse/review")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	var stage: Node3D = load("res://tests/seven/pulse_receivers.tscn").instantiate()
	root.add_child(stage)
	_bank = stage.get_node("GreyBlast")
	await u.frames(4)
	await _exercise()
	stage.free()
	if DisplayServer.get_name() != "headless":
		await _station()
	u.data["samples"] = _rows
	u.finish(RESULT)


func _exercise() -> void:
	var a: Node3D = _bank.slots[0]
	var b: Node3D = _bank.slots[1]
	var at := Vector3(0.0, 0.19, 0.0)
	u.check(_bank.slots.size() == 3, "bounded pool")
	u.check(a._contact.multimesh != b._contact.multimesh, "local contact buffers")
	u.check(a._salt != b._salt, "local response clocks")
	_bank._quality(&"high", 1.0)
	_bank.prime_pulse(at)
	b.play(at + Vector3.RIGHT, 3.5, 1.1, 0.34, 14)
	u.check(not b.has_pulse(), "unrelated release kept")
	a.play(at, 3.5, 1.1, 0.34, 16)
	u.check(a.has_pulse() and a._pulse.visible, "first glint and nearby reflection")
	u.check(absf(a._drop - at.y) < 0.02 and a._wall, "floor and pier found")
	u.check(a._contact.multimesh.visible_instance_count == 2, "one contact pair")
	b.play(at, 3.5, 1.1, 0.34, 24)
	u.check(not b.has_pulse(), "one-shot request consumed")
	_bank.prime_pulse(at)
	b.play(at, 3.5, 1.1, 0.34, 31)
	u.check(not a._pulse.visible and b._pulse.visible, "overlapping lights merged")
	_bank._quality(&"low", 0.5)
	u.check(not b._pulse.visible and b._contact.visible, "low tier keeps surface cue")
	u.check(b._sheet.mesh == b.low_mesh, "low mesh while active")
	_bank.pulse_enabled = false
	u.check(not a.visible and not b.visible, "off retires active additions")
	_bank.prime_pulse(at)
	a.play(at, 3.5, 1.1, 0.34, 17)
	u.check(not a.has_pulse() and not a._contact.visible, "off restores previous effect")
	a._process(0.75)
	u.check(not a.is_active(), "previous lifetime")
	_bank.pulse_enabled = true
	_bank.prime_pulse(at)
	var request_frame: int = Engine.get_process_frames()
	while request_frame == Engine.get_process_frames():
		await process_frame
	a.play(at, 3.5, 1.1, 0.34, 17)
	u.check(not a.has_pulse(), "unused tag expires")
	_bank._quality(&"high", 1.0)
	for hz: int in [30, 60, 120]:
		_bank.prime_pulse(at, 0.0)
		a.play(at, 3.5, 1.1, 0.34, 126)
		u.check(a.has_pulse() and not a._pulse.visible, "flashes disabled")
		a.set_speed(0.0)
		a._process(0.11)
		u.check(a._age == 0.0, "presentation hold")
		a.set_speed(1.0)
		var dt: float = 1.0 / hz
		for tick: int in roundi(1.5 * hz) - 1:
			a._process(dt)
		u.check(a.has_pulse() and absf(a._age + dt - 1.5) < 0.001, "tail " + str(hz))
		a._process(dt * 1.01)
		u.check(not a.visible and not a.is_processing(), "retired " + str(hz))
	var airborne := Vector3(12.0, 2.0, 12.0)
	_bank.prime_pulse(airborne)
	a.play(airborne, 3.5, 1.1, 0.34, 126)
	u.check(a._drop < 0.0 and not a._contact.visible, "no unsupported mark in air")
	a.stop()


func _station() -> void:
	await u.enter_main(false)
	game = u.game_root()
	for tick: int in 1000:
		if not game.boot_loading():
			break
		await process_frame
	var tier: StringName = &"low" if OS.get_cmdline_user_args().has("low") else &"high"
	var previous: StringName = game.graphics.setting
	game.graphics.apply(tier)
	game.start_induction(1)
	var level: Node3D = game.level
	var film: Node = level.get_node("Orders")
	for tick: int in 300:
		await process_frame
		film.skip()
		if not film.active:
			break
	u.check(not film.active, "station open")
	u.data["tier"] = tier
	u.data["device"] = RenderingServer.get_video_adapter_name()
	u.data["size"] = str(root.size)
	_bank = level.get_node("GreyBlast")
	_radius = game.get_node("RelayCast/Lumen").reveal_radius
	u.data["radius"] = _radius
	u.check(_bank._primed and not _bank.get_node("Proof").visible, "pool prewarmed")
	game._set_gameplay_hud_visible(false)
	game._set_gameplay_blocked(true)
	var rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(rig)
	_lens = rig.get_node("Camera")
	_lens.fov = 61.0
	_lens.make_current()
	paused = true
	var fx: Node3D = game.get_node("EffectsDirector/ExplosionFX")
	fx.clear()
	var index: int = fx._next
	var slot: Node3D = _bank.slots[index]
	_bank.prime_pulse(ANCHOR)
	fx.play(ANCHOR, _radius)
	u.check(fx.stats().active == 1 and slot.has_pulse(), "one pooled event")
	u.check(slot._wall and slot._drop >= 0.0, "actual pier and paving")
	slot._turn = 0.317
	slot.set_process(false)
	for angle: String in EYES:
		await _view(slot, angle)
	var front: Dictionary
	var behind: Dictionary
	for row: Dictionary in _rows:
		if row.age == 0.0:
			if row.angle == "front":
				front = row
			elif row.angle == "behind":
				behind = row
	u.check(front.sight > 10.0, "visible source in front")
	u.check(behind.sight < front.sight * 0.25, "source hidden by the pier")
	u.check(behind.changed > 0.0, "local response seen around the corner")
	fx.clear()
	if OS.get_cmdline_user_args().has("timed"):
		await _profile()
		fx.clear()
	u.check(fx.stats().active == 0 and not slot._contact.visible, "pool cleared")
	game.open_main_menu()
	game.graphics.apply(previous)
	await u.frames(6)


func _view(slot: Node3D, angle: String) -> void:
	_lens.look_at_from_position(EYES[angle], ANCHOR + Vector3.UP * 0.44, Vector3.UP)
	slot.hide()
	await u.frames(4)
	var base: Image = await _grab(angle + "_off")
	slot.show()
	var samples: Array[float] = [0.0, 0.081, 0.224, 0.61]
	if angle == "front":
		samples.assign([0.0, 0.028, 0.081, 0.14, 0.224, 0.45, 0.61, 1.12, 1.48])
	for age: float in samples:
		slot._draw_at(age)
		var key: String = "%s_%04d" % [angle, roundi(1000.0 * age)]
		var live: Image = await _grab(key)
		var lamps: Array = _lights_in_view(_lens)
		var delta: Dictionary = _coverage(base, live)
		delta.merge({ "angle": angle, "age": age, "lights": lamps[0] })
		_rows.append(delta)
		u.check(lamps[0] < lamps[2], key + " light budget")
		u.check(delta.clipped < 0.03, key + " no full screen wash")
		if is_equal_approx(age, 0.224):
			slot._sheet.hide()
			await RenderingServer.frame_post_draw
			var empty: Image = root.get_texture().get_image()
			slot._sheet.show()
			var plume: Dictionary = _coverage(empty, live)
			delta["sight"] = plume.sight
			u.check(plume.sight < 2.0, key + " clear central eighteen percent")


func _grab(tag: String) -> Image:
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	u.check(image.save_png(u.out_dir.path_join(tag + ".png")) == OK, "recorded " + tag)
	return image


func _coverage(before: Image, after: Image) -> Dictionary:
	var changed: int = 0
	var clipped: int = 0
	var count: int = 0
	var samples: int = 0
	var centre: float = 0.0
	var screen := Vector2(after.get_size())
	for y: int in range(0, after.get_height(), 3):
		for x: int in range(0, after.get_width(), 3):
			var colour: Color = after.get_pixel(x, y)
			var delta: Color = colour - before.get_pixel(x, y)
			var change: float = (absf(delta.r) + absf(delta.g) + absf(delta.b)) * 85.0
			changed += int(change > 10.0)
			clipped += int(minf(minf(colour.r, colour.g), colour.b) > 0.976)
			count += 1
			if (Vector2(x, y) - screen * 0.5).length() < screen.y * 0.09:
				centre += change
				samples += 1
	return {
		"changed": float(changed) / count,
		"clipped": float(clipped) / count,
		"sight": centre / maxf(1.0, samples),
	}


## Alternate off, one and three at the same close position. Advance the
## dense first 400 ms repeatedly without image readback or a frame cap.
func _profile() -> void:
	u.check(not OS.get_cmdline_args().has("--fixed-fps"), "unfixed renderer clock")
	var cap: int = Engine.max_fps
	Engine.max_fps = 0
	var timings: Array[Dictionary] = []
	_lens.look_at_from_position(EYES.close, ANCHOR + Vector3.UP * 0.44, Vector3.UP)
	for i: int in 3:
		var point: Vector3 = ANCHOR + Vector3.RIGHT * (i - 1) * 0.32
		var jet: Node3D = _bank.slots[i]
		_bank.prime_pulse(point)
		jet.play(point, _radius, 1.1, 0.34, 17419 + i * 199)
		jet.set_process(false)
	for count: int in [0, 1, 3, 3, 1, 0]:
		var frames: Array[float] = []
		var max_draws: int = 0
		var max_triangles: int = 0
		var last: int = Time.get_ticks_usec()
		for i: int in 3:
			_bank.slots[i].visible = i >= 3 - count
		for tick: int in 168:
			for i: int in range(3 - count, 3):
				_bank.slots[i]._draw_at(float(tick % 24) / 60.0)
			await RenderingServer.frame_post_draw
			var now: int = Time.get_ticks_usec()
			if tick >= 24:
				frames.append((now - last) * 0.001)
				max_draws = maxi(
						max_draws,
						root.get_render_info(
								Viewport.RENDER_INFO_TYPE_VISIBLE,
								Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
						)
				)
				max_triangles = maxi(
						max_triangles,
						root.get_render_info(
								Viewport.RENDER_INFO_TYPE_VISIBLE,
								Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME
						)
				)
			last = now
		frames.sort()
		timings.append(
				{
					"active": count,
					"draws": max_draws,
					"primitives": max_triangles,
					"p50_ms": frames[ceili(0.50 * frames.size()) - 1],
					"p95_ms": frames[ceili(0.95 * frames.size()) - 1],
					"p99_ms": frames[ceili(0.99 * frames.size()) - 1],
				}
		)
	Engine.max_fps = cap
	u.data["timings"] = timings
