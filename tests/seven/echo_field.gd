extends "res://tests/seven/echo_calibration.gd"
## -- chapter=1..5 (omit for all), input=touch|desktop, lang=zh|en.
## full=1 covers all 19 calls, including a melee kill and valve input.
## chapter=345 devices=1 tests real use prompts and input after the radio.
## Use an isolated user profile. After entry, hold mission progression and
## advance Orders alone. The test never writes the assistant's state.

const RESULT := "ECHO_FIELD_RESULT"
const EXPECTED: Array[StringName] = [&"", &"lever", &"valve_back", &"escort", &"archive", &"socket"]
const DT := 0.05

var _radio: Label
var _guide: Control
var _overlap := false
var _full: bool


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/checks/echo_field")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	game.settings.can_save = false
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 3200:
			if not game.boot_loading():
				break
			await process_frame
		if game.boot_loading():
			u.check(false, "boot timed out before chapter selection")
			u.finish(RESULT)
			return
	var language: String = _arg("lang", "zh")
	var copy: Script = load("res://localization/game_text.gd")
	i18n.set_language(language)
	u.check(copy.language() == language, "game language " + language)
	_mobile = _arg("input", "touch") == "touch"
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.size = Vector2i(
		_arg("width", "844" if _mobile else "1280").to_int(),
		_arg("height", "390" if _mobile else "720").to_int()
	)
	pad = game.touch
	pad.force_visible = _mobile
	if _mobile:
		pad.safe_insets_override = Vector4(68, 0, 68, 24)
	u.data["language"] = language
	u.data["input"] = "touch" if _mobile else "desktop"
	u.data["window"] = str(root.size)
	u.data["cues"] = {}
	await load("res://tests/seven/night_ticket.gd").open(game)
	_full = _arg("full", "0") == "1"
	var selected: String = _arg("chapter", "12345")
	var required: int = 0
	for chapter in range(1, 6):
		if not str(chapter) in selected:
			continue
		required += [0, 7, 3, 3, 3, 3][chapter] if _full else (2 if chapter == 1 else 1)
		await _visit(chapter)
		game.open_main_menu()
		await u.frames(5)
	u.check(required > 0 and u.data.cues.size() == required, "all requested field cues captured")
	u.check(not _overlap, "no simultaneous story, lesson or action strip over ECHO")
	if AudioServer.get_driver_name() == "Dummy":
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish(RESULT)


func _visit(chapter: int) -> void:
	await game.start_induction(chapter)
	level = game.level
	player = game.player
	mission = level.get_node("Mission")
	mission.set_physics_process(false)
	film = level.get_node("Orders")
	_lesson = film.get_node_or_null("HudLayer/Calibration")
	if _lesson == null or not "field_cue" in _lesson:
		u.check(false, "missing field assistant in chapter %d" % chapter)
		return
	_voice = _lesson.get_node("Voice")
	_radio = film.transmission
	_guide = film.get_node("HudLayer/Guidance")
	if chapter == 1:
		for frame in 360:
			if not is_instance_valid(film) or (not film.preparing and film.elapsed > 0.25):
				break
			await process_frame
		if not is_instance_valid(film):
			u.check(false, "opening removed before handoff")
			return
		film.skip()
	await u.frames(10)
	var live: bool = not paused and not film.active and root.get_camera_3d() == player.camera
	u.check(live and pad.visible == _mobile, "live field chapter %d" % chapter)
	if not live:
		return
	# Freeze automatic calls so rendered and headless tests see the same
	# number of controller updates during UI layout and screenshots.
	film.set_process(false)
	if chapter == 1:
		var local := "res://audio/echo/%s/lever.wav" % u.data.language
		if _arg("voice", "") == "fixture" and not ResourceLoader.exists(local) and not FileAccess.file_exists(local):
			var clip := AudioStreamWAV.new()
			clip.format = AudioStreamWAV.FORMAT_16_BITS
			clip.mix_rate = 16000
			var pcm := PackedByteArray()
			pcm.resize(clip.mix_rate * 2 * 6)
			pcm.fill(0)
			clip.data = pcm
			clip.take_over_path(local)
			_clips.append(clip)
		u.check(_lesson.cue == &"move" and _lesson.field_cue == &"", "opening lesson owns channel")
		film.live_order(4)
		_radio.message("field.winch", 2.8)
		for tick in 10:
			_tick()
		await _check_transmission(chapter)
		for tick in 200:
			_tick()
			if _radio.current_key().is_empty():
				break
		u.check(_radio.current_key().is_empty() and _radio._received.has("field.winch"),
				"winch request finishes before assistant")
	else:
		u.check(not _radio.current_key().is_empty() and _lesson.field_cue == &"",
				"arrival conversation takes priority %d" % chapter)
		for tick in 10:
			_tick()
		await _check_transmission(chapter)
		_radio.clear_call()
	if _full and chapter == 2:
		await _teleport(Vector3(4.5, 0, 3.4), mission.valves[&"low"].global_position + Vector3.UP)
		if _mobile:
			await _show_field(2, &"valve")
			_press(&"interact")
		else:
			_key(KEY_E, true)
			_key(KEY_E, false)
		await u.frames(6)
		u.check(mission.active_valve == &"low", "actual valve input")
		if not _mobile:
			await _show_field(2, &"valve")
		await _teleport(Vector3(4.5, 0, 7.4), mission.valves[&"low"].global_position + Vector3.UP)
		if mission.active_valve != &"":
			mission._update_valve(DT)
		_tick()
		u.check(mission.valves[&"low"].paused and _lesson.field_cue != &"valve", "wheel pauses on leaving")
	elif chapter == 2:
		mission.active_valve = &"low"
		var valve: Node = mission.valves[mission.active_valve]
		valve.started = true
		valve.set_state(0.4, true)
	if chapter == 4:
		# Arriving late at the turn must not start a stale descent call.
		mission.route_index = 2
		var late := false
		for frame in 65:
			_tick()
			late = late or _lesson.field_cue != &""
		u.check(not late, "skip late rail cue at northwest turn")
		mission.route_index = 1
	var id: StringName = EXPECTED[chapter]
	if not await _show_field(chapter, id):
		return
	if chapter == 1 and _arg("voice", "") == "fixture":
		u.check(_voice.playing and _voice.bus == &"Voice" and _voice.stream.resource_path == _voice_path(id),
				"localized field voice plays through Voice")
	await _pause_field(id)
	if chapter >= 3 and _arg("devices", "") == "1":
		await _expire(id)
		await _use_device(chapter)
		return
	match chapter:
		1:
			_interrupt_story(id)
			if _full:
				await _combat()
			else:
				await _armor_recovery()
		2, 5:
			film.restore(film.index)
			_check_clear("restore " + id)
			_no_repeat(id)
			if _full and chapter == 2:
				mission.active_valve = &""
				mission.shut_order.append(&"low")
				film.live_order(22)
				_radio.clear_call()
				await _show_field(2, &"heat")
			elif _full:
				mission.core_loaded = true
				mission.bridge_down = true
				film.live_order(52)
				_radio.clear_call()
				await _show_field(5, &"board")
				mission._seat_reported = true
				_tick()
				await _show_field(5, &"rejoin")
				mission.departed = true
				_tick()
				_check_clear("train departed")
		3:
			if _full:
				mission._start_left = 0.0
				mission.cart.halt()
				_tick()
				await _show_field(3, &"catch_up")
				mission.cart.resume()
				_tick()
				_check_clear("cart resumes")
				mission.lever_s1.set_enabled(false)
				await _teleport(mission.lever_s1.global_position + Vector3.BACK * 4.0, mission.lever_s1.aim_point())
				await _show_field(3, &"points")
				mission.lever_s1.set_enabled(true)
				_tick()
				_check_clear("switch unlocked")
			film.finish_field(33)
			_check_clear("finish " + id)
			_no_repeat(id)
		4:
			# Cross the old cut-off immediately after the call. Firing
			# blocks a new request but must not cut one already on air.
			mission.route_index = 2
			player.intent.fire = true
			for frame in 30:
				_tick()
			player.intent.fire = false
			u.check(_lesson.field_cue == id and _lesson.visible, "rail call survives turn and fire")
			if _arg("interrupt", "") == "grate":
				mission.grate_seen = true
				_tick()
				_check_clear("grate reached")
				_no_repeat(id)
			else:
				await _expire(id)
			if _full:
				mission.grate_seen = true
				mission.extract_progress = 0.4
				mission.extract_paused = true
				await _show_field(4, &"extract")
				mission.extract_paused = false
				_tick()
				_check_clear("extraction resumes")
				mission.core_taken = true
				mission.stage = &"lift_ready"
				mission._spawn_enemy(mission.lift.global_position, &"elite", &"lift", false)
				await _show_field(4, &"guard")
	_radio.clear_call()


func _check_transmission(chapter: int) -> void:
	await u.frames(3)
	var who: Label = _radio.get_node("Speaker")
	var area := _radio.get_global_rect()
	var name_box := who.get_global_rect()
	var tag := " chapter %d" % chapter
	u.check(_radio.is_visible_in_tree() and not _lesson.visible and not _voice.playing
			and not _radio.text.strip_edges().is_empty() and not who.text.strip_edges().is_empty()
			and who.is_visible_in_tree(), "named story alone" + tag)
	u.check(_radio.get_theme_stylebox("normal") is StyleBoxEmpty
			and who.mouse_filter == Control.MOUSE_FILTER_IGNORE
			and _radio.mouse_filter == Control.MOUSE_FILTER_IGNORE, "passive plain captions" + tag)
	u.check(root.get_visible_rect().encloses(area) and area.encloses(name_box)
			and _radio.get_visible_line_count() == _radio.get_line_count()
			and area.position.y > root.get_visible_rect().get_center().y,
			"speaker and dialogue in lower band" + tag + str(area) + str(name_box))
	# The firing gesture suppresses the strip while the voice keeps playing.
	var bar: Control = _guide.get_node("Bar")
	var was_guiding := _guide.visible
	var was_shown := bar.visible
	_guide.show()
	for shown: bool in [true, false]:
		bar.visible = shown
		_radio.tick(0.0, true, 0.0)
		u.check(_radio.get_global_rect() == area and who.get_global_rect() == name_box,
				"story remains still when action strip toggles" + tag)
	_guide.visible = was_guiding
	bar.visible = was_shown
	if pad.is_visible_in_tree():
		for slot: StringName in pad.SLOTS:
			var button: Button = pad.button(slot)
			if button != null and button.is_visible_in_tree():
				u.check(not area.intersects(button.get_global_rect()), "radio clears " + slot + tag)
	if DisplayServer.get_name() != "headless":
		await u.screenshot("%d_transmission" % chapter)


func _tick() -> void:
	film._process(DT)
	if _lesson.field_cue != &"" and _lesson.is_visible_in_tree():
		_overlap = _overlap or _lesson.cue != &"" or _radio.is_visible_in_tree() or _guide.is_visible_in_tree()


func _show_field(chapter: int, id: StringName) -> bool:
	var waited := 0
	while _lesson.field_cue == &"" and waited < 270:
		_tick()
		waited += 1
	var found: bool = _lesson.field_cue == id and _lesson.is_visible_in_tree()
	u.check(found, "expected %s, saw '%s' after %.2fs" % [id, _lesson.field_cue, waited * DT])
	if not found:
		return false
	for tick in 6:
		_tick()
	await u.frames(4)
	u.check(_voice.playing and _voice.bus == &"Voice" and _voice.stream.resource_path == _voice_path(id),
			"ECHO plays " + _voice_path(id))
	var panel: Control = _lesson.get_node("Panel")
	var subtitle: Label = panel.get_node("Plate/Copy/Subtitle")
	var action: Label = panel.get_node("Plate/Copy/Instruction")
	var who: Label = panel.get_node("Plate/Copy/Speaker")
	var bounds: Rect2 = panel.get_node("Plate").get_global_rect()
	u.check(who.text == "ECHO" and who.is_visible_in_tree() and not _radio.visible
			and bounds.encloses(who.get_global_rect())
			and who.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"named assistant alone " + id + str(bounds) + str(who.get_global_rect()))
	u.check(_lesson.field_cue == id and _lesson.cue == &"" and not player.locked
			and not paused and not game.desktop_input.blocked, "live assistant " + id)
	u.check(subtitle.is_visible_in_tree() and not subtitle.text.strip_edges().is_empty(),
			"readable line " + id)
	u.data.cues[String(id)] = {"line": subtitle.text, "instruction": action.text, "delay_s": waited * DT}
	if id == &"blade" and not _mobile and game.hud.prompt_label.visible:
		u.check(not action.visible, "only the reticle names the desktop melee key")
	if DisplayServer.get_name() != "headless":
		var shot: String = await u.screenshot("%d_%s" % [chapter, id])
		u.check(FileAccess.file_exists(shot), "saved " + id)
	u.check(root.get_visible_rect().encloses(bounds)
			and not bounds.grow(16.0).has_point(root.get_visible_rect().get_center()),
			"plate on screen and clear of reticle " + id)
	for label: Label in [subtitle, action]:
		if not label.is_visible_in_tree():
			continue
		u.check(not label.text.strip_edges().is_empty() and bounds.encloses(label.get_global_rect())
				and label.get_line_count() == label.get_visible_line_count(),
				"%s fits %s in %s (%s)" % [label.name, id, bounds, label.get_global_rect()])
	if pad.is_visible_in_tree():
		for slot: StringName in pad.SLOTS:
			var button: Button = pad.button(slot)
			if button != null and button.is_visible_in_tree():
				u.check(not bounds.intersects(button.get_global_rect()), "%s clear %s" % [slot, id])
	return true


func _pause_field(id: StringName) -> void:
	if _mobile:
		var spot: Vector2 = pad.pause_button().get_global_rect().get_center()
		_tap(3, spot, true)
		_tap(3, spot, false)
	else:
		_key(KEY_ESCAPE, true)
		_key(KEY_ESCAPE, false)
	await u.frames(4)
	for tick in 110:
		_tick()
	u.check(paused and not _lesson.is_visible_in_tree() and _lesson.field_cue == id,
			"pause holds " + id)
	u.check(not _voice.playing or _voice.stream_paused, "pause silences " + id)
	game.resume()
	await u.frames(4)
	_tick()
	u.check(not paused and _lesson.is_visible_in_tree() and _lesson.field_cue == id,
			"resume same cue " + id)


func _check_clear(label: String) -> void:
	u.check(_lesson.field_cue == &"" and _idle(), "assistant yields on " + label)


func _no_repeat(id: StringName) -> void:
	var repeat := false
	for tick in 200:
		_tick()
		repeat = repeat or _lesson.field_cue == id
	u.check(not repeat, "no replay of " + id)


func _expire(id: StringName) -> void:
	# Manual ticks advance the HUD, but the audio mixer uses real time.
	if _voice.playing:
		var deadline := Time.get_ticks_msec() + int(_voice.stream.get_length() * 1000) + 750
		while _voice.playing and Time.get_ticks_msec() < deadline:
			await u.frames(1)
		u.check(not _voice.playing, "voice finished " + id)
	for tick in 100:
		if _lesson.field_cue != id:
			break
		_tick()
	_check_clear("natural expiry " + id)
	_no_repeat(id)


func _interrupt_story(id: StringName) -> void:
	film.call_in(5)
	_tick()
	u.check(_radio.is_visible_in_tree() and _radio.current_key() == "winch", "story interrupts " + id)
	_check_clear("incoming radio")
	_radio.clear_call()
	_no_repeat(id)


func _armor_recovery() -> void:
	film.live_order(2)
	film.acknowledge(&"melee")
	_tick()
	film.acknowledge(&"armor")
	var held := true
	for tick in 22:
		_tick()
		held = held and _guide.is_visible_in_tree() and _lesson.field_cue == &"" and film._result == &"armor"
	u.check(held, "armor result owns action strip before follow-up")
	if await _show_field(1, &"armor"):
		await _expire(&"armor")


func _combat() -> void:
	pad.easy_fire = false
	mission.step = 1
	film.live_order(1)
	_radio.clear_call()
	var kit: Node = player.weapons
	var reserve: Dictionary = kit.reserve.duplicate()
	var mags: Dictionary = kit.magazine.duplicate()
	for item: WeaponData in kit.owned:
		if item.kind == WeaponData.Kind.FIREARM:
			kit.magazine[item.id] = 0
			kit.reserve[item.caliber] = 0
	for tick in 24:
		_tick()
	u.check(_guide.action == &"melee" and _lesson.field_cue == &"", "empty guns alone cannot call a close strike")
	kit.magazine = mags
	kit.reserve = reserve
	await _show_field(1, &"fire")
	mission.step = 2
	film.live_order(2)
	for frame in 11:
		_tick()
	var foe: Node3D = mission._spawn_enemy(player.global_position + Vector3.FORWARD * 1.85,
			&"xeno", &"gallery", false)
	foe.set_physics_process(false)
	_face(foe.aim_point())
	await u.frames(5)
	player.armor = 0.0
	# A one-frame contact can offer the gesture but must not use up a take.
	_tick()
	u.check(_guide.action == &"melee" and _guide.visible and _lesson.field_cue == &"",
			"gesture precedes voice")
	if await _show_field(1, &"blade"):
		if _mobile:
			var dial: Button = pad.button(&"melee")
			u.check(_lesson._panel._highlight == dial.get_global_rect(), "pulse follows melee")
			_press(&"melee")
		else:
			_key(KEY_F, true)
			_key(KEY_F, false)
		for frame in 65:
			await physics_frame
			if player.armor > 0:
				break
		u.check(player.armor > 0 and film._result == &"armor", "blade kill really restored armour")
		_tick()
		if await _show_field(1, &"armor"):
			await _expire(&"armor")
	await u.frames(48)
	mission.step = 3
	player.weapons.magazine[player.weapons.current.id] = 4
	film.live_order(3)
	await _show_field(1, &"reload")
	if not _mobile:
		var saved := InputMap.action_get_events(&"reload")
		var binding := InputEventKey.new()
		binding.physical_keycode = KEY_J
		InputMap.action_erase_events(&"reload")
		InputMap.action_add_event(&"reload", binding)
		_tick()
		u.check("J" in film.get_node("%Hint").text and "J" in _lesson._panel._key.text,
				"changing the reload key updates both lesson surfaces")
		InputMap.action_erase_events(&"reload")
		for event in saved:
			InputMap.action_add_event(&"reload", event)
		_tick()
		u.check("R" in film.get_node("%Hint").text and "R" in _lesson._panel._key.text, "restored reload key")
	mission.phase = &"relay"
	film.live_order(6)
	await _show_field(1, &"scope")
	if not _mobile:
		var hint: String = film.get_node("%Hint").text
		u.check("5" in hint and "{" not in hint, "scope uses slot and aim bindings")
	film.live_order(8)
	await _show_field(1, &"dash")
	film.live_order(9)
	_check_clear("relay complete during dodge call")
	u.check(not _guide.visible and _guide.action != &"dodge", "next order retires the dodge strip")
	_radio.clear_call()
	film.restore(8)
	for tick in 60:
		_tick()
	u.check(_guide.visible and _guide.action == &"dodge", "dodge hint before deadline")
	paused = true
	for tick in 160:
		_tick()
	paused = false
	_tick()
	u.check(_guide.visible and _guide.action == &"dodge", "pause preserves dodge opportunity")
	for tick in 75:
		_tick()
	u.check(not _guide.visible and _guide.action == &"" and not _lesson.visible,
			"ignored dodge expires without a lingering strip or pulse")
	film._refresh()
	for tick in 120:
		_tick()
	u.check(not _guide.visible and not _lesson.visible and film.index == 8
			and not &"dodged" in film._confirmed and not &"perfect_dodge" in film._confirmed,
			"refresh cannot revive a timed out dodge or complete the objective")
	film.restore(8)
	_tick()
	film.acknowledge(&"dodged")
	_tick()
	_check_clear("dodge success")
	u.check(_guide.visible and _guide.outcome == &"dodged", "dodge still confirms immediately")
	for tick in 40:
		_tick()
	u.check(not _guide.visible and not _lesson.visible, "no reminder after a real dodge")


func _use_device(chapter: int) -> void:
	var focus: Control = film.get_node("HudLayer/UseFocus")
	var target: Node3D
	var stand: Vector3
	match chapter:
		3:
			target = mission.lever_s1
			stand = target.global_position + target.global_basis.z * 1.78
			await _teleport(stand, target.aim_point())
			u.check(not target.enabled and not focus.visible and game.hud.field_offer == null, "locked switch stays quiet")
			target.set_enabled(true)
		4:
			target = mission.core
			stand = Vector3(0, -5, 1.91)
		5:
			await _teleport(Vector3(-18, 4, -16.1), mission.brake.aim_point())
			await u.frames(3)
			u.check(game.hud.field_offer == mission.brake and not focus._required(mission.brake),
					"optional brake can be used without directing the player to it")
			target = mission.socket
			stand = Vector3(-1.48, 0, -4.63)
	var saved := InputMap.action_get_events(&"interact")
	if not _mobile:
		var binding := InputEventKey.new()
		binding.physical_keycode = KEY_J
		InputMap.action_erase_events(&"interact")
		InputMap.action_add_event(&"interact", binding)
	await _teleport(stand, target.aim_point())
	await u.frames(6)
	u.check(player.interact_target() == target and game.hud.field_offer == target, "live device " + target.name)
	u.check(not focus.visible, "no immediate flash " + target.name)
	for frame in 260:
		if focus.visible:
			break
		await process_frame
	u.check(focus.visible and focus.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"hesitation lights a passive prompt " + target.name)
	await u.frames(14)
	u.check(focus._prompt == game.hud.prompt_label.get_global_rect(), "accent tracks text " + target.name)
	if _mobile:
		u.check(focus._dial == pad.button(&"interact").get_global_rect(), "accent tracks dial " + target.name)
	else:
		u.check(game.hud.prompt_label.text.begins_with("[J]") and not focus._dial.has_area(),
				"rebound desktop key " + target.name)
	if DisplayServer.get_name() != "headless":
		await u.screenshot("%d_use" % chapter)
	if _mobile:
		_press(&"interact")
	else:
		_key(KEY_J, true)
		_key(KEY_J, false)
	await u.frames(6)
	u.check(target.interact_prompt().is_empty() and not focus.visible and game.hud.field_offer == null,
			"one press activates and retires " + target.name)
	if not _mobile:
		InputMap.action_erase_events(&"interact")
		for event in saved:
			InputMap.action_add_event(&"interact", event)
