extends "res://tests/induction/field_phone.gd"
## Measure the first return to the field without a screenshot or a forced draw.
## Only the final layout check changes HUD mode, after timing has stopped.

var _panels: Array[Control] = []
var _classic_draws: int
var _previous_us: int
var _process_us: int
var _finished_us: int
var _render_us: int
var _title_count: int
var _missing: bool
var _waiting: bool
var _opening: Dictionary = {}


func _run() -> void:
	var home: String = OS.get_environment("HOME")
	var out: String = OS.get_environment("CHECK_OUT")
	if (
			DisplayServer.get_name() == "headless"
			or Engine.max_fps <= 0
			or OS.get_cmdline_args().has("--fixed-fps")
			or OS.get_cmdline_args().has("--write-movie")
			or not out.is_absolute_path()
			or home != out.path_join("home")
			or not OS.get_user_data_dir().begins_with(home + "/")
	):
		push_error("Use a fresh isolated HOME and a rendered --max-fps run.")
		quit(2)
		return
	process_frame.connect(_observe_hud)
	RenderingServer.frame_pre_draw.connect(_before_hud)
	RenderingServer.frame_post_draw.connect(_after_hud)
	await _enter_phone()
	process_frame.disconnect(_observe_hud)
	RenderingServer.frame_pre_draw.disconnect(_before_hud)
	RenderingServer.frame_post_draw.disconnect(_after_hud)
	for panel: Control in _panels:
		panel.draw.disconnect(_count_classic)
	u.check(not _missing and _title_count == (18 if u.data.chapter == 2 else 16), "all title draws")
	u.check(root.size == Vector2i(844, 390), "phone viewport held")
	u.check(game.graphics.tier == StringName(_arg("tier", "low")), "requested tier held")
	u.check(not _opening.is_empty(), "first playable frame measured")
	u.data["first"] = _opening
	u.data["classic_draws"] = _classic_draws
	u.data["title_draws"] = _title_count
	u.data["tier"] = game.graphics.tier
	u.check(_classic_draws == 0, "no draw callbacks for transparent classic panels")
	_verify_layouts()
	game.open_main_menu()
	await u.frames(6)
	u.finish("DAY_HANDOFF_RESULT")


func _observe_hud() -> void:
	if not is_instance_valid(film):
		return
	_process_us = Time.get_ticks_usec()
	_missing = _missing or _waiting
	_waiting = true
	if not _panels.is_empty():
		return
	var hud: Control = game.hud
	_panels.assign(
			[
				hud.floating_hud,
				hud.status_bar,
				hud.key_slots,
				hud.arsenal_bar,
				hud.objective_label,
				hud.objective_icon,
			]
	)
	for panel: Control in _panels:
		panel.draw.connect(_count_classic)
	film.finished.connect(_returned, CONNECT_ONE_SHOT)


func _count_classic() -> void:
	_classic_draws += 1


func _returned() -> void:
	_finished_us = Time.get_ticks_usec()


func _before_hud() -> void:
	_render_us = Time.get_ticks_usec()


func _after_hud() -> void:
	var now: int = Time.get_ticks_usec()
	var previous: int = _previous_us
	_previous_us = now
	_waiting = false
	if not is_instance_valid(film):
		return
	if film.preparing:
		_title_count += 1
	if _finished_us == 0 or not _opening.is_empty():
		return
	_opening = {
		"total_ms": (now - previous) * 0.001,
		"to_process_ms": (_process_us - previous) * 0.001,
		"to_finished_ms": (_finished_us - _process_us) * 0.001,
		"to_render_ms": (_render_us - _finished_us) * 0.001,
		"draw_ms": (now - _render_us) * 0.001,
	}
	u.check(
			previous > 0
			and previous <= _process_us
			and _process_us <= _finished_us
			and _finished_us <= _render_us
			and _render_us <= now,
			"ordered callbacks"
	)
	u.check(player.camera.current and not paused and not film.active, "live player camera")
	u.check(pad.is_visible_in_tree() and pad.button(&"fire").is_visible_in_tree(), "touch controls")
	u.check(game.hud.damage_layer.is_visible_in_tree(), "damage layer retained")
	var field: Control = game.v2_hud
	for label: Label in [
		field._health_label,
		field._armor_label,
		field._ammo_label,
		field._objective_label,
	]:
		u.check(
				label.is_visible_in_tree() and not label.text.is_empty(),
				"field readout " + label.name
		)


func _verify_layouts() -> void:
	var hud: Control = game.hud
	var original: Resource = root.get_node("GameState").chapter_theme
	var bar: Resource = load("res://game/data/chapters/c2.tres")
	hud.apply_chapter_theme(bar)
	for panel: Control in _panels:
		u.check(not panel.visible, "field hides " + panel.name + " after layout refresh")
	hud.field_mode = false
	hud.set_v2_mode(false)
	u.check(
			hud.status_bar.visible and not hud.floating_hud.visible and not hud.key_slots.visible,
			"status strip restored"
	)
	hud.apply_chapter_theme(null)
	u.check(
			not hud.status_bar.visible and hud.floating_hud.visible and hud.key_slots.visible,
			"floating layout restored"
	)
	for panel: Control in [hud.arsenal_bar, hud.objective_label, hud.objective_icon]:
		u.check(panel.visible and panel.modulate.a == 1.0, "restored " + panel.name)
	hud.apply_chapter_theme(original)
	hud.set_v2_mode(true)
	hud.field_mode = true
	for panel: Control in _panels:
		u.check(not panel.visible, "second field entry hides " + panel.name)
