extends "res://tests/induction/field_phone.gd"
## Observe actual landings when the walking shot starts inside a conversation.
## The natural crossing and a manual advance both begin after local time zero.

var _feet: MeshInstance3D
var _mark: float
var _span: float
var _steps: Array[float] = []


func _run() -> void:
	await _enter_phone()
	u.check(u.data["chapter"] == 2, "Foundry")
	game.settings.can_save = false
	game.settings.set_value(&"vibration", false)
	mission.set_process(false)
	mission.set_physics_process(false)
	player.invulnerable = true
	mission.staging.emit(true)
	film.play_order(20, player)
	film.set_process(false)
	film._skip_age = film.skip_guard
	_feet = film.get_node("Stage/Footing")
	for part: RefCounted in film._story.sequences[20]:
		if part.id == "asks":
			_span = part.duration
			break
		_mark += part.duration
	await _take(-0.02)
	u.check(not _feet._active and not _heard(), "no walk under the furnace insert")
	await _take(0.014)
	u.check(_feet._active and _feet.steps == 0, "walk starts between two frames")
	await _walk()
	u.data["contacts"] = _steps
	await _take(-0.13)
	u.check(not _feet._active and _feet.steps == 0 and not _heard(), "rewind clears steps")
	film._advance_line()
	await process_frame
	await process_frame
	u.check(_feet._active and _feet.steps == 0 and not _heard(), "manual cut arms a silent walk")
	if not _steps.is_empty():
		await _walk(true)
		await _take(0.07)
		u.check(_feet.steps == 0 and not _heard(), "seek stops the heel strike")
		await _walk(true)
	film.skip()
	film.set_process(true)
	await u.frames(4)
	u.check(not film.active and not _heard() and player.camera.current, "no steps after Skip")
	game.open_main_menu()
	await u.frames(4)
	u.finish("SHIFT_FOOTING_RESULT")


func _heard() -> bool:
	return _feet.get_node("Left").playing or _feet.get_node("Right").playing


func _take(offset: float) -> void:
	film.elapsed = _mark + offset
	film._sample_timeline(film.elapsed)
	await process_frame
	await process_frame


func _walk(replay: bool = false) -> void:
	var previous: int = 0
	for frame: int in range(1, floori(_span * 30.0)):
		var t: float = float(frame) / 30.0
		await _take(t)
		if _feet.steps == previous:
			continue
		u.check(_feet.steps == previous + 1 and _heard(), "one audible contact")
		previous = _feet.steps
		if replay:
			u.check(is_equal_approx(t, _steps[0]), "same first landing after advance")
			await _take(t)
			u.check(_feet.steps == 1, "same pose does not repeat the landing")
			return
		_steps.append(t)
		if _steps.size() > 1:
			u.check(t - _steps[-2] > 0.2, "distinct footfalls")
	u.check(not replay and _steps.size() >= 2 and _steps.size() <= 4, "walk has contacts")
