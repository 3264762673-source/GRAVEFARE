extends "res://tests/induction/field_endurance.gd"
## Correlate the live pilot's slow frames with instance arrivals and draw boundaries.
## RenderingServer signals measure host time. They are not GPU timers.

var _joins: PackedStringArray = []
var _last_joins: PackedStringArray = []
var _before_draw_us: int = 0
var _before_process_us: int = 0
var _before_physics_us: int = 0
var _first: Dictionary[String, Dictionary] = {}
var _outliers: Array[Dictionary] = []
var _warm_rows: Array[Dictionary] = []
var _tally: int = 0
var _prior: StringName = &""


func _run() -> void:
	node_added.connect(_arrived)
	RenderingServer.frame_pre_draw.connect(_opening)
	physics_frame.connect(_first_physics)
	process_frame.connect(_opening_update)
	await super._run()
	process_frame.disconnect(_opening_update)
	physics_frame.disconnect(_first_physics)
	RenderingServer.frame_pre_draw.disconnect(_opening)
	node_added.disconnect(_arrived)


func _attempt(i: int, aim_seed: int, tier: StringName) -> Dictionary:
	_outliers.clear()
	_first.clear()
	_warm_rows.clear()
	_last_joins.clear()
	_joins.clear()
	_tally = 0
	_prior = &""
	var row: Dictionary = await super._attempt(i, aim_seed, tier)
	var file: String = u.out_dir.path_join("arrival_%d.json" % i)
	var stream: FileAccess = FileAccess.open(file, FileAccess.WRITE)
	if stream == null:
		u.check(false, "open frame timing log")
		return row
	stream.store_string(JSON.stringify({
		"tier": tier, "seed": aim_seed, "frames": _tally, "play_ms": row.get("play_ms", []),
		"arrivals": _first, "outliers": _outliers, "title": _warm_rows
	}, "\t"))
	stream.close()
	if _enforce_draw:
		u.check(_tally > 120 and not _warm_rows.is_empty(), "title and game samples")
		u.check(_first.has("weapon_fired") and _first.has("hit_landed"), "live actions timed")
	print("ARRIVALS_RUN n=%d frames=%d events=%d title=%d slow=%d" % [
		i, _tally, _first.size(), _warm_rows.size(), _outliers.size()
	])
	return row


func _arrived(node: Node) -> void:
	if not _timing:
		return
	var path: String = node.scene_file_path
	if not path.is_empty():
		_joins.append(path.get_file().get_basename())


func _opening_update() -> void:
	_before_process_us = Time.get_ticks_usec()


func _first_physics() -> void:
	if _before_physics_us == 0:
		_before_physics_us = Time.get_ticks_usec()


func _opening() -> void:
	_before_draw_us = Time.get_ticks_usec()


func _interval(later: int, earlier: int) -> float:
	return snappedf(float(later - earlier) * 0.001, 0.01)


func _frame() -> void:
	var now: int = Time.get_ticks_usec()
	if _timing and _enforce_draw and _last_us > 0:
		_tally += 1
		var delta_us: int = now - _last_us
		var title: bool = _stage.active and _stage.preparing
		var film: bool = _stage.active and not title
		var inspect: bool = title or delta_us >= 50000
		var first: PackedStringArray = []
		if not _stage.active:
			for key: String in _joins:
				if not _first.has(key):
					first.append(key)
			for event: StringName in _events:
				if not _first.has(String(event)):
					first.append(String(event))
			if _prior != mission.phase:
				_prior = mission.phase
				first.append("phase." + String(_prior))
		if inspect or not first.is_empty():
			var early: int = maxi(_before_physics_us, _last_us)
			var data: Dictionary = {
				"n": _updates, "s": snappedf(_game_t, 0.001), "gap": _interval(now, _last_us),
				"order": _stage.index, "film": film, "title": title, "phase": String(mission.phase),
				"before_process": _interval(_before_process_us, _last_us),
				"physics": _interval(_before_process_us, early) if early > _last_us else 0.0,
				"before_draw": _interval(_before_draw_us, _before_process_us),
				"draw": _interval(now, _before_draw_us), "joined": _joins.duplicate(),
				"prior": _last_joins.duplicate(), "events": _events.duplicate(),
				"last_events": _last_events.duplicate()
			}
			if title:
				_warm_rows.append(data)
			elif inspect:
				_outliers.append(data)
			for key: String in first:
				_first[key] = data
	_last_joins = _joins
	_joins = []
	_before_physics_us = 0
	super._frame()
