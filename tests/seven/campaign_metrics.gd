extends "res://tests/seven/through_ticket.gd"
## Entry-to-journal integration in a disposable editor profile. Use the real
## missing-Host path and the built-in editor preview. Never create a receipt.

const TRAIL := "user://field_review/run0.jsonl"
const OUTPUT := "res://game/greyline/analytics/campaign_output.gd"
const MONITOR := "res://addons/gamewave_sdk/monitoring/gamewave_monitoring.gd"
var _observer: Node
var _rows: Array[Dictionary] = []
var _signals: Array[String] = []
var _payload := ""
var _cold: bool
var _app_forward: int = 0
var _window_forward: int = 0


func _run() -> void:
	u = Util.new(self)
	if not u.out_dir.is_absolute_path() or not OS.has_feature("editor"):
		quit(2)
		return
	seed(424242)
	_draw = true
	_cold = "cold" in OS.get_cmdline_user_args()
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	_panel = game.ticket
	_menu = menus.v2_main_menu()
	_observer = game.campaign_metrics
	for frame in 1200:
		if not game.boot_loading():
			break
		await process_frame
	game.settings.path = u.out_dir.path_join("profile.cfg")
	await _draws(8)
	u.check(_observer != null and _observer.output.channel == "test", "isolated campaign entry")
	u.check(_observer.output._monitor == null, "no SDK sink for test entry")
	u.check(_count("ready") == 0 and paused, "station not playable")
	# The host may keep focus on the creator's preview. Exercise explicit
	# notification transitions on the observer without changing any window.
	u.data["entry_focus"] = [_observer._focused, _observer._window_active, _observer._awake]
	process_frame.connect(_forwarded_focus)
	await _draws(2)
	u.check(_count("ready") == 0, "focus never makes a menu playable")
	# Same public monitoring node as in production, but standalone, no sink,
	# no timer and a deliberately tiny local quota.
	var client: Node = load(MONITOR).new()
	root.add_child(client)
	client.configure(
			{
				"report_interval_seconds": 0.0,
				"stdout_enabled": false,
				"max_events_per_minute": 12 if _cold else 1,
			}
	)
	client.event_ready.connect(_on_event)
	_observer.output._monitor = client
	await _belfry()
	if u.failures.is_empty():
		await _foundry()
	if u.failures.is_empty():
		await _crossings()
	if u.failures.is_empty():
		await _finale()
	game.open_main_menu()
	await _draws(4)
	if process_frame.is_connected(_forwarded_focus):
		process_frame.disconnect(_forwarded_focus)
	u.data["controlled_focus_in"] = [_app_forward, _window_forward]
	_observer.output._monitor = null
	client.queue_free()
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	_read()
	var total := {}
	for row: Dictionary in _rows:
		total[row.event] = int(total.get(row.event, 0)) + 1
		u.check(row.channel == "test" and row.run == _rows[0].run, "single test trail")
	u.data["events"] = total
	u.data["local_signals"] = _signals
	u.check(_rows[-1].event == "stop", "clean journal close")
	u.check(
			_count("ready") == (8 if _cold else 7),
			"eligible starts, including one restart and a restore"
	)
	u.check(_count("end", "reason", "win") == 2, "only guarded wins")
	u.check(_count("continue") == 1 and _count("death") == 1, "one revived life")
	u.check(_count("end", "reason", "restart") == 1, "one actual restart")
	u.check(_count("gate", "result", "approved") == 0, "preview never classified as approval")
	for kind: String in ["opening", "ending", "replay", "transit2", "transit3", "transit4", "transit5"]:
		var phases: Array[String] = []
		for row: Dictionary in _rows:
			if row.event == "film" and row.film == kind:
				phases.append(row.phase)
		var expected := ["start", "first", "finish" if kind.begins_with("transit") else "skip"]
		if kind == "opening":
			expected.append_array(["start", "first", "skip"])
		elif kind == "transit4" and _cold:
			expected.append_array(["start", "first", "finish"])
		u.check(phases == expected, kind + " owns each start, drawn frame and terminal")
	u.check(_count("film") == (27 if _cold else 24), "no extra story or transition records")
	if _cold:
		u.check(
				"field_gate_v1" in _signals and "field_outcome_v1" in _signals,
				"all SDK event families"
		)
		u.check(_observer_payload_safe(), "no local launch or attempt in outcome")
	var trail := FileAccess.get_file_as_string(TRAIL)
	u.check(not trail.contains("sensitive_fixture") and not trail.contains("res://"), "privacy")
	var copy := FileAccess.open(u.out_dir.path_join("campaign.jsonl"), FileAccess.WRITE)
	copy.store_string(trail)
	copy.close()
	_storage_checks()
	u.finish("CAMPAIGN_METRICS_RESULT")


# The editor or a different app can take window focus while check runs.
# Drive foreground only in this fixture, never focus a real window. Disable
# this helper entirely for the interleaved loss/recovery assertions below.
func _forwarded_focus() -> void:
	if not _observer._focused:
		_app_forward += 1
		_observer._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	if not _observer._window_active:
		_window_forward += 1
		_observer._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)


func _observer_payload_safe() -> bool:
	return not _payload.contains(_rows[0].run) and not _payload.contains("attempt")


func _on_event(event: String, payload: Dictionary) -> void:
	_signals.append(event)
	_payload = JSON.stringify(payload)


func _read() -> void:
	_rows.clear()
	var file := FileAccess.open(TRAIL, FileAccess.READ)
	if file == null:
		return
	while file.get_position() < file.get_length():
		var row: Dictionary = JSON.parse_string(file.get_line())
		_rows.append(row)
	file.close()


func _count(event: String, key: String = "", value: Variant = null) -> int:
	_read()
	var total: int = 0
	for row: Dictionary in _rows:
		if row.event == event and (key == "" or row.get(key) == value):
			total += 1
	return total


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)


func _belfry() -> void:
	_tap(_menu.induction_button)
	if not await _reach_play(1):
		return
	(
			u.data["opening_focus"]
	) = [_observer._focused, _observer._window_active, _observer._awake, _observer.play_state]
	u.check(_count("ready") == 1, "one playable opening")
	u.check(_count("film", "phase", "first") == 1, "opening visible before play")
	u.check(_signals == ["field_ready_v1"], "public event_ready signal")
	u.check(
			_payload.contains("chapter") and not _payload.contains(_rows[0].run),
			"local-only nonce"
	)
	var steps := _count("step")
	game.objective.changed.emit(game.objective.step_id, "sensitive_fixture")
	u.check(steps == _count("step"), "same objective cannot advance on text changes")
	var position: Vector3 = game.player.global_position
	_key(KEY_W, true)
	await u.frames(12)
	_key(KEY_W, false)
	await _draws(5)
	u.check(game.player.global_position.distance_to(position) > 0.05, "real W moved player")
	u.check(_count("action") == 1, "one effective action")
	var before: int = _observer.output.written
	for pressed: bool in [true, false]:
		var shot := InputEventMouseButton.new()
		shot.button_index = MOUSE_BUTTON_LEFT
		shot.pressed = pressed
		shot.position = Vector2(root.size) * 0.5
		Input.parse_input_event(shot)
		await u.frames(8 if pressed else 3)
	u.check(_observer._counts.counts.get("shots", 0) > 0, "actual weapon discharge counted")
	u.check(_observer.output.written == before, "no event traffic per shot")
	game.pause()
	await _draws(4)
	var clock: int = _observer._active_ms
	await _draws(8)
	u.check(paused and _observer._active_ms == clock, "pause excluded")
	game.resume()
	await _draws(3)
	game.restart_level()
	if not await _reach_play(1):
		return
	u.check(_count("ready", "source", "restart") == 1, "restart remounted")
	if not _cold:
		u.check(_signals.size() == 1 and _observer.output.declined >= 1, "SDK quota observed")
	u.check(_observer.output.limited >= 1, "local budget observed")
	game.open_main_menu()
	await _draws(5)


func _foundry() -> void:
	_tap(_menu.foundry_button)
	if not await _reach_play(2):
		return
	OS.set_environment("GW_DEBUG_CHECKPOINT", "deny")
	mission._shut_valve(&"high" if _cold else &"low")
	await _draws(5)
	u.check(mission.has_checkpoint() and _count("checkpoint") == 1, "first physical wheel")
	game.player.invulnerable = false
	game.player.take_damage(
			999.0,
			game.player.global_position,
			&"d54_steam" if _cold else &"sensitive_fixture"
	)
	await _draws(5)
	u.check(
			not game.player.alive
			and _count("death", "cause", "d54_steam" if _cold else "other") == 1,
			"sanitized death"
	)
	game.continue_from_checkpoint()
	await _draws(8)
	u.check(game.player.alive and _count("continue", "life", 2) == 1, "same attempt playable")
	u.check(_count("ready", "chapter", 2) == 1, "checkpoint not a new attempt")
	game.player.invulnerable = true
	mission._shut_valve(&"low" if _cold else &"high")
	mission._start_core()
	if not await _wait_panel():
		return
	u.check(_count("gate", "site", "wheels") == 2, "wheels reached before first decision")
	_tap(_panel.proceed)
	if not await _wait_panel():
		return
	u.check(_count("gate", "result", "unresolved") == 2, "explicit retry, no extra checks")
	_tap(_panel.leave)
	await _draws(8)
	u.check(menus.v2_menu_visible() and _count("gate", "result", "back") == 1, "explicit back")
	OS.unset_environment("GW_DEBUG_CHECKPOINT")
	if _cold:
		_tap(_menu.registry_button)
		if not await _reach_play(4):
			return
		game.open_main_menu()
		await _draws(5)
	_tap(_menu.foundry_button)
	if not await _wait_panel(true):
		return
	var old: Node = game.level
	_tap(_panel.proceed)
	if not await _reach_play(2):
		return
	if _cold:
		u.check(
				not is_instance_valid(old) and _count("reuse") == 0,
				"cold restore replaces old map"
		)
	else:
		u.check(old == game.level and _count("reuse") == 1, "warm return keeps old map")
	u.check(_count("ready", "source", "restored") == 1, "playable after actual restoration")
	u.check(_count("checkpoint") == 2, "no restored checkpoint credit")
	u.check(
			_observer._checkpoint == mission.checkpoint_id and _observer._checkpoint != &"none",
			"restored location available"
	)
	game._on_v2_completed(mission.stats)
	game._on_v2_completed(mission.stats)
	await _draws(5)
	u.check(_count("end", "reason", "win") == 1, "guarded win counted once")


func _crossings() -> void:
	OS.set_environment("GW_DEBUG_CHECKPOINT", "deny")
	_tap(menus._field_end.forward)
	if not await _wait_panel():
		return
	u.check(_count("film", "film", "transit3") == 0, "unresolved request has no film")
	_tap(_panel.leave)
	await _draws(6)
	u.check(_count("film", "film", "transit3") == 0, "declined crossing has no film")
	u.check(_count("ready", "chapter", 3) == 0, "blocked entry excluded")
	OS.unset_environment("GW_DEBUG_CHECKPOINT")
	_tap(menus._field_end.forward)
	if not await _reach_play(3):
		return
	u.check(_count("ready", "source", "next") == 1, "real continuation after retry")
	mission._on_lever(&"s1" if _cold else &"s2")
	mission._on_lever(&"s2" if _cold else &"s1")
	await _draws(5)
	game.open_main_menu()
	await _draws(6)
	process_frame.disconnect(_forwarded_focus)
	var entries: int = _count("ready")
	_observer._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	_tap(_menu.registry_button)
	if not await _reach_play(4):
		return
	u.check(entries == _count("ready"), "window loss blocks eligibility")
	_observer._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_observer._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	await _draws(2)
	u.check(entries == _count("ready"), "application still lacks focus")
	_observer._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	u.check(entries == _count("ready"), "focus cannot substitute for a draw")
	await _draws(4)
	u.check(entries + 1 == _count("ready"), "first focused draw")
	_observer._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	var clock: int = _observer._active_ms
	await _draws(3)
	u.check(_observer._active_ms == clock and not _observer._counts.active, "suspended combat")
	_observer._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	await _draws(2)
	u.check(_observer._counts.active, "window recovered")
	process_frame.connect(_forwarded_focus)
	game.open_main_menu()
	await _draws(6)
	u.check(_count("ready", "chapter", 4) == (2 if _cold else 1), "fourth chapter selection")


func _finale() -> void:
	_tap(_menu.dawn_button)
	if not await _reach_play(5):
		return
	mission._finish()
	for frame in 900:
		await process_frame
		if _cinema.active and _cinema.index == 53 and _cinema.elapsed > _cinema.skip_guard + 0.25:
			break
	u.check(
			_count("roll_call") == 1 and _count("end", "reason", "win") == 1,
			"roll call before win"
	)
	_cinema.skip()
	await _draws(8)
	u.check(mission.finished_run and _count("end", "reason", "win") == 2, "ending to victory")
	var report: Control = menus._field_end
	await create_timer(0.7).timeout
	_tap(report.replay)
	for frame in 360:
		await process_frame
		if is_instance_valid(report._screen) and report._screen._last_time >= 0.45:
			break
	u.check(_count("film", "film", "replay") == 2, "started and decoded first optional frame")
	_key(KEY_ESCAPE, true)
	await process_frame
	_key(KEY_ESCAPE, false)
	await _draws(8)
	u.check(report.visible and not is_instance_valid(report._screen), "replay returned to report")


func _storage_checks() -> void:
	var script: Script = load(OUTPUT)
	var folder: String = u.out_dir.path_join("rotation")
	for i in 10:
		var stream: RefCounted = script.new()
		stream._open(folder)
		stream.record("launch", { "attempt": i })
		stream.close()
		stream.close()
	u.check(DirAccess.get_files_at(folder).size() == 8, "eight bounded slots")
	for slot in 8:
		var row: Dictionary = JSON.parse_string(
				FileAccess.get_file_as_string(folder.path_join("run%d.jsonl" % slot))
		)
		u.check(row.attempt == 9 - slot, "rotation in launch order")
	var unavailable: RefCounted = script.new()
	unavailable._open(folder.path_join("run0.jsonl"))
	unavailable.record("launch", {})
	u.check(unavailable.written == 0, "unavailable storage is nonfatal")
	var full: RefCounted = script.new()
	full._open(folder)
	full.record("launch", { "test": "a".repeat(512 * 1024) })
	full.close()
	u.check(
			FileAccess.get_file_as_string(folder.path_join("run0.jsonl")).contains("limit"),
			"explicit cap"
	)
	var marker := FileAccess.open("user://field_review/disabled", FileAccess.WRITE)
	marker.close()
	var off: RefCounted = script.new()
	off.begin(root)
	off.record("launch", {})
	u.check(off.written == 0 and off._monitor == null, "disable marker")
	off.close()
	u.check(
			DirAccess.remove_absolute("user://field_review/disabled") == OK,
			"isolated marker cleaned"
	)
