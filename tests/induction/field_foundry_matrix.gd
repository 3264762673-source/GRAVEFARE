extends "res://tests/induction/field_foundry_run.gd"
## Fresh process per sample. Record actual display intervals on the menu handoff,
## individual story cuts and playable portions on both routes.

var _last_us: int
var _times: Dictionary[String, Array] = {}
var _worst: Array[Dictionary] = []
var _visible_slow: Array[Dictionary] = []
var _pre_draw_us: int = 0
var _displayed: int
var _menu_at: int
var _first_title: float
var _tier: StringName
var _primed: bool
var _live_samples: int
var _flow_draws: int
var _flow_leaks: int
var _flow_return: Array[float] = []
var _first_return: bool
var _valve_cuts: int
var _covered_sets: Array[StringName] = []
var _uncovered: int


func _result_marker() -> String:
	return "FOUNDRY_MATRIX_RESULT"


func _enter(_timed: bool) -> void:
	_tier = StringName(_arg("tier", "low"))
	game.graphics.apply(_tier)
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68.0, 0.0, 68.0, 24.0)
	await u.frames(18)
	RenderingServer.frame_pre_draw.connect(_before_draw)
	RenderingServer.frame_post_draw.connect(_display)
	_menu_at = Time.get_ticks_usec()
	await super._enter(true)
	orders.finished.connect(_cut_complete)
	u.check(game.graphics.setting == _tier, "preset held across map entry")


func _cut_complete() -> void:
	# A skipped transition can begin and end between two post-draw callbacks.
	# Anchor the six samples to the actual completion event, once per valve.
	if orders.index in [21, 22]:
		_valve_cuts += 1
		_first_return = true


func _from_menu() -> void:
	var button: Button = menus.v2_main_menu().foundry_button
	u.check(button.is_visible_in_tree(), "direct second chapter entry visible")
	for down: bool in [true, false]:
		var tap := InputEventScreenTouch.new()
		tap.index = 0
		tap.pressed = down
		tap.position = button.get_global_rect().get_center()
		root.push_input(tap, true)
	var stop: int = Time.get_ticks_msec() + 30000
	while game.level_path != game.foundry_path and Time.get_ticks_msec() < stop:
		await process_frame
	if game.level_path != game.foundry_path:
		u.check(false, "chapter selection timed out")
		u.finish(_result_marker())
		return


func _before_draw() -> void:
	_pre_draw_us = Time.get_ticks_usec()


func _display() -> void:
	var now: int = Time.get_ticks_usec()
	var elapsed: float = (now - _last_us) * 0.001
	_last_us = now
	if orders == null or not is_instance_valid(orders):
		return
	if _first_title <= 0.0:
		_first_title = float(now - _menu_at) * 0.001
	var segment: String = "play"
	if orders.active:
		segment = "title" if orders.preparing else "cut%d" % orders.index
	elif not game.last_results.is_empty():
		segment = "end"
	var flow: MeshInstance3D = orders.get_node("Camera/SurfaceProof/Coolant")
	if orders.preparing:
		for item: NodePath in [
				^"../RailSet/Passengers", ^"RailDrama/Quay/MaintenanceWalk",
				^"RailDrama/Quay/Infinity/Spill"
		]:
			var prop: Node3D = orders.get_node(item)
			if prop.is_visible_in_tree():
				_covered_sets.append(prop.name)
				if (
						orders.get_node("HudLayer/Film/Shutter").color.a < 0.999
						or orders.get_node("Dialogue").playing
						or orders.elapsed > 0.0 or not paused
				):
					_uncovered += 1
	if flow.is_visible_in_tree():
		_flow_draws += 1
		var source: MeshInstance3D = level.get_node("Pipes/Low/Flow/Flow_0")
		var shutter: ColorRect = orders.get_node("HudLayer/Film/Shutter")
		if (
				segment != "title" or shutter.color.a < 0.999 or source.is_visible_in_tree()
				or flow.mesh != source.mesh or flow.get_active_material(0) != source.get_active_material(0)
				or not paused
		):
			_flow_leaks += 1
	if _first_return and _flow_return.size() < 6:
		u.check(not orders.active and player.camera.current, "live camera on valve return")
		_flow_return.append(snappedf(elapsed, 0.01))
	if not _primed:
		var heat: Node = level.get_node("MonsterPrewarm")
		for sample: Node in heat._spawned:
			if sample.is_in_group(&"enemy") or sample.can_process():
				_live_samples += 1
		if heat.done:
			_primed = true
			u.data["prepared_at"] = _displayed
			u.check(orders.active and mission.stats.time == 0.0, "complete before combat")
			u.check(heat.drawn.size() == heat.scene_paths.size() + heat.FX_PATHS.size(), "all surfaces")
			u.check(not heat.is_processing() and not heat._light.visible, "retired offscreen pass")
	if not _times.has(segment):
		_times[segment] = []
	_times[segment].append(elapsed)
	_displayed += 1
	if elapsed > 50.0:
		var row: Dictionary = {
			"segment": segment,
			"ms": snappedf(elapsed, 0.01),
			"shot": snappedf(orders.elapsed, 0.01),
			"world": snappedf(mission.stats.time, 0.01),
			"enemies": mission.alive_count(),
			"position": str(player.global_position.snappedf(0.05)),
			"frame": _displayed,
			"host_draw_ms": snappedf(float(now - _pre_draw_us) * 0.001, 0.01),
		}
		if segment != "title" and _visible_slow.size() < 96:
			_visible_slow.append(row)
		_worst.append(row)
		_worst.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.ms > b.ms)
		if _worst.size() > 12:
			_worst.pop_back()


func _journey() -> void:
	await super._journey()
	RenderingServer.frame_post_draw.disconnect(_display)
	RenderingServer.frame_pre_draw.disconnect(_before_draw)
	u.check(_primed and _live_samples == 0, "no targetable offscreen samples")
	u.check(
			_covered_sets == [&"Passengers", &"MaintenanceWalk", &"Spill"] and _uncovered == 0,
			"one silent and covered draw per train and exterior setup"
	)
	u.check(_flow_draws == 1 and _flow_leaks == 0, "actual flow drawn once under cover")
	u.check(_flow_return.size() == 6, "six intervals after the first valve cut")
	u.check(_valve_cuts == 1, "one first-valve film completion")
	u.data["valve_return_ms"] = _flow_return
	var numbers: Dictionary = {}
	for key: String in _times:
		var frames: Array = _times[key]
		frames.sort()
		var n: int = frames.size()
		numbers[key] = {
			"n": n,
			"p50": snappedf(frames[n >> 1], 0.01),
			"p95": snappedf(frames[int(n * 0.95)], 0.01),
			"p99": snappedf(frames[int(n * 0.99)], 0.01),
			"max": snappedf(frames[-1], 0.01),
		}
	u.data["timings"] = numbers
	u.data["slow"] = _worst
	u.data["visible_slow"] = _visible_slow
	u.data["menu_to_title"] = _first_title
	u.data["quality"] = _tier
	u.data["resolution"] = str(root.size)
	u.check(not OS.get_cmdline_args().has("--fixed-fps"), "actual clock only")
	u.check(_displayed > 300 and numbers.get("play", {}).get("n", 0) > 180, "real rendered frames")
	u.check(not menus.v2_end_button(&"next").is_visible_in_tree(), "no link to a third chapter")
	u.check(menus.v2_end_button(&"retry").is_visible_in_tree(), "play again is available")
	u.check(menus.v2_end_button(&"menu").is_visible_in_tree(), "main menu is available")
