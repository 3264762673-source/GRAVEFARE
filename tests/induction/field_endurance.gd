extends "res://tests/d54/m1_check.gd"
## Run multiple independent first-level sessions in a single process. The pilot
## only writes player intent. Record one durable line per attempt, including
## frame pacing only when a real viewport is drawing and time is not fixed.

const SIZES: Array[Vector2i] = [Vector2i(844, 390), Vector2i(1280, 720), Vector2i(932, 430), Vector2i(740, 360), Vector2i(1024, 768)]
const TIERS: Array[StringName] = [&"low", &"medium", &"high"]
var _timing: bool
var _last_us: int
var _frames_ms: Array[float] = []
var _draw_calls: Array[float] = []
var _ordered_ms: Array[float] = []
var _visible_film_ms: Array[float] = []
var _slow_frames: Array[Dictionary] = []
var _slow_counts: Dictionary[String, int] = {}
var _events: Array[StringName] = []
var _last_events: Array[StringName] = []
var _stage: Node
var _record: FileAccess
var _rendered: bool
var _enforce_draw: bool
var _changes: int = 0
var _updates: int = 0


func _run() -> void:
	u = Util.new(self)
	var tag: String = _arg("tag", str(int(Time.get_unix_time_from_system()))).validate_filename()
	u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/endurance").path_join(tag)
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_record = FileAccess.open(u.out_dir.path_join("attempts.jsonl"), FileAccess.WRITE)
	_rendered = DisplayServer.get_name() != "headless"
	_enforce_draw = _rendered and not OS.get_cmdline_args().has("--fixed-fps")
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	objective = game.get_node("ObjectiveState")
	if not _rendered:
		game.open_main_menu()
	for frame in 900:
		if not _rendered or not game.boot_loading():
			break
		await process_frame
	var original_quality: StringName = game.graphics.setting
	var attempts: int = clampi(int(_arg("attempts", "1")), 1, 600)
	var seed_start: int = int(_arg("seed", "5401"))
	var until: int = int(_arg("until", "0"))
	var start_time: float = Time.get_unix_time_from_system()
	var finished: int = 0
	var maximum_orphans: int = 0
	var minimum_orphans: int = 99999999
	game.touch.force_visible = true
	process_frame.connect(_update)
	if _enforce_draw:
		RenderingServer.frame_post_draw.connect(_frame)
		# Observe only. Keep the exact gameplay bus and its payloads untouched.
		var bus: Node = root.get_node("CombatEvents")
		for entry: Dictionary in bus.get_signal_list():
			var id: StringName = entry.name
			if id in [&"enemy_state_changed", &"enemy_cue", &"enemy_attack"]:
				bus.connect(id, _note_enemy.bind(id))
			elif id in [&"weapon_fired",
					&"melee_swung", &"hit_landed", &"surface_hit", &"enemy_killed", &"explosion",
					&"player_damaged", &"execution_started", &"pickup_collected", &"reload_started"]:
				bus.connect(id, _note_event.bind(id).unbind(entry.args.size()))
	for i in attempts:
		if until > 0 and Time.get_unix_time_from_system() > until - 135:
			break
		if FileAccess.file_exists(u.out_dir.path_join("stop")):
			break
		var selected: StringName = StringName(_arg("tier", String(TIERS[i % TIERS.size()])))
		var row: Dictionary = await _attempt(i, seed_start + i, selected)
		_record.store_line(JSON.stringify(row))
		_record.flush()
		print("FIELD_ATTEMPT ", JSON.stringify(row))
		maximum_orphans = maxi(maximum_orphans, row.orphans)
		minimum_orphans = mini(minimum_orphans, row.orphans)
		finished += 1
		if not row.won or not u.failures.is_empty():
			break
	process_frame.disconnect(_update)
	if _enforce_draw:
		RenderingServer.frame_post_draw.disconnect(_frame)
	_record.close()
	game.graphics.apply(original_quality)
	game.open_main_menu()
	await u.frames(5)
	u.data["attempts"] = finished
	u.data["elapsed_s"] = snappedf(Time.get_unix_time_from_system() - start_time, 0.1)
	u.data["rendered"] = _rendered
	u.check(finished > 0, "at least one completed attempt")
	u.check(maximum_orphans - minimum_orphans < 10, "stable orphan count across attempts")
	u.finish("FIELD_ENDURANCE_RESULT")


func _update() -> void:
	if _timing and _enforce_draw:
		_updates += 1


func _note_event(id: StringName) -> void:
	if _timing and not _events.has(id):
		_events.append(id)


func _note_enemy(enemy: Node3D, moment: StringName, id: StringName) -> void:
	if not _timing:
		return
	var archetype: StringName = &"unknown"
	if is_instance_valid(enemy):
		var data: Resource = enemy.get(&"data") as Resource
		if data != null:
			archetype = data.get(&"id")
	_note_event(StringName("%s:%s:%s" % [id, archetype, moment]))


func _frame() -> void:
	if not _timing or not _enforce_draw:
		return
	var now: int = Time.get_ticks_usec()
	if _last_us > 0:
		var gap: float = float(now - _last_us) / 1000.0
		if gap >= 50.0:
			_trace_delay(gap)
		if _stage.active:
			_ordered_ms.append(gap)
			if not _stage.preparing:
				_visible_film_ms.append(gap)
		else:
			_frames_ms.append(gap)
			var count: float = root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
			if not _draw_calls.is_empty() and count != _draw_calls.back():
				_changes += 1
			_draw_calls.append(count)
	_last_us = now
	var buffer: Array[StringName] = _last_events
	_last_events = _events
	_events = buffer
	_events.clear()


## Keep the raw outliers bounded. The order that was active on presentation
## separates title preparation from a visible camera cut and a live encounter.
func _trace_delay(gap: float) -> void:
	var part: String = "play"
	if _stage.active:
		part = "title" if _stage.preparing else "film"
	_slow_counts[part] += 1
	var record: Dictionary = {
		"ms": snappedf(gap, 0.01), "part": part, "order": _stage.index,
		"phase": mission.phase, "enemies": mission.alive_count(), "frame": _updates,
		"game_s": snappedf(_game_t, 0.01), "shot_s": snappedf(_stage.elapsed, 0.01),
		"position": str(player.position.snappedf(0.1)),
		"events": _events.duplicate(), "previous": _last_events.duplicate(),
		"draws": root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
	}
	_slow_frames.append(record)
	_slow_frames.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.ms > b.ms)
	if _slow_frames.size() > 32:
		_slow_frames.pop_back()


func _percentiles(values: Array[float]) -> Array[float]:
	var result: Array[float] = []
	if values.is_empty():
		return result
	values.sort()
	for p: float in [0.5, 0.95, 0.99, 1.0]:
		result.append(snappedf(values[ceili(values.size() * p) - 1], 0.01))
	return result


func _reset_pilot(aim_seed: int) -> void:
	rng.seed = aim_seed
	_game_t = 0.0
	_pilot_done = false
	_target = null
	_target_seen_at = 0.0
	_aim_offset = Vector2.ZERO
	_path = PackedVector3Array()
	_path_i = 0
	_path_goal = Vector3.INF
	_path_age = 0.0
	_interact_cd = 0.0
	_stuck_t = 0.0
	_stuck_pos = Vector3.ZERO
	_unstick_left = 0.0
	_unstick_dir = Vector2.ZERO
	_tele_seen.clear()
	_tele_done.clear()
	phase_times.clear()
	deaths.clear()
	_frames_ms.clear()
	_draw_calls.clear()
	_ordered_ms.clear()
	_visible_film_ms.clear()
	_slow_frames.clear()
	_events.clear()
	_last_events.clear()
	_slow_counts = {"title": 0, "film": 0, "play": 0}
	_last_us = 0
	_changes = 0
	_updates = 0


func _attempt(i: int, aim_seed: int, tier: StringName) -> Dictionary:
	_reset_pilot(aim_seed)
	if not _rendered:
		root.size = SIZES[i % SIZES.size()]
	var unlock: int = game.settings.campaign_unlocked
	var best: Dictionary = game.settings.campaign_best.duplicate(true)
	var training: bool = game.settings.training_done
	game.graphics.apply(tier)
	await u.frames(5)
	var start: int = Time.get_ticks_usec()
	game.start_induction()
	var start_ms: float = (Time.get_ticks_usec() - start) / 1000.0
	level = game.level
	mission = level.get_node("Mission")
	_stage = level.get_node("Orders")
	player = game.player
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	mission.completed.connect(_on_pilot_completed)
	mission.phase_changed.connect(_on_pilot_phase)
	var seen: Array[int] = []
	var skipped: int = 0
	var peak: int = 0
	var first_ms: float = -1.0
	# Cross the three skip patterns with all three presets every nine attempts.
	var policy: int = int(_arg("skip", str((i + floori(i / 3.0)) % 3)))
	_timing = true
	for tick in 13200:
		await physics_frame
		if not player.camera.global_transform.is_finite() or not player.view_model.transform.is_finite():
			u.check(false, "non-finite camera or arms on tick %d" % tick)
			break
		if _pilot_done or not player.alive:
			break
		if first_ms < 0.0 and _last_us > 0:
			first_ms = float(_last_us - start) / 1000.0
		if _stage.active:
			var idx: int = _stage.index
			if not seen.has(idx):
				seen.append(idx)
				u.check(paused and root.get_camera_3d() == _stage.get_node("Camera"), "order %d owns camera" % idx)
			if (policy == 1 or (policy == 2 and (i + idx) % 2 == 0)) and _stage.elapsed > 0.28:
				_stage.skip()
				skipped += 1
			continue
		var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
		_game_t += dt
		peak = maxi(peak, mission.alive_count())
		_pilot(dt)
		if mission.step == 3 and not mission.spawned_segments.has(&"gallery3") and i % 4 != 3:
			intent.reload = true
	_timing = false
	await u.frames(10)
	var won: bool = _pilot_done and game.last_results.get("won", false)
	u.check(won, "pilot reaches exit (seed %d)" % aim_seed)
	u.check(peak <= 7 and peak > 0, "enemy cap")
	u.check(seen == range(13), "orders in sequence")
	u.check(game.settings.campaign_unlocked == unlock and game.settings.campaign_best == best and game.settings.training_done == training, "progress isolated")
	if _enforce_draw:
		# A hidden or covered window can continue to simulate with stale counters.
		var presented: int = _frames_ms.size() + _ordered_ms.size()
		u.check(presented > 120 and presented >= 0.9 * _updates, "renderer active for at least 90 percent of updates")
		u.check(_changes >= 60, "draw counters respond to encounters and movement")
	var row: Dictionary = {
		"index": i, "policy": policy, "time": Time.get_datetime_string_from_system(true), "aim_seed": aim_seed,
		"tier": tier, "viewport": [root.size.x, root.size.y], "won": won, "alive": player.alive,
		"phase": mission.phase, "position": str(player.position.snappedf(0.1)), "stats": mission.stats.duplicate(),
		"orders": seen, "skips": skipped, "phase_s": phase_times.duplicate(),
		"entry_call_ms": snappedf(start_ms, 0.1), "wall_s": snappedf(float(Time.get_ticks_usec() - start) / 1000000.0, 0.1),
		"objects": Performance.get_monitor(Performance.OBJECT_COUNT), "orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"memory_mb": snappedf(float(OS.get_static_memory_usage()) / 1048576.0, 0.1),
		"nodes": get_node_count(), "errors": u.failures.duplicate(),
	}
	if _enforce_draw:
		row["first_draw_ms"] = snappedf(first_ms, 0.1)
		row["updates"] = _updates
		row["draw_changes"] = _changes
		row["presented"] = _frames_ms.size() + _ordered_ms.size()
		row["samples"] = _frames_ms.size()
		row["play_ms"] = _percentiles(_frames_ms)
		row["stage_ms"] = _percentiles(_ordered_ms)
		row["film_ms"] = _percentiles(_visible_film_ms)
		row["film_samples"] = _visible_film_ms.size()
		row["slow_counts"] = _slow_counts.duplicate()
		row["longest_frames"] = _slow_frames.duplicate()
		row["draws"] = _percentiles(_draw_calls)
	return row
