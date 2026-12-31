extends SceneTree

# A real scene and real pre/post draw callbacks with an in-memory host.
const Profile := preload("res://addons/gamewave_sdk/platform/adapters/godot/controlled_profile_transport.gd")
class Host extends RefCounted:
	signal player_data_received(message: Dictionary)
	var entries := 0
	var input_enabled := false
	var uploaded: Array = []
	func get_protocol() -> int: return 2
	func get_launch_context() -> Dictionary:
		return {"bridge_protocol": 2, "game_id": "game", "client_release_id": "release",
			"user_id": "user", "client_instance_id": "instance", "runtime_kind": "client_only"}
	func player_data() -> void: pass
	func report_gameplay_entered() -> void: entries += 1
	func is_gameplay_input_enabled() -> bool: return input_enabled
	func get_lifecycle_context() -> Dictionary: return {"entry_source": "direct", "effective_playtime": true}
	func submit_batch(events: Array) -> SdkDataResult:
		uploaded.append_array(events.duplicate(true))
		return SdkDataResult.success({"accepted": events.size(), "rejected": 0, "duplicates": 0})

var host := Host.new()
var gate: Node
var runtime: Node
var scene: Node
var states: Array[String] = []
var starts := 0
var failures := 0
var mode := ""

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _draw() -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
		await process_frame

func _receipt(value: Dictionary) -> void:
	states.append(value.status)
	if value.status == "activated":
		_check(gate.activate("a", "i", "other").error == "already_claimed", "Nested claim")
	value.status = "tampered"

func _frozen() -> void:
	_check(SessionMetrics.instance() == null, "Preview started performance monitoring")
	var observer: Node = runtime._playtime
	_check(current_scene == scene and not scene.can_process(), "Keep the waiting scene mounted and frozen")
	_check(scene.course.phase == "ready" and scene.course.elapsed == 0 and scene.course.run_ms == 0, "Gameplay advanced")
	_check(scene.audio == null and starts == 0 and scene.progress == null and scene.board == null, "Audio or cloud service started")
	_check(scene.keys.is_empty() and scene.fingers.is_empty(), "Gameplay input leaked")
	_check(host.entries == 0 and host.uploaded.is_empty() and runtime.telemetry._separate_queue.is_empty(), "Preview reported entry")
	_check(observer._scope == null and observer._pending == 0 and not observer._frame_observed, "Preview allocated a play session")

func _frames() -> int:
	var count := 0
	var events := host.uploaded.duplicate()
	for item: RefCounted in runtime.telemetry._separate_queue: events.append(item.event)
	for event in events:
		if event.event_name == "gamewave.client_lifecycle" and event.payload.action == "first_playable_frame":
			_check(event.payload.play_session_id == runtime._playtime._session, "Wrong session")
			count += 1
	return count

func _finish() -> void:
	print("PREVIEW_RESULT ", mode, " states=", states, " starts=", starts, " failures=", failures)
	quit(1 if failures else 0)

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--case="): mode = arg.trim_prefix("--case=")
	root.grab_focus()
	await process_frame
	runtime = root.get_node("Platform")
	gate = runtime.get_node("PreviewGate")
	gate.receipt.connect(_receipt)
	runtime.launch_context = {"game_id": runtime.sdk_config.game_id, "release_id": "r_fixture",
		"channel": "testing" if mode == "testing" else "public", "entry_source": "direct", "runtime_kind": "client_only"}
	runtime.client.set_identity_access_token("local-fixture")
	runtime.telemetry.configure_provider(Host.new())
	runtime.telemetry.configure_separate_provider(host)
	runtime.telemetry._work.frame_usec = 1000000
	var adapter := Profile.new(host, gate)
	root.add_child(adapter)
	_check(adapter.has_player_data(), "Controlled host fixture must support history")
	scene = load("res://scenes/Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	scene.course.cue.connect(func(cue: String) -> void:
		if cue == "start":
			starts += 1
			_check(gate.reveal("a", "i", "l").status == "starting", "Reentrant reveal"))
	var rejected: SdkDataResult = await runtime.initialize_game()
	_check(not rejected.ok and rejected.error.code == "PREVIEW_NOT_RELEASED", "Premature initialization")
	_check(GameSession.start(scene) == null and GameSession.last_start_error() == "PREVIEW_NOT_RELEASED", "Premature join")
	GameWave.set_play_state(GameWave.PlayState.PLAYING)
	runtime._playtime.sample()
	_check(runtime._playtime._play_state == GameWave.PlayState.WAITING, "Early PLAYING")
	_frozen()
	if mode in ["invalid", "headless"]:
		_check(gate.snapshot().status == "failed" and gate.activate("a", "i", "l").status == "rejected", "Fail closed")
		_finish()
		return
	_check(gate.activate("a", "i", "l").error == "not_ready", "Activation before draw")
	if mode == "early":
		gate.cancel("a", "i")
		await _draw()
		_check(states == ["cancelled"], "Late ready after cancellation")
		_frozen()
		_finish()
		return
	await _draw()
	_check(states == ["ready"] and gate.snapshot().status == "ready", "One detached ready receipt")
	_check(gate.activate("old", "i", "l").error == "stale_instance" and gate.cancel("a", "old").error == "stale_instance", "Wrong instance")
	scene.launch.pressed.emit()
	var key := InputEventKey.new()
	key.physical_keycode = KEY_ENTER
	key.pressed = true
	Input.parse_input_event(key)
	await _draw()
	key.pressed = false
	Input.parse_input_event(key)
	for i in 35: runtime._playtime.sample(Time.get_ticks_msec() + i * 1000)
	_frozen()
	if mode in ["cancel", "background", "replace"]:
		match mode:
			"cancel": gate.cancel("a", "i")
			"background": runtime.application.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
			"replace": scene.queue_free()
		await _draw()
		_check(gate.cancel("a", "i").status == "cancelled" and states == ["ready", "cancelled"], "Cancellation must be final")
		_check(gate.activate("a", "i", "l").status == "rejected" and host.entries == 0, "Late activation")
		_finish()
		return
	_check(gate.activate("a", "i", "l").status == "activated", "First claim")
	_check(gate.activate("a", "i", "l").status == "activated" and gate.activate("a", "i", "new").error == "already_claimed", "Claim race")
	_check(gate.reveal("a", "i", "wrong").error == "wrong_launch", "Stale launch")
	await _draw()
	_frozen()
	if mode == "abort":
		gate.cancel("a", "i")
		_check(gate.reveal("a", "i", "l").status == "rejected", "Late reveal")
		_frozen()
		_finish()
		return
	root.set_disable_input(true)
	_check(gate.reveal("a", "i", "l").error == "output_blocked", "Output not ready")
	root.set_disable_input(false)
	_check(gate.reveal("a", "i", "l").error == "output_blocked", "Host still blocks input")
	await _draw()
	_frozen()
	host.input_enabled = true
	_check(gate.reveal("a", "i", "l").status == "playing" and gate.reveal("a", "i", "l").status == "playing", "Single release")
	_check(SessionMetrics.instance() != null, "Released single-player entry starts monitoring")
	_check(starts == 1 and states == ["ready", "activated", "playing"], "Duplicate start")
	host.input_enabled = false
	await _draw()
	_check(host.entries == 1 and _frames() == 0, "History once and no draw while host input blocked")
	host.input_enabled = true
	await _draw()
	_check(_frames() == (0 if mode == "testing" else 1) and host.entries == 1, "First playable draw counted incorrectly")
	_check(scene.can_process() and scene.course.phase == "running" and scene.course.run_ms > 0, "Gameplay did not resume")
	_finish()
