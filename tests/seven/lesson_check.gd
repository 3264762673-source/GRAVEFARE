extends "res://tests/induction/field_phone.gd"
## Rendered phone rehearsal. Chapter one steps to the requested lesson so the
## exact same touch sequence can be replayed on different displays. Chapter two
## positions the player at a real valve, then lets the mission own its progress.

const MARKER: String = "SEVEN_LESSON_RESULT"

var _guide: Control
var _hint: Label
var _echoes: int = 0


func _run() -> void:
	if DisplayServer.get_name() == "headless" or OS.get_environment("CHECK_OUT").is_empty():
		push_error("Supply CHECK_OUT and a rendered viewport")
		quit(2)
		return
	await _enter_phone()
	_guide = film.get_node("HudLayer/Guidance")
	_hint = _guide.get_node("Bar/Hint")
	var tier := StringName(_arg("quality", "high"))
	game.get_node("EffectsDirector").set_quality(tier)
	game.get_node("AudioDirector").cue_played.connect(_heard)
	await u.frames(1)
	u.check(_guide._low == (tier == &"low"), "effect tier follows live settings")
	if u.data.chapter == 1:
		var events: Node = root.get_node("CombatEvents")
		events.weapon_fired.connect(func(_id: StringName, _at: Transform3D) -> void: _shots += 1)
		events.execution_started.connect(func(_enemy: Node3D) -> void: _executions += 1)
		mission.set_physics_process(false)
		await _belfry()
	else:
		await _valve()
	game.open_main_menu()
	await u.frames(5)
	u.check(not _guide.is_visible_in_tree(), "lesson clears with menu")
	u.finish(MARKER)


func _heard(id: StringName, _at: Vector3, _spatial: bool) -> void:
	if id == &"ui_confirm":
		_echoes += 1


func _show(key: String, action: StringName) -> void:
	await RenderingServer.frame_post_draw
	var card: Control = _hint.get_parent()
	var box: Rect2 = card.get_global_rect()
	var inset: Vector4 = pad.safe_insets()
	var free := Rect2(
			Vector2(inset.x, inset.y),
			pad.size - Vector2(inset.x + inset.z, inset.y + inset.w)
	)
	var target: Rect2 = _guide.pulse_target()
	u.check(_hint.is_visible_in_tree() and _guide.action == action, key + " lesson action")
	u.check(free.encloses(box) and box.end.y <= free.end.y - 19.0, key + " safe area")
	u.check(not _hint.text.is_empty() and _hint.get_line_count() <= 2, key + " at most two lines")
	u.check(_hint.get_visible_line_count() == _hint.get_line_count(), key + " unclipped")
	u.check(card.mouse_filter == Control.MOUSE_FILTER_IGNORE, key + " transparent to touches")
	for blocker: Control in [
		game.v2_hud._vitals_zone,
		game.v2_hud._ammo_zone,
		game.hud.prompt_label,
	]:
		if blocker.is_visible_in_tree():
			u.check(
					not box.grow(5.0).intersects(blocker.get_global_rect()),
					key + " clear of " + blocker.name
			)
	for slot: StringName in pad.SLOTS:
		var button: Button = pad.button(slot)
		if button.is_visible_in_tree():
			u.check(not box.grow(6.0).intersects(button.get_global_rect()), key + " free " + slot)
	if action == &"":
		u.check(not target.has_area(), key + " quiet")
	elif action == &"move":
		u.check(
				target.get_center().is_equal_approx(pad._resting_stick_center()),
				key + " stick anchor"
		)
	else:
		u.check(target == pad.button(action).get_global_rect(), key + " true touch target")
	var arrow: Control = game.hud.edge_arrow
	if arrow.get_meta(&"shown", false):
		var center: Vector2 = arrow.get_meta(&"position")
		u.check(not box.grow(62).has_point(center), key + " arrow clear")
	u.data[key] = [_hint.text, str(box), str(target), str(_guide.outcome)]
	var image: Image = root.get_texture().get_image()
	u.check(image.save_png(u.out_dir.path_join(key + ".png")) == OK, key + " saved")


func _stage(index: int) -> void:
	mission.step = index
	film.restore(index)
	await u.frames(3)


func _quiet(key: String) -> void:
	await RenderingServer.frame_post_draw
	u.check(not _hint.is_visible_in_tree() and not _guide.pulse_target().has_area(), key + " clears the strip and pulse")
	await u.screenshot(key)


func _belfry() -> void:
	await _show("entry", &"move")
	if pad.button(&"dodge").label_text == "冲刺":
		u.check("摇杆" in _hint.text and "疾跑" not in _hint.text, "direction-only stick hint")
	var start: Vector2 = pad._resting_stick_center()
	_tap(0, start, true)
	_drag(0, start + Vector2.UP * 106, Vector2.UP * 106)
	await u.frames(3)
	u.check(not intent.sprint and intent.move.y > 0.95 and not _guide.pulse_target().has_area(), "active stick owns the thumb")
	_tap(0, start, false)
	var edge: Vector2 = _hint.get_parent().get_global_rect().position + Vector2(20, 18)
	_tap(0, edge, true)
	await u.frames(3)
	u.check(pad._stick_index == 0 and not _hint.is_visible_in_tree(), "yield to floating stick")
	_tap(0, edge, false, true)
	await u.frames(3)
	u.check(_hint.is_visible_in_tree(), "return after cancelled thumb")
	await _stage(1)
	await _show("fire", &"fire")
	var point: Vector2 = _point(&"fire")
	var yaw: float = player.rotation.y
	_tap(1, point, true)
	_swipe_at(1, point, 4)
	await u.frames(5)
	u.check(intent.fire and absf(player.rotation.y - yaw) > 0.1, "hold and track")
	u.check(not _guide.pulse_target().has_area(), "held fire has its own response")
	_tap(1, point + SWIPE, false, true)
	await u.frames(4)
	u.check(not intent.fire and _guide.outcome == &"" and _echoes == 0, "miss gives no credit")
	await _show("lift", &"fire")
	await _stage(3)
	await _show("reload", &"reload")
	_press(&"melee")
	await u.frames(4)
	u.check(player.weapons.swinging and not _guide.visible, "quick strike hides refill prompt")
	await u.frames(35)
	await _show("back", &"reload")
	_press(&"reload")
	await u.frames(8)
	u.check(player.weapons.reloading and _guide.action == &"", "a reload in progress owns its feedback")
	await _quiet("filling")
	for frame: int in 200:
		if _guide.outcome != &"":
			break
		await u.frames(1)
	u.check(_guide.outcome == &"reload", "reload finished")
	await u.frames(12)
	await _show("ready", &"")
	film._refresh()
	await u.frames(10)
	u.check(_echoes == 1, "one cue, refresh stays silent")
	var previous_phase: StringName = mission.phase
	mission.phase = &"relay"
	await _stage(6)
	u.check(mission.scope_available(), "uncleared bridge offers scope practice")
	await _show("swap", &"swap")
	var upcoming: Resource = player.weapons.cycle_target()
	var hud_script: Script = game.v2_hud.get_script()
	var caption: String = hud_script.field_caption(upcoming)
	u.check(upcoming.sniper_scope and not caption.is_empty() and _hint.text.replace("\n", " ").contains(caption), "names the next item")
	_press(&"swap")
	await u.frames(20)
	await _show("scope", &"aim")
	u.check(_hint.text.contains(pad.button(&"aim").label_text), "names the actual scope button")
	var sight: Vector2 = _point(&"aim")
	_tap(1, sight, true)
	await u.frames(10)
	u.check(intent.aim and film._scoped_once, "scope lesson ends on hold")
	await _quiet("scoped")
	_tap(1, sight, false)
	_press(&"swap")
	await u.frames(20)
	mission.phase = previous_phase
	await _stage(1)
	await _show("blade", &"swap")
	_press(&"swap")
	await u.frames(20)
	await _show("rifle", &"fire")
	await _stage(2)
	await _quiet("outside_reach")
	var foe: Node3D = mission._spawn_enemy(player.global_position + Vector3.FORWARD * 1.9, &"xeno", &"test", false)
	foe.set_physics_process(false)
	_face(foe.aim_point())
	await u.frames(3)
	u.check(mission.close_attacker(2.5), "only a reachable melee target reveals the prompt")
	await _show("strike", &"melee")
	pad.safe_insets_override = Vector4(116, 10, 96, 48)
	pad.refresh_layout()
	await u.frames(6)
	await _show("inset", &"melee")
	foe.queue_free()
	pad.safe_insets_override = Vector4(68, 0, 68, 24)
	pad.refresh_layout()
	await u.frames(5)
	await _execution_button()
	u.check(not player.locked and pad.visible and not game.desktop_input.blocked, "execution hands control back")
	await _stage(8)
	await _show("dash", &"dodge")
	_press(&"dodge")
	await u.frames(4)
	u.check(player.is_dodging() and not _guide.pulse_target().has_area(), "cooldown hides pulse")
	var avoided: StringName = player.resolve_enemy_attack(null, 1.0, &"normal", &"test")
	u.check(avoided == &"perfect_dodge" and _guide.outcome == avoided, "real defence outcome")
	await u.frames(8)
	await _show("evaded", &"")
	await u.frames(85)
	u.check(_guide.outcome == &"" and _guide.action == &"", "no repeated dash request")
	await _stage(4)
	await _quiet("distant_lever")
	mission.lever.set_enabled(true)
	var away: Vector3 = LEVER_STAND - mission.lever.global_position
	await _teleport(LEVER_STAND, LEVER_STAND + away)
	u.check(player.interact_target() == null, "near the lever but facing away")
	await _show("approach", &"move")
	await _teleport(LEVER_STAND, mission.lever.aim_point())
	await _show("lever", &"interact")
	await _pulse_frames()


## Fixed 60 Hz. Use the same live button after its glow has faded as a
## reference, so neither the dial's own rim nor the world counts as the cue.
func _pulse_frames() -> void:
	var frames: Array[Image] = [root.get_texture().get_image()]
	# Sample the current contraction, late fade and settled reference.
	var lifetime: int = roundi(_guide.PULSE_SECONDS * 60.0)
	for ticks: int in [roundi(lifetime * 0.32), roundi(lifetime * 0.49), roundi(lifetime * 0.32)]:
		await u.frames(ticks)
		await RenderingServer.frame_post_draw
		frames.append(root.get_texture().get_image())
	u.check(not _guide.pulse_target().has_area(), "glow settles while text remains")
	var bright: Vector2 = _ring(frames[0], frames[3])
	var close: Vector2 = _ring(frames[1], frames[3])
	var dim: Vector2 = _ring(frames[2], frames[3])
	u.check(bright.x - close.x > 2.5, "light contracts towards the rim")
	u.check(close.y > 8.0 and dim.y < close.y * 0.5, "settled light trails off")
	u.data["pulse"] = [str(bright), str(close), str(dim)]


func _ring(image: Image, clear: Image) -> Vector2:
	var scale: Vector2 = Vector2(image.get_size()) / pad.size
	var zone: Rect2 = pad.button(&"interact").get_global_rect()
	var weight: float = 0.0
	var moment: float = 0.0
	# The visor uses two horizontal arcs. The final radius rests inside the rim.
	for side: int in 2:
		for offset: float in [-0.48, -0.32, -0.16, 0.16, 0.32, 0.48]:
			var ray := Vector2.from_angle(PI * side + offset)
			for radial: int in range(-4, 14):
				var at: Vector2 = zone.get_center() + ray * (zone.size.x * 0.5 + radial)
				var point := Vector2i(at * scale)
				var gain: float = maxf(0.0, image.get_pixelv(point).r - clear.get_pixelv(point).r)
				weight += gain
				moment += gain * radial
	return Vector2(moment / maxf(0.01, weight), weight)


func _valve() -> void:
	u.check(mission.active_valve == &"", "no valve claimed during arrival")
	await _quiet("fork")
	var high: bool = _arg("valve", "low") == "high"
	var key: StringName = &"high" if high else &"low"
	var wheel: Node3D = mission.valves[key]
	var stand := Vector3(27, 5, 11.6) if high else Vector3(4.5, 0, 3.4)
	var look: Vector3 = wheel.global_position + Vector3.UP
	await _teleport(stand, look)
	await _show("valve", &"interact")
	_press(&"interact")
	await u.frames(8)
	u.check(mission.active_valve == key and wheel.progress > 0.0, "one tap engages")
	await _show("hold", &"")
	u.check(_hint.text in ["留在阀旁，松手也能继续", "Stay by the valve. No need to hold Use"], "hold hint")
	await _teleport(stand + Vector3.BACK * 4.0, look)
	var stopped: float = wheel.progress
	await u.frames(6)
	u.check(wheel.paused and stopped == wheel.progress, "progress stopped outside range")
	await _show("return", &"move")
	u.check(_hint.text in ["回到阀旁，继续转动", "Return to the valve to keep it turning"], "return hint")
	await _teleport(stand, look)
	u.check(not wheel.paused and wheel.progress > stopped, "automatic resume")
	await _show("resume", &"")
