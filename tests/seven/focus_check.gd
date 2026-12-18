extends "res://tests/induction/field_foundry_checkpoint.gd"
## Render with --fixed-fps 60. The checkpoint fixture places the player at
## either valve. The real objective and the valve supply every display change.

var _tab: Button
var _title: Label
var _line: Label


func _result_marker() -> String:
	return "SEVEN_FOCUS_RESULT"


func _journey() -> void:
	player.invulnerable = true
	var pad: Control = game.touch
	root.size = Vector2i(_arg("width", "640").to_int(), _arg("height", "360").to_int())
	pad.force_visible = true
	pad.safe_insets_override = Vector4(68, 0, 68, 24)
	pad.refresh_layout()
	_tab = game.get_node("HudLayer/QuestTab")
	_title = _tab.get_node("Title")
	_line = game.v2_hud.get_node("ObjectiveBox/ObjectiveText")
	u.check(not _tab.is_visible_in_tree() and not _tab.is_processing(), "silent behind the actor")
	await _skip_cut(20)
	await _sample("entry", true)
	var pixels: float = _title.get_theme_font_size("font_size") * root.size.x / pad.size.x
	u.data["log_font_px"] = pixels
	u.check(pixels >= 11.99, "log label at phone scale")
	await u.frames(54)
	await _sample("idle", false)
	var step: StringName = objective.step_id
	var message: String = objective.text
	await _at_valve(order[0])
	u.check(step == objective.step_id and message != objective.text, "turn within one step")
	await _sample("turn", true)
	await u.frames(15)
	await _sample("sweep", true)
	game.pause()
	await u.frames(2)
	u.check(paused and not _tab.is_visible_in_tree() and not _tab.is_processing(), "cue stopped")
	game.resume()
	await u.frames(3)
	await _sample("settled", false)
	_touch_log(true)
	await u.frames(2)
	await _sample("held", false)
	_touch_log(false)
	await u.frames(2)
	u.check(not paused, "cancel touch leaves the player in control")
	await _engage(order[0])
	await _sample("engaged", true)
	await u.frames(55)
	await _sample("progress", false)
	var progress: float = objective.progress
	await u.frames(12)
	u.check(progress > 0.0 and objective.progress > progress, "progress keeps updating")
	await _sample("progress_again", false)


func _touch_log(down: bool) -> void:
	var touch := InputEventScreenTouch.new()
	touch.position = _title.get_global_rect().get_center()
	touch.pressed = down
	touch.canceled = not down
	root.push_input(touch, true)


func _sample(tag: String, active: bool) -> void:
	await u.screenshot(tag)
	u.check(_tab.is_visible_in_tree() and _tab.is_processing() == active, "signal " + tag)
	u.check(_line.text == objective.text, "current instruction " + tag)
	var bounds: Rect2 = _tab.get_global_rect()
	u.check(bounds == game.v2_hud.get_node("ObjectiveZone").get_global_rect(), "stable " + tag)
	u.check(
			bounds.encloses(_title.get_global_rect()) and bounds.encloses(_line.get_global_rect()),
			"both labels inside the tab " + tag
	)
	u.check(_line.get_global_rect().end.x <= _title.global_position.x, "no overlap " + tag)
