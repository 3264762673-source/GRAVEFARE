extends "res://tests/induction/field_touch.gd"
## Render-only HUD fixture. Stop wave progression after each opening and stage
## real mission targets at fixed camera positions. For complete runs see
## field_through.gd. Use marker=baseline only on a checkout before the change.

const TAG: String = "FIELD_MARKERS_RESULT"
const SOURCE: String = "res://game/greyline/wayfinding/route_tag.gd"
var _ticket: Script
var _touch: bool
var _hud: Control
var _frames: Dictionary = {}
var _samples: int = 0
var _time_us: int = 0


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/needle/default")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	if DisplayServer.get_name() == "headless":
		u.check(false, "a rendered canvas is required")
		u.finish(TAG)
		return
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	game.settings.can_save = false
	# The second valve now waits for a deferred ticket. Use the same
	# isolated approval as the five-stop route and never touch the Host.
	await load("res://tests/seven/night_ticket.gd").open(game)
	for tick in 800:
		if not game.boot_loading():
			break
		await process_frame
	if _arg("marker", "candidate") != "baseline":
		_ticket = load(SOURCE)
		u.check(_ticket != null, "loaded the field renderer")
	_touch = _arg("touch", "on") == "on"
	pad = game.touch
	pad.force_visible = _touch
	if _arg("notch", "off") == "on":
		pad.safe_insets_override = Vector4(68, 0, 68, 24)
	_hud = game.hud
	objective = game.objective
	await _start(1)
	await _belfry()
	await _start(2)
	await _foundry()
	await _enter(false)
	await u.frames(8)
	u.check(not _hud.field_mode and not player.field_mode, "campaign restores classic HUD")
	await u.screenshot("legacy")
	u.data["views"] = _frames
	u.data["anchors"] = _samples
	u.data["mean_us"] = snappedf(float(_time_us) / maxi(1, _samples), 0.01)
	u.finish(TAG)


func _start(chapter: int) -> void:
	game.start_induction(chapter)
	level = game.level
	mission = level.get_node("Mission")
	film = level.get_node("Orders")
	player = game.player
	intent = player.intent
	await u.frames(30)
	for tick in 90:
		film.skip()
		if not film.active:
			break
		await process_frame
	mission.set_physics_process(false)
	player.invulnerable = true
	await u.frames(8)
	u.check(not paused and not film.active, "opening skipped")
	u.check(_hud.field_mode and _hud.is_touch_mode() == _touch, "correct input layout")
	if _ticket != null:
		var f: Font = _hud.marker.get_theme_font(&"font", &"HudObjective")
		var letters: int = _ticket.LETTERS
		var width: float = f.get_string_size("88 m", HORIZONTAL_ALIGNMENT_LEFT, -1, letters).x
		var visible_size: float = letters * root.size.x / _hud.size.x
		u.check(width <= 68.0 and visible_size >= 12.0, "readable distance fits ticket")
		for c: String in "0123456789 m":
			u.check(f.has_char(c.unicode_at(0)), "font glyph " + c)
		u.data["type"] = [letters, width, visible_size]


func _belfry() -> void:
	await _view("entry", &"track")
	var p: Vector3 = objective.target_position()
	var eye: Vector3 = player.eye_position()
	_face(p)
	await _view("center", &"track")
	_face(eye + (eye - p))
	await _view("behind", &"track")
	if _ticket != null:
		u.check(_hud.edge_arrow.get_meta(&"direction").y > 0.98, "directly behind points down")
		var rear: Vector2 = _hud.edge_arrow.get_meta(&"position")
		u.check(absf(rear.x - _hud.size.x * 0.5) < 2.0, "rear bearing centred")
	for s: int in [-1, 1]:
		_face(eye + (p - eye).rotated(Vector3.UP, s * PI * 0.59))
		await _view("side_%d" % s, &"track")
	_sweep("rest")
	if _touch:
		var start := Vector2(300, 350)
		_tap(0, start, true)
		_drag(0, start - Vector2(0, 85), Vector2(0, -85))
		await u.frames(2)
		u.check(pad._stick_index == 0, "active floating stick")
		await _view("moving", &"track")
		_sweep("live")
		_tap(0, start, false)
		await u.frames(3)
	mission.gallery_entered = true
	for segment: StringName in [&"gallery", &"gallery2", &"gallery3", &"bridgehead"]:
		mission.spawned_segments[segment] = true
	mission.lever.set_enabled(true)
	film.restore(4)
	await _teleport(LEVER_STAND, mission.lever.global_position + Vector3.UP * 1.3)
	await _view("lever", &"lever")
	_sweep("prompt")
	mission.lever.set_enabled(false)
	mission.phase = &"bridge"
	film.restore(5)
	await _view("bridge", &"span")
	mission._returning = true
	await _view("return", &"track")
	mission._returning = false
	mission.phase = &"relay"
	film.restore(7)
	await _teleport(RELAY_STAND, mission.relay.global_position + Vector3.UP * 1.3)
	await _view("relay", &"relay")
	mission.relay.started = true
	mission.relay.set_state(0.56, false)
	mission.phase = &"hold"
	mission.relay_progress = 0.56
	film.restore(8)
	await _view("hold", &"hold")
	game.v2_hud.show_streak(10)
	await _view("streak", &"hold")
	u.data["streak"] = game.v2_hud.streak_text()
	_sweep("streak")
	game.v2_hud._hide_streak()
	mission.relay.set_state(1.0, false)
	mission.phase = &"bell"
	film.restore(9)
	await _view("bell", &"bell")
	mission.phase = &"clear"
	var foe: Node3D = mission._spawn_enemy(Vector3(30, 0, 18.2), &"xeno", &"bank", false)
	_face(foe.aim_point())
	film.restore(10)
	await _view("threat", &"threat")
	mission.phase = &"exit"
	film.restore(11)
	await _teleport(Vector3(30, 0, 40), mission.back_door.aim_point())
	await _view("back_door", &"gate")


func _foundry() -> void:
	await _view("fork", &"")
	await _teleport(Vector3(27, 4.35, 46), Vector3(34, 6.6, 46))
	await _view("ramp", &"span")
	await _teleport(Vector3(34, 5, 40), Vector3(34, 6.6, 14))
	await _view("turn", &"track")
	await _teleport(Vector3(27, 5, 13.5), Vector3(27, 6.55, 9.9))
	await _view("upper", &"wheel")
	await _teleport(Vector3(11, 0, 7), Vector3(4.5, 1.66, 7))
	await _view("mouth", &"track")
	await _teleport(Vector3(4.5, 0, 3.1), Vector3(4.5, 1.6, 1.6))
	await _view("lower", &"wheel")
	u.check(mission.valves[&"low"].interact(player), "valve accepts real interaction")
	if mission.active_valve == &"low":
		mission._update_valve(mission._active_valve_seconds * 0.45)
		await _view("turning", &"wheel")
		u.check(is_equal_approx(objective.progress, 0.45), "marker uses actual progress")
		mission._update_valve(mission._active_valve_seconds * 0.60)
		await _view("pump_exit", &"track")
		mission._shut_valve(&"high")
		u.check(mission.gate_held and mission.core_state == &"hot", "second valve holds for approval")
		for frame in 120:
			await process_frame
			if not mission.gate_held and mission.core_state == &"cooling":
				break
		u.check(film.active and mission.core_state == &"cooling", "route admitted")
		mission._advance_machines(mission._film_time + mission.core_cool_seconds + 0.3)
		mission._advance_machines(mission._film_time + mission.door_seconds + 0.1)
		u.check(mission.core_door.is_open() and mission.core_state == &"open", "door at terminus")
		for frame in 120:
			if not film.active:
				break
			film.skip()
			await process_frame
		u.check(not film.active and not paused, "back in control")
		film.restore(23)
		await _teleport(Vector3(18.0, 0.0, 18.2), Vector3(18.0, 1.4, 12.0))
		await _view("terminus", &"gate")


func _view(label: String, expected: StringName) -> void:
	await u.frames(7)
	var path: String = await u.screenshot(label)
	u.check(FileAccess.file_exists(path), label + " frame")
	var state: Dictionary = _hud.objective_screen_state()
	var arrow: Control = _hud.edge_arrow
	var shown: bool = arrow.get_meta(&"shown", false)
	u.check(shown == (state.has_target and not state.on_screen), label + " indicator mode")
	u.check(state.has_target == (expected != &""), label + " target")
	if not state.has_target:
		return
	var f: float = player.global_position.distance_to(objective.target_position())
	u.check(is_equal_approx(state.distance, f), label + " measured distance")
	var sample: Dictionary = {
		"step": objective.step_id,
		"target": objective.target.name,
		"metres": roundi(f),
		"point": state.point,
		"edge": shown,
		"size": _hud.size,
		"progress": objective.progress,
	}
	_frames[label] = sample
	if _ticket == null:
		return
	var kind: StringName = _ticket.symbol(objective.target, objective.step_id)
	u.check(kind == expected, label + " glyph " + String(kind))
	var at: Vector2 = (
			arrow.get_meta(&"position") if shown
			else _ticket.anchor(
					_hud,
					state,
					state.point,
					kind
			)
	)
	sample["at"] = [at.x, at.y]
	sample["glyph"] = kind
	u.check(_ticket_clear(at, _obstacles()), label + " outside protected areas")
	if not shown:
		u.check(at.distance_to(state.point) > 73.0, label + " leaves projected object clear")
		return
	var dir: Vector2 = arrow.get_meta(&"direction")
	u.check(dir.is_normalized(), label + " unit edge bearing")
	if absf(dir.x) > 0.5:
		u.check((at.x - _hud.size.x * 0.5) * dir.x > 0.0, label + " correct side")


func _obstacles() -> Array[Rect2]:
	var mid: Vector2 = _hud.size * 0.5
	var boxes: Array[Rect2] = [Rect2(mid - Vector2(63, 63), Vector2(126, 126))]
	for c: Control in [
		_hud.prompt_label,
		_hud.notice_card,
		game.v2_hud._objective_zone,
		game.v2_hud._streak_label,
		game.v2_hud._vitals_zone,
		game.v2_hud._ammo_zone,
		film.get_node("HudLayer/Guidance/Bar"),
	]:
		if c.is_visible_in_tree():
			boxes.append(c.get_global_rect())
	if _touch:
		for key: StringName in pad.SLOTS:
			boxes.append(pad.button(key).get_global_rect())
		boxes.append(pad.pause_button().get_global_rect())
		var active: bool = pad._stick_index >= 0
		var at: Vector2 = pad._stick_origin if active else pad._resting_stick_center()
		var radius: float = pad.stick_radius + (34.0 if active else 0.0)
		boxes.append(Rect2(at - Vector2.ONE * radius, Vector2.ONE * radius * 2.0))
	return boxes


func _ticket_clear(at: Vector2, boxes: Array[Rect2]) -> bool:
	if not at.is_finite():
		return false
	var rect := Rect2(at - Vector2.ONE * 61.0, Vector2.ONE * 122.0)
	var safe: Vector4 = pad.safe_insets()
	var margin := Vector2(safe.x, safe.y)
	var available := Rect2(margin, _hud.size - margin - Vector2(safe.z, safe.w))
	if not available.encloses(rect):
		return false
	for box: Rect2 in boxes:
		if rect.intersects(box):
			return false
	return true


func _sweep(label: String) -> void:
	if _ticket == null:
		return
	var view: Vector2 = _hud.size
	var boxes: Array[Rect2] = _obstacles()
	var errors: int = 0
	var state: Dictionary = { "on_screen": true, "point": Vector2.ZERO, "distance": 12.0 }
	# These are unrelated camera poses in a single process frame. Never
	# reuse one target's easing history or cached projection for another.
	for i: int in 153:
		_hud._field_ticket.reset()
		state.point = Vector2((i % 17 + 0.5) / 17.0, (floori(i / 17.0) + 0.5) / 9.0) * view
		var us: int = Time.get_ticks_usec()
		var p: Vector2 = _ticket.anchor(_hud, state, state.point, &"track")
		_time_us += Time.get_ticks_usec() - us
		_samples += 1
		if not _ticket_clear(p, boxes) or p.distance_to(state.point) < 74.0:
			errors += 1
	u.check(errors == 0, "%s projection collisions %d" % [label, errors])
	errors = 0
	state.on_screen = false
	for i: int in 120:
		_hud._field_ticket.reset()
		var dir: Vector2 = Vector2.from_angle(TAU * i / 120.0)
		state.dir = dir
		var half: Vector2 = view * 0.5 - Vector2(72, 72)
		var ray: float = minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
		var preferred: Vector2 = view * 0.5 + dir * ray
		if _touch:
			preferred = _hud._field_arrow_position(preferred, view)
		var us: int = Time.get_ticks_usec()
		var p: Vector2 = _ticket.anchor(_hud, state, preferred, &"wheel")
		_time_us += Time.get_ticks_usec() - us
		_samples += 1
		if (
				not _ticket_clear(p, boxes)
				or (absf(dir.x) > 0.5 and (p.x - view.x * 0.5) * dir.x <= 0.0)
		):
			errors += 1
	_hud._field_ticket.reset()
	u.check(errors == 0, "%s bearing collisions %d" % [label, errors])
