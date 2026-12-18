extends "res://tests/seven/sight_check.gd"
## Compare one real event against its own undecorated and full-glow frames.
## The existing HUD's pixel checks exercise both cracks, tooth and losses.

const CUE := Vector3(34.34, 0.19, 33.90)
const FRONT := Vector3(30.8, 0.02, 33.74)
const BEHIND := Vector3(41.66, 0.02, 34.30)
const FOUNDRY := Vector3(19.78735, 2.064405, 43.93699)
var _bank: Node3D
var _fx: Node
var _director: Node
var _tier: StringName
var _receipts: int
var _scans: int
var _releases: int
var _samples: Array[Dictionary] = []
var _slot: Node3D


func _run() -> void:
	var scratch: String = ProjectSettings.globalize_path("res://tmp/seven/cinder/")
	var home: String = OS.get_environment("HOME")
	if (
			DisplayServer.get_name() == "headless"
			or not (
					home.begins_with(scratch)
					and OS.get_user_data_dir().begins_with(home + "/")
			)
	):
		u = Util.new(self)
		u.check(false, "Render with a separate HOME under " + scratch)
		u.finish("CINDER_OVERLAP_RESULT")
		return
	await _enter_phone()
	_tier = StringName(_arg("tier", "high"))
	game.graphics.apply(_tier)
	_attach()
	_subscribe()
	await u.frames(5)
	await _shot("early", true, false, 1.0)
	await _shot("late", false, false, 1.0)
	await _shot("pier", false, true, 1.0)
	var gain: float = game.settings.volume[&"Master"]
	game.settings.set_volume(&"Master", 0.0)
	u.check(AudioServer.is_bus_mute(0), "master muted through the isolated settings")
	await _shot("silent", true, false, 0.0)
	game.settings.set_volume(&"Master", gain)
	await _pause_and_switch(false)
	await _pause_and_switch(true)
	if OS.get_cmdline_user_args().has("reload"):
		await _reload(1)
		await _reload(2)
	game.open_main_menu()
	await u.frames(3)
	u.check(_fx.stats().active == 0, "empty under title")
	u.check(_scans == _receipts and _scans == _releases, "no duplicate events")
	u.data["samples"] = _samples
	u.data["tier"] = _tier
	u.data["scans"] = _scans
	u.finish("CINDER_OVERLAP_RESULT")


func _attach() -> void:
	level = game.level
	player = game.player
	_hud = game.hud
	_readout = game.get_node("HudLayer/ImpactReadout")
	_post = game._v2_post_fx
	_relay = game.get_node("RelayCast")
	game.settings.impact_detail = true
	game.settings.vibration = false
	player.invulnerable = false
	level.get_node("Mission").set_physics_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	_bank = level.get_node("GreyBlast")
	_director = game.get_node("EffectsDirector")
	_fx = _director.get_node("ExplosionFX")
	_director.clear()
	u.check(_bank._current_tier == _tier and _bank._pair_frame == -1, "clean chapter and tier")


func _subscribe() -> void:
	var bus: Node = root.get_node("CombatEvents")
	bus.player_damaged.connect(func(_a: float, _p: Vector3, _s: StringName) -> void: _receipts += 1)
	bus.explosion.connect(func(_p: Vector3, _r: float) -> void: _releases += 1)
	_relay.scanned.connect(func(_p: Vector3, _t: Array[Node3D]) -> void: _scans += 1)


func _receipt(at: Vector3, first: bool, flash: float) -> void:
	_slot = _bank.slots[_fx._next]
	_fx._rng.seed = 240101
	var incoming: Vector3 = (
			player.global_position - player.global_basis.x
			+ player.global_basis.z * 0.35
	)
	var armor: float = player.armor
	var count: int = _receipts
	var previous: int = _scans
	var releases: int = _releases
	if first:
		player.take_damage(armor + 4.0, incoming, &"xeno")
	_relay._pulse(at)
	if not first:
		player.take_damage(armor + 4.0, incoming, &"xeno")
	u.check(
			_scans == previous + 1 and _releases == releases + 1 and _receipts == count + 1,
			"one of each event"
	)
	u.check(
			player.shell_broken and player.armor_loss == armor and player.health_loss == 4.0,
			"shell and HP"
	)
	u.check(_readout._shield_loss == armor and _readout._hp_loss == 4.0, "confirmed HUD losses")
	u.check(_slot.has_pulse() and _slot._drop > 0.0, "station contacts")
	u.check(_slot._halo == (0.25 if flash > 0.0 else 1.0), "single overlap")
	u.check(_slot._pulse.visible == (_tier != &"low" and flash > 0.0), "lamp budget")
	u.check(not _hud._arcs.is_empty() and _hud._arcs.back().crack > 0.0, "same-frame crack")


func _shot(tag: String, first: bool, rear: bool, flash: float) -> void:
	_director.clear()
	_restore()
	game.settings.flash_strength = flash
	game.settings.changed.emit(&"flash_strength")
	player.global_position = BEHIND if rear else FRONT
	player.velocity = Vector3.ZERO
	_face(CUE + Vector3(0.0, 0.57, -1.25 if rear else 1.15))
	await u.frames(42)
	_receipt(CUE, first, flash)
	u.check(_slot._wall, tag + " pier")
	_slot.set_process(false)
	await _capture_break(tag)
	if not rear and flash > 0.0:
		await _compare_crack(tag)
	# Pause retires transient HUD cues. Use the stable scene for the world
	# measurements only, after the live composite and direction were tested.
	paused = true
	await RenderingServer.frame_post_draw
	var center: Vector2 = _project(CUE)
	for age: float in [0.0, 0.086, 0.6]:
		await _measure_glow(tag, age, center)
	if not rear and flash > 0.0:
		await _floor_patch(tag)
	paused = false
	_director.clear()


func _project(p: Vector3) -> Vector2:
	return player.camera.unproject_position(p) * Vector2(root.size) / root.get_visible_rect().size


func _compare_crack(tag: String) -> void:
	var arc: Dictionary = _hud._arcs.back()
	var heading: float = Bearing.bearing(player.camera.global_basis.z, arc.dir)
	var view: Vector2 = _readout.size
	var reach: float = Bearing.radius_for(
			view,
			heading,
			_hud._bearing_clearance,
			_hud._stick_clearance
	)
	var drift: float = (1.0 - float(arc.left) / arc.duration) * 18.0 * _hud._motion_scale
	var tip: Vector2 = (
			(view * 0.5 + Vector2.from_angle(heading) * (reach - drift)) * Vector2(root.size)
			/ view
	)
	var sources: Array[Node] = [_hud, _readout, player]
	var flags: Array[Vector2i] = []
	for source: Node in sources:
		flags.append(Vector2i(int(source.is_processing()), int(source.is_physics_processing())))
		source.set_process(false)
		source.set_physics_process(false)
	_slot._draw_at(0.086)
	await _capture_break(tag + "_roll")
	var image: Image = Image.load_from_file(u.out_dir.path_join(tag + "_roll_fracture.png"))
	var kept: float = _slot._halo
	_slot._apply_halo(1.0)
	var full: Image = await _image()
	_slot._apply_halo(kept)
	if tag == "early":
		u.check(
				full.save_png(u.out_dir.path_join("early_roll_before.png")) == OK,
				"unattenuated overlay"
		)
	for i: int in sources.size():
		sources[i].set_process(bool(flags[i].x))
		sources[i].set_physics_process(bool(flags[i].y))
	var relief: float = _window(image, full, tip, 0.0, 34.0)
	u.data[tag + "_tip"] = relief
	u.check(relief > 0.5, tag + " lower glare around the real bearing")


func _measure_glow(tag: String, age: float, center: Vector2) -> void:
	_slot._draw_at(age)
	var now: Image = await _image()
	var row: Dictionary = {
		"tag": tag,
		"age": age,
		"halo": _slot._halo,
		"energy": _slot._pulse.light_energy,
	}
	var weight: float = _slot._halo
	_slot._apply_halo(1.0)
	var base: Image = await _image()
	_slot._apply_halo(weight)
	_slot.hide()
	var off: Image = await _image()
	_slot.show()
	row["halo_delta"] = _window(now, base, center, 15.0, 102.0)
	row["core"] = _window(off, now, center, 0.0, 6.0)
	row["old_core"] = _window(off, base, center, 0.0, 6.0)
	row["warmth"] = _window(off, now, center, 15.0, 102.0)
	row["old"] = _window(off, base, center, 15.0, 102.0)
	_samples.append(row)
	if tag == "pier":
		u.check(row.core < 1.0, "pier occludes the centre")
	elif tag == "silent" or age == 0.6:
		u.check(row.energy == 0.0 and row.halo_delta < 1.0, "muted or cold response unchanged")
	elif age == 0.0:
		u.check(row.core > 100.0 and row.core > row.old_core * 0.95, "preserved physical centre")
		u.check(row.old - row.warmth > 1.0, "reduced light outside the centre")
	else:
		u.check(row.old - row.warmth > 2.0, "less decorative glare on the roll")


func _floor_patch(tag: String) -> void:
	_slot._draw_at(0.0)
	_slot._sheet.hide()
	_slot._pulse.hide()
	var centre: Vector2 = _project(CUE - Vector3.UP * (_slot._drop - 0.026))
	var normal: Image = await _image()
	var saved: float = _slot._halo
	_slot._apply_halo(0.25)
	_slot._pulse.hide()
	var reduced: Image = await _image()
	_slot._apply_halo(saved)
	_slot._pulse.hide()
	_slot._contact.hide()
	var off: Image = await _image()
	_slot._sheet.show()
	var a: float = _window(off, normal, centre, 0.0, 7.0)
	var b: float = _window(off, reduced, centre, 0.0, 7.0)
	u.data[tag + "_floor"] = [a, b]
	u.check(a > 1.0 and absf(a - b) < 1.0, "preserve the deck patch")


func _image() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _window(a: Image, b: Image, c: Vector2, r0: float, r1: float) -> float:
	var sum: float = 0.0
	var count: int = 0
	for y: int in range(maxi(0, floori(c.y - r1)), mini(a.get_height(), ceili(c.y + r1))):
		for x: int in range(maxi(0, floori(c.x - r1)), mini(a.get_width(), ceili(c.x + r1))):
			var radius: float = Vector2(x, y).distance_to(c)
			if radius < r0 or radius > r1:
				continue
			var delta: Color = b.get_pixel(x, y) - a.get_pixel(x, y)
			sum += maxf(0.0, delta.get_luminance() * 255.0)
			count += 1
	return sum / maxf(count, 1.0)


func _pause_and_switch(mute: bool) -> void:
	_director.clear()
	game.settings.flash_strength = 1.0
	game.settings.changed.emit(&"flash_strength")
	_restore()
	await u.frames(38)
	_receipt(CUE, false, 1.0)
	game.pause()
	var before: float = _slot._age
	await u.frames(5)
	u.check(
			paused and _slot._age == before and _bank._pair_frame == -1,
			"pause clears pending and holds age"
	)
	u.check(_hud._arcs.is_empty() and _readout._crack == 0.0, "interrupt clears HUD")
	if mute:
		var energy: float = _slot._pulse.light_energy
		var burst: Vector4 = _slot.cloud.get_shader_parameter(&"burst")
		game.settings.set_value(&"flash_strength", 0.38)
		u.check(
				is_equal_approx(_slot._pulse.light_energy, energy * 0.38),
				"reduce current lamp once"
		)
		game.settings.set_value(&"flash_strength", 0.0)
		var ink: Vector3 = _slot.cloud.get_shader_parameter(&"pulse")
		u.check(ink.x == 0.0 and ink.z == 1.0, "mute without clearing smoke")
		u.check(not _slot._pulse.visible and _slot._pulse.light_energy == 0.0, "no queued lamp")
		u.check(burst == _slot.cloud.get_shader_parameter(&"burst"), "mute on the held sample")
		game.settings.set_value(&"flash_strength", 1.0)
		u.check(_slot._flash == 0.0 and _slot._pulse.light_energy == 0.0, "no replay on restore")
	var rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(rig)
	rig.get_node("Camera").make_current()
	await RenderingServer.frame_post_draw
	u.check(
			_slot._halo == 1.0
			and not RenderingServer.frame_pre_draw.is_connected(_slot._check_eye),
			"paused camera handoff"
	)
	if mute:
		u.check(_slot._pulse.light_energy == 0.0, "new eye cannot restore muted energy")
	player.camera.make_current()
	rig.queue_free()
	game.resume()
	# Four physics ticks can all precede the first resumed draw at 15 Hz.
	# Sample the effect clock at the presentation boundary.
	var tick: int = Engine.get_physics_frames()
	var update: int = Engine.get_process_frames()
	await u.frames(4)
	u.data["resume_probe"] = {
		"ticks": Engine.get_physics_frames() - tick,
		"updates_before_draw": Engine.get_process_frames() - update,
		"age_before_draw": _slot._age,
	}
	await RenderingServer.frame_post_draw
	u.data["resume_probe"]["age_after_draw"] = _slot._age
	u.check(_slot._age > before and _slot._halo == 1.0, "resume without replay")


func _reload(chapter: int) -> void:
	_director.clear()
	_restore()
	await u.frames(42)
	_receipt(CUE, chapter == 1, 1.0)
	var old: WeakRef = weakref(_bank)
	var watcher: Callable = _slot._check_eye
	if chapter == 1:
		game.restart_level()
	else:
		game.start_induction(2)
	level = game.level
	film = level.get_node("Orders")
	for frame: int in 450:
		await process_frame
		film.skip()
		if not film.active:
			break
	await u.frames(55)
	u.check(old.get_ref() == null and not watcher.is_valid(), "old receivers and camera hook freed")
	_attach()
	for jet: Node3D in _bank.slots:
		u.check(
				jet._halo == 1.0 and not jet.has_pulse() and not jet._pulse.visible,
				"clean handover"
		)
	if chapter == 2:
		_face(FOUNDRY + Vector3.UP * 0.8)
		await u.frames(5)
		_receipt(FOUNDRY, false, 1.0)
		await _capture_break("foundry")
