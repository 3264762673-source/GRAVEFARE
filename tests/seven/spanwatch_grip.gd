extends "res://tests/induction/field_phone.gd"
## Drive the current GameRoot's live touch layer. Keep options in CHECK_OUT
## even if a developer inadvertently launches this with a regular HOME.

var _events: Array[Vector2i] = []
var _released: int = 0
var _page: Control
var _options: Node
var _down := Vector2i(1, 0)
var _over := Vector2i(1, 1)
var _abort := Vector2i(0, 1)
var _send := Vector2i(0, 0)
var _original_path: String


func _run() -> void:
	await _enter_phone()
	_options = game.settings
	_original_path = _options.path
	_options.path = u.out_dir.path_join("options.cfg")
	_options.set_value(&"touch_layout", {})
	_options.set_value(&"vibration", true)
	pad.capsule_hold.connect(_record)
	game.get_node("RelayCast").released.connect(func(_at: Vector3) -> void: _released += 1)
	await u.frames(2)
	await _zones()
	await _contact_roles()
	await _relay_cancellations()
	await _vibration()
	await _layout_menu()
	await _finish()
	_options.path = _original_path
	game.open_main_menu()
	await u.frames(3)
	if AudioServer.get_driver_name() == "Dummy":
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("SPANWATCH_GRIP_RESULT")


func _record(active: bool, cancelled: bool) -> void:
	_events.append(Vector2i(int(active), int(cancelled)))


func _click(item: Control) -> void:
	var p: Vector2 = item.get_global_rect().get_center()
	_tap(7, p, true)
	_tap(7, p, false)
	await u.frames(3)


func _zones() -> void:
	var deck: RefCounted = pad._grip
	var sample: Dictionary = {}
	for name: StringName in pad.SLOTS:
		var b: Button = pad.button(name)
		var zone: Rect2 = b.get_global_rect()
		var at: Vector2 = deck.centers[name]
		sample[name] = [at.x, at.y, zone.size.x]
		u.check(deck.safe.encloses(zone), "inside cutouts " + name)
		u.check(at.distance_to(zone.get_center()) < 1.0, "actual button centre " + name)
		u.check(b.focus_mode == Control.FOCUS_NONE, "never captures gameplay keys " + name)
		u.check(
				at.distance_to(pad.size * 0.5) > deck.radii[name] + pad.size.y * 0.09,
				"reticle clearance " + name
		)
		for other: StringName in pad.SLOTS:
			if name == other:
				continue
			var clearance: float = deck.radii[name] + deck.radii[other] + deck.GAP
			u.check(
					at.distance_to(deck.centers[other]) + 0.02 >= clearance,
					"touch spacing %s %s" % [name, other]
			)
	u.data["buttons"] = sample
	var turns: Array[float] = []
	for cutout: Vector4 in [Vector4(78, 0, 2, 24), Vector4(2, 0, 78, 24), Vector4.ZERO]:
		pad.safe_insets_override = cutout
		pad.refresh_layout()
		var at: Vector2 = pad.size * Vector2(0.55, 0.25)
		var dx := Vector2(deck.safe.size.x * 0.082, 0.0)
		_tap(4, at, true)
		_drag(4, at + dx, Vector2(90, 90))
		turns.append(intent.look.x)
		_tap(4, at + dx, false, true)
	u.check(
			turns[0] > 0.25 and absf(turns.max() - turns.min()) < 0.00001,
			"same fraction of cutout-safe width yields same rotation"
	)
	u.data["turns"] = turns
	pad.safe_insets_override = Vector4(68, 0, 68, 24)
	pad.refresh_layout()
	await u.frames(3)
	await u.screenshot("default_pad")


func _contact_roles() -> void:
	var left: Vector2 = pad._resting_stick_center()
	var fire: Vector2 = _point(&"fire")
	var blade: Vector2 = _point(&"melee")
	var edge := Vector2(0, -118)
	_tap(0, left, true)
	_drag(0, left + edge, edge)
	var side := _point(&"fire_left")
	u.check(side.y < left.y and is_equal_approx(side.x, left.x), "left trigger above movement")
	_tap(1, side, true)
	u.check(intent.fire and pad._stick_index == 0, "left trigger while moving")
	_tap(2, fire, true)
	_tap(1, side, false, true)
	u.check(intent.fire and intent.fire_pressed, "cancel only one of two triggers")
	_drag(2, blade, blade - fire)
	u.check(
			intent.fire and intent.look.length() > 0.1 and not intent.melee,
			"fire owns a contact crossing melee"
	)
	await u.frames(3)
	_tap(2, blade, false)
	u.check(intent.move.y > 0.8 and not intent.fire, "left hand survives a lifted trigger")
	_tap(2, blade, true)
	_drag(2, fire, fire - blade)
	u.check(
			intent.melee and intent.look.length() > 0.1 and not intent.fire,
			"blade owns one edge and the adjacent turning stroke"
	)
	await u.frames(2)
	u.check(not intent.melee and not intent.fire, "no repeated edge while held")
	_tap(2, fire, false)
	u.check(not intent.melee and not intent.fire_pressed, "no late edge on normal lift")
	_tap(3, _free, true)
	_drag(3, fire, fire - _free)
	u.check(not intent.fire and not intent.fire_pressed, "blank look never acquires the trigger")
	_tap(0, left + edge, false, true)
	var before: Vector2 = intent.look
	_drag(3, fire + Vector2(14, 0), Vector2(14, 0))
	u.check(
			intent.look.x > before.x and pad._stick_index == -1,
			"right thumb survives left cancellation"
	)
	_tap(3, fire, false, true)
	await u.frames(5)
	u.check(pad._contacts.is_empty(), "lift drains every finger")


func _relay_cancellations() -> void:
	pad.set_capsule_ready(true)
	var relay: Vector2 = _point(&"throw")
	var zone: Vector2 = pad._grip.cancel_center
	_events.clear()
	_tap(2, relay, true)
	_tap(2, relay, true)
	var prior: Vector2 = intent.look
	var ray: Vector2 = (zone - relay) * 0.125
	for step: int in 8:
		_drag(2, relay + ray * (step + 1), ray)
	_drag(2, zone + Vector2(3, 3), Vector2(3, 3))
	u.check(
			_events == [_down, _over] and intent.look.is_equal_approx(prior),
			"cancel keeps the aim"
	)
	await u.screenshot("cancel_zone")
	var saved: Vector2 = intent.look
	_drag(2, relay, relay - zone)
	u.check(intent.look.is_equal_approx(saved), "leaving cancel never replays a drag")
	var swivel: Vector2 = (zone - relay).orthogonal().normalized() * 45.0
	_drag(2, relay + swivel, swivel)
	u.check(intent.look.distance_to(saved) > 0.1, "turning resumes from the exit point")
	var aim: Vector2 = intent.look
	var diagonal: Vector2 = (zone - relay - swivel) / 8.0
	for step: int in 8:
		_drag(2, relay + swivel + (step + 1) * diagonal, diagonal)
	for step: int in 8:
		_drag(2, zone - (step + 1) * diagonal, -diagonal)
	u.check(intent.look.is_equal_approx(aim), "cancel from an adjusted aim keeps the new bearing")
	_drag(2, zone, zone - relay - swivel)
	_tap(2, zone, false)
	u.check(
			_events == [_down, _over, _down, _over, _down, _over, _abort],
			"exit, reenter, cancel"
	)
	_events.clear()
	for reason: int in [
		Node.NOTIFICATION_APPLICATION_FOCUS_OUT,
		Node.NOTIFICATION_APPLICATION_PAUSED,
		Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT,
	]:
		_tap(3, relay, true)
		pad.notification(reason)
		_drag(3, zone, zone - relay)
		_tap(3, relay, false)
		u.check(_events == [_down, _abort] and pad._contacts.is_empty(), "focus abort %d" % reason)
		_events.clear()
	_tap(2, relay, true)
	_tap(2, relay, false, true)
	u.check(_events == [_down, _abort], "OS cancellation suppresses release")
	_events.clear()
	_tap(2, relay, true)
	pad.safe_insets_override = Vector4(0, 0, 80, 26)
	_drag(2, pad.size - relay, Vector2(999, 999))
	u.check(
			pad._contacts.is_empty() and intent.look.is_zero_approx(),
			"a mirrored cutout does not turn the outgoing finger"
	)
	_tap(2, relay, false)
	u.check(_events == [_down, _abort], "flip without size change consumes no charge")
	_events.clear()
	pad.safe_insets_override = Vector4(68, 0, 68, 24)
	pad.refresh_layout()
	_tap(2, relay, true)
	game.pause()
	_tap(2, relay, false)
	u.check(_events == [_down, _abort], "pause releases the preview")
	game.resume()
	_events.clear()
	_tap(2, relay, true)
	pad.set_capsule_ready(false, 2.5)
	_tap(2, relay, false)
	_tap(2, relay, true)
	pad.set_capsule_ready(true)
	_tap(2, relay, false)
	u.check(_events == [_down, _abort], "cooldown cannot leave a delayed throw")
	_events.clear()
	await u.frames(4)


func _vibration() -> void:
	pad._next_pulse = 0
	pad.pulse_feedback(10, 0.32, 1)
	pad.pulse_feedback(33, 0.78, 9)
	pad.pulse_feedback(25, 0.60, 2)
	u.check(pad._pulse_priority == 9 and pad._pulse_length == 33, "strongest concurrent event")
	pad._flush_pulse()
	var next: int = pad._next_pulse
	pad.pulse_feedback(20, 0.7, 10)
	u.check(next >= Time.get_ticks_msec() + 95 and pad._pulse_priority == -1, "100 ms rate gate")
	pad._next_pulse = 0
	_options.set_value(&"vibration", false)
	pad.pulse_feedback(30, 1.0, 10)
	u.check(pad._pulse_priority == -1, "vibration switch")
	_options.set_value(&"flash_strength", 0.0)
	_options.set_value(&"impact_detail", false)
	u.check(
			_options.flash_strength == 0.0 and _options.camera_strength >= 0.0,
			"separate flash preference"
	)
	await u.frames(2)


func _layout_menu() -> void:
	game.pause()
	var settings: Control = game.pause_menu
	settings.open_settings()
	settings.select_tab(&"controls")
	await u.frames(4)
	var launcher: Button = settings._controls[&"touch_layout"]
	launcher.grab_focus()
	await u.frames(3)
	await u.screenshot("settings")
	await _click(launcher)
	_page = pad._layout_editor
	u.check(is_instance_valid(_page) and _page.is_visible_in_tree(), "touch opens settings page")
	if not is_instance_valid(_page):
		pad.open_layout()
		_page = pad._layout_editor
	if not is_instance_valid(_page):
		return
	var at: Vector2 = _page._grip.centers[&"fire"]
	await u.screenshot("layout")
	pad.safe_insets_override = Vector4(88, 0, 0, 22)
	_page._arrange()
	await u.frames(2)
	u.check(
			_page._header.get_global_rect().position.x > 88.0,
			"editor handles left cutout"
	)
	await u.screenshot("left_cutout")
	pad.safe_insets_override = Vector4(0, 0, 88, 22)
	_page._arrange()
	await u.frames(2)
	u.check(
			_page._header.get_global_rect().end.x < pad.size.x - 88.0,
			"editor handles right cutout"
	)
	await u.screenshot("right_cutout")
	pad.safe_insets_override = Vector4(68, 0, 68, 24)
	_page._arrange()
	await u.frames(2)
	u.check(
			_page._header.get_global_rect().end.x <= _page._grip.safe.end.x,
			"editor header clears the cutout"
	)
	await _click(_page.get_node("Dial/Column/Size/Less"))
	await _click(_page.get_node("Dial/Column/Opacity/Less"))
	await _click(_page.get_node("Header/Trace"))
	var motion := Vector2(24, -12)
	var screen: Vector2 = _page.get_node("Faces").get_global_transform_with_canvas() * at
	_tap(4, screen, true)
	_drag(4, screen + motion, motion)
	_tap(4, screen + motion, false)
	await u.frames(2)
	await u.screenshot("edited")
	var new_center: Vector2 = _page._grip.centers[&"fire"]
	u.check(new_center.distance_to(at) > 2.0, "touch repositions the selected action")
	u.check(_page._grip.trace and game.is_paused(), "preview can draw both thumbs while paused")
	var targets := {}
	for key: StringName in [&"quest", &"minimap"]:
		var transform: Transform2D = _page.get_node("Faces").get_global_transform_with_canvas()
		var origin_at: Vector2 = _page._grip.centers[key]
		var from := transform * origin_at
		var delta := Vector2(36, 18) if key == &"quest" else Vector2(-48, 0)
		_tap(5, from, true)
		_drag(5, from + delta, delta)
		_tap(5, from + delta, false)
		await _click(_page.get_node("Dial/Column/Size/Less"))
		targets[key] = _page._grip.rect(key)
		u.check(_page._selected == key and targets[key].get_center().distance_to(origin_at) > 10, "drag " + key)
	u.check(_options.touch_layout.is_empty(), "draft isolated until Apply")
	await _click(_page.get_node("Header/Apply"))
	u.check(not _page.visible and settings.settings_open(), "return to existing settings")
	_options.load_settings()
	game.resume()
	await u.frames(4)
	u.check(pad._grip.trace, "thumb trace saved")
	for key: StringName in targets:
		var item: Control = game.v2_hud._quest_tab if key == &"quest" else film.get_node("HudLayer/Minimap")
		var actual := item.get_global_rect()
		u.check(actual.position.distance_to(targets[key].position) < 1.0 and actual.size.distance_to(targets[key].size) < 1.0, "live frame matches editor " + key)
	u.check(_point(&"fire").distance_to(new_center) < 1.0, "saved position stable")
	u.check(absf(pad.button(&"fire").modulate.a - 0.95) < 0.01, "stored opacity")
	u.check(absf(pad._grip.scale_for(&"fire") - 0.95) < 0.01, "stored size")
	u.check(not _options.vibration and _options.flash_strength == 0.0, "feedback toggles persisted")
	u.check(
			not _options.impact_detail and not settings._controls[&"impact_detail"].button_pressed,
			"additional effects have their own switch"
	)
	var origin: Vector2 = pad._resting_stick_center()
	_tap(1, origin, true)
	_drag(1, origin + Vector2.UP * 42, Vector2.UP * 42)
	_tap(2, _point(&"melee"), true)
	await u.frames(3)
	await u.screenshot("thumbs")
	_tap(1, origin, false)
	_tap(2, _point(&"melee"), false)
	await u.frames(3)
	game.pause()
	settings.open_settings()
	pad.open_layout()
	await u.frames(3)
	await _click(_page.get_node("Header/Reset"))
	await _click(_page.get_node("Header/Cancel"))
	u.check(not _options.touch_layout.is_empty(), "Cancel discards a pending reset")
	pad.open_layout()
	await u.frames(3)
	await _click(_page.get_node("Header/Reset"))
	await _click(_page.get_node("Header/Apply"))
	game.resume()
	await u.frames(3)
	u.check(
			_options.touch_layout.is_empty()
			and not pad._grip.trace
			and _point(&"fire").distance_to(at) < 1.0,
			"factory layout restored"
	)


func _finish() -> void:
	pad.set_capsule_ready(true)
	var relay: Vector2 = _point(&"throw")
	if player.weapons.swinging:
		# Returning from a quick swing equips the previous weapon. A pending
		# preview belongs to the previous grip and cannot survive the switch.
		_events.clear()
		_tap(7, relay, true)
		for tick: int in 100:
			if not player.weapons.swinging:
				break
			await physics_frame
		_tap(7, relay, false)
		u.check(_events == [_down, _abort], "equipment handoff cancels held preview")
	await u.frames(3)
	_events.clear()
	u.check(_released == 0, "cancelled previews never release a Relay")
	_tap(7, relay, true)
	await u.frames(12)
	await u.screenshot("hold")
	_tap(7, relay, false)
	_tap(7, relay, false)
	u.check(_events == [_down, _send], "valid release commits exactly once")
	u.data["release"] = str(_events)
	await u.frames(12)
	u.check(_released == 1, "the game creates one real Relay")
	u.check(
			pad.button(&"throw").disabled and pad.button(&"throw").cooldown_ratio > 0.0,
			"charge meter displays the live cooldown"
	)
	await u.screenshot("cooldown")
