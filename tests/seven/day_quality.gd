extends "res://tests/induction/field_phone.gd"
## Exercise the actual pause control, its persisted choice and the first
## live scan. Use only a fresh, isolated settings directory and wall time.

var _bank: Node3D
var _relay_cast: Node
var _seen: int
var _last_present: int
var _watch_first: bool
var _onsets: Array[float] = []
var _switches: Array[Dictionary] = []
var _sheets: Array[String] = []


func _run() -> void:
	var home: String = OS.get_environment("HOME")
	var out: String = OS.get_environment("CHECK_OUT")
	if (
			DisplayServer.get_name() == "headless"
			or OS.get_cmdline_args().has("--fixed-fps")
			or OS.get_cmdline_args().has("--write-movie")
			or not out.is_absolute_path()
			or home != out.path_join("home")
			or not OS.get_user_data_dir().begins_with(home + "/")
	):
		push_error("Use an isolated HOME inside CHECK_OUT and the live renderer")
		quit(2)
		return
	var target := StringName(_arg("target", "medium"))
	var initial := StringName(_arg("initial", "low"))
	if target not in [&"low", &"medium", &"high"] or initial not in [&"low", &"medium", &"high"]:
		push_error("Use an explicit initial and target quality")
		quit(2)
		return
	if OS.get_cmdline_user_args().has("seed_quality"):
		var path: String = "user://brainrot_settings.cfg"
		var config := ConfigFile.new()
		config.set_value("meta", "version", 1)
		config.set_value("graphics", "quality", String(initial))
		if FileAccess.file_exists(path) or config.save(path) != OK:
			push_error("The quality fixture needs an empty writable test profile")
			quit(2)
			return
	RenderingServer.frame_post_draw.connect(_inspect_title)
	await _enter_phone()
	RenderingServer.frame_post_draw.disconnect(_inspect_title)
	mission.set_physics_process(false)
	mission.set_process(false)
	_bank = level.get_node("GreyBlast")
	_relay_cast = game.get_node("RelayCast")
	var expected: Array[String] = ["thin", "deep"]
	if initial != &"low":
		expected.reverse()
	u.check(_sheets == expected, "covered cloud variants in order " + str(_sheets))
	u.data["sheet_passes"] = _sheets
	u.check(game.graphics.tier == initial and game.settings.quality == initial, "saved entry tier")
	await u.frames(60)
	_relay_cast.scanned.connect(_signal_received)
	RenderingServer.frame_post_draw.connect(_displayed)
	await _open_page()
	await _select_tier(target)
	await _leave_page()
	await _cast(target)
	var source: Node3D
	for jet: Node3D in _bank.slots:
		if jet.has_pulse():
			source = jet
			break
	u.check(source != null, "real cloud remains after first draw")
	if source != null:
		await _while_active(source, target)
	await u.frames(330)
	u.check(_relay_cast._available and _seen == 1, "recharged without a second release")
	await _cast(target)
	_relay_cast.scanned.disconnect(_signal_received)
	RenderingServer.frame_post_draw.disconnect(_displayed)
	u.check(_onsets.size() == 2 and _seen == 2, "one displayed scan per actual release")
	u.data["switches"] = _switches
	u.data["first_draw_ms"] = _onsets
	print("QUALITY_CHANGE ", JSON.stringify(_switches))
	print("QUALITY_ONSETS ", JSON.stringify(_onsets))
	game.open_main_menu()
	await u.frames(5)
	u.finish("DAY_QUALITY_RESULT")


func _inspect_title() -> void:
	if not is_instance_valid(film) or not film.preparing:
		return
	var sample: MeshInstance3D = level.get_node("GreyBlast/ProofCinder")
	if not sample.is_visible_in_tree():
		return
	var jet: Node3D = level.get_node("GreyBlast/First")
	if film.get_node("HudLayer/Film/Shutter").color.a >= 0.999:
		if sample.material_override == jet.thin:
			_sheets.append("thin")
		elif sample.material_override == jet.deep:
			_sheets.append("deep")


func _signal_received(_at: Vector3, _actors: Array[Node3D]) -> void:
	_seen += 1
	_watch_first = true


func _displayed() -> void:
	var now: int = Time.get_ticks_usec()
	if _watch_first:
		_onsets.append(snappedf((now - _last_present) * 0.001, 0.001))
		_watch_first = false
	_last_present = now


func _open_page() -> void:
	game.pause()
	var menu: Node = game.pause_menu
	menu.open_settings()
	await u.frames(10)
	u.check(
			paused and menu.settings_open() and not game.gameplay_hud_visible(),
			"settings own input"
	)


func _leave_page() -> void:
	game.resume()
	await u.frames(6)
	u.check(not paused and pad.visible and game.gameplay_hud_visible(), "touch returned")


func _select_tier(tier: StringName) -> void:
	var previous: StringName = game.graphics.tier
	var selector: OptionButton = game.pause_menu._controls[&"quality"]
	var index: int = game.settings.QUALITY_LEVELS.find(tier)
	u.check(selector.is_visible_in_tree() and index >= 0, "live quality selector")
	if index < 0:
		return
	var gaps: Array[float] = []
	await process_frame
	var before: int = _last_present
	var start: int = Time.get_ticks_usec()
	selector.select(index)
	selector.item_selected.emit(index)
	var dispatch: float = snappedf((Time.get_ticks_usec() - start) * 0.001, 0.001)
	for frame: int in 6:
		await RenderingServer.frame_post_draw
		gaps.append(snappedf((_last_present - before) * 0.001, 0.001))
		before = _last_present
	_switches.append({ "from": previous, "to": tier, "dispatch_ms": dispatch, "draw_ms": gaps })
	var file := ConfigFile.new()
	u.check(
			file.load(game.settings.path) == OK
			and StringName(file.get_value("graphics", "quality", "")) == tier,
			"selected tier written in test profile"
	)
	u.check(game.graphics.tier == tier and _bank._current_tier == tier, "live tier applied")
	u.check(paused and not _bank.get_node("ProofCinder").visible, "no sample under pause menu")


func _cast(tier: StringName) -> void:
	var requested: int = _seen + 1
	var hot: Vector2 = _point(&"throw")
	_tap(11, hot, true)
	await u.frames(12)
	_tap(11, hot, false)
	u.check(_relay_cast.lamp.airborne, "selected quality still allows release")
	for step: int in 170:
		await physics_frame
		if _seen == requested:
			break
	await RenderingServer.frame_post_draw
	u.check(_seen == requested and _onsets.size() == requested, "display follows scan")
	var count: int = 0
	for slot: Node3D in _bank.slots:
		if slot.has_pulse():
			count += 1
			u.check(slot.cloud == (slot.thin if tier == &"low" else slot.deep), "active cloud path")
	u.check(count == 1, "single active sheet")


func _while_active(slot: Node3D, target: StringName) -> void:
	await _open_page()
	var age: float = slot._age
	var cooldown: float = _relay_cast.cooldown
	var original: PackedVector4Array = slot.cloud.get_shader_parameter(&"cuts")
	var other: StringName = &"medium" if target == &"low" else &"low"
	for tier: StringName in [other, target]:
		await _select_tier(tier)
		u.check(slot.has_pulse() and is_equal_approx(slot._age, age), "same paused effect age")
		u.check(slot.cloud == (slot.thin if tier == &"low" else slot.deep), "changed live material")
		u.check(slot.cloud.get_shader_parameter(&"cuts") == original, "obstructions preserved")
		u.check(
				_seen == 1 and is_equal_approx(_relay_cast.cooldown, cooldown),
				"no replay or time debt"
		)
		if tier == &"low":
			u.check(not slot._pulse.visible and slot._pulse.light_energy == 0.0, "no lamp on low")
	await _leave_page()
	u.check(slot._age > age and _seen == 1, "original effect advances on resume")
