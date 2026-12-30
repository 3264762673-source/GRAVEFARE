extends SceneTree

## Run via session_smoke.py --rendered-entry. Only the host and upload are
## fixtures. The template joins over ENet and the SDK observes real draws.
class Host extends RefCounted:
	var input_enabled := true
	var uploaded: Array = []

	func is_gameplay_input_enabled() -> bool:
		return input_enabled

	func get_lifecycle_context() -> Dictionary:
		return {"entry_source": "direct", "effective_playtime": true}

	func submit_batch(events: Array) -> SdkDataResult:
		uploaded.append_array(events.duplicate(true))
		return SdkDataResult.success({"accepted": events.size(), "rejected": 0, "duplicates": 0})

class BlockOnEnable extends Node:
	var pause := false
	func _notification(what: int) -> void:
		if what == NOTIFICATION_ENABLED:
			if pause: get_tree().paused = true
			else: get_window().set_disable_input(true)

var _host := Host.new()
var _platform: Node
var _failed := false

func _initialize() -> void:
	_run.call_deferred()

func _draw(count: int) -> void:
	for _frame in count:
		await RenderingServer.frame_post_draw
		await process_frame

func _check_frame(label: String, state: GameWave.PlayState, expected: int) -> void:
	# Include queued observations so the check is independent of upload timing.
	var events := _host.uploaded.duplicate()
	for item: RefCounted in _platform.telemetry._separate_queue:
		events.append(item.event)
	var count := events.filter(func(event: Dictionary) -> bool:
		return event.event_name == "gamewave.client_lifecycle" and event.payload.action == "first_playable_frame").size()
	if not root.has_focus() or not root.can_draw():
		_failed = true
		push_error(label + ": the client needs a focused, drawable window")
	if _platform._playtime._play_state != state or count != expected:
		_failed = true
		push_error("%s: expected state %d and %d first playable events, got %d and %d" % [
			label, state, expected, _platform._playtime._play_state, count])

func _run() -> void:
	root.grab_focus()
	await process_frame
	_platform = root.get_node("Platform")
	_platform.configure("http://127.0.0.1:1/control", "http://127.0.0.1:1/telemetry")
	_platform.launch_context = {"game_id": _platform.sdk_config.game_id, "channel": "public",
		"runtime_kind": "world", "release_id": "r_fixture", "entry_source": "direct"}
	_platform.client.set_identity_access_token("entry-fixture")
	_platform.telemetry.configure_provider(Host.new())
	_platform.telemetry.configure_separate_provider(_host)
	# Measure draw eligibility independently of the telemetry CPU budget.
	_platform.telemetry._work.frame_usec = 1000000
	var scene: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	var preview := "--gw-preview=attempt/instance" in OS.get_cmdline_user_args()
	var gate := _platform.get_node_or_null(^"PreviewGate")
	if preview:
		await _draw(3)
		scene.join()
		_platform._playtime.sample()
		var splash := scene.get_node_or_null(^"HudLayer/PreviewSplash") as TextureRect
		if gate == null or gate.snapshot().status != "ready" or scene.session != null or scene._joining \
				or splash == null or not splash.is_visible_in_tree() or splash.texture == null or not splash.get_rect().has_area() \
				or scene._hud != null or scene.can_process() or _platform._playtime._scope != null:
			push_error("World preview must wait before entry, including local-direct")
			quit(1)
			return
		if gate.activate("attempt", "instance", "launch").status != "activated" or scene.session != null:
			push_error("Claim must leave the World frozen")
			quit(1)
			return
		var blocker := BlockOnEnable.new()
		scene.add_child(blocker)
		for pause_on_enable in [false, true]:
			blocker.pause = pause_on_enable
			var result: Dictionary = gate.reveal("attempt", "instance", "launch")
			var blocked := paused if pause_on_enable else root.is_input_disabled()
			paused = false
			root.set_disable_input(false)
			await _draw(2)
			if not blocked or result.error != "output_blocked" or gate.snapshot().status != "activated" \
					or scene.can_process() or not is_instance_valid(splash) or scene._hud != null \
					or scene._joining or scene.session != null or _platform._playtime._scope != null:
				push_error("Blocked enable started the World. Blocked %s, result %s, joining %s, session %s" % [
					blocked, result, scene._joining, scene.session != null])
				quit(1)
				return
		blocker.free()
		if gate.activate("attempt", "instance", "timer").error != "already_claimed" \
				or gate.reveal("attempt", "instance", "launch").status != "starting" or is_instance_valid(splash) \
				or gate.reveal("attempt", "instance", "launch").status != "starting":
			push_error("Reveal must begin one asynchronous join")
			quit(1)
			return
	scene._open_settings()
	_platform._playtime.sample()
	while scene.session == null or not scene.session.is_ready() or not scene._local_player_ready():
		await process_frame
	await _draw(2)
	_check_frame("READY behind settings", GameWave.PlayState.WAITING, 0)

	_host.input_enabled = false
	scene._settings_panel.close()
	await _draw(3)
	_check_frame("only host input blocked", GameWave.PlayState.PLAYING, 0)

	# Reopen after the root's _process() but before the first eligible draw.
	_host.input_enabled = true
	RenderingServer.frame_pre_draw.connect(scene._open_settings, CONNECT_ONE_SHOT)
	await _draw(1)
	_check_frame("host restored and settings reopened", GameWave.PlayState.INPUT_BLOCKED, 0)
	await _draw(2)
	_check_frame("settings still open", GameWave.PlayState.INPUT_BLOCKED, 0)
	scene._settings_panel.close()
	await _draw(6)
	_check_frame("input restored across multiple draws", GameWave.PlayState.PLAYING, 1)
	if preview and (gate.snapshot().status != "playing" or gate.snapshot().launch_id != "launch"):
		push_error("Only an input-ready session may report playing")
		_failed = true
	await scene.leave()
	if not _failed:
		print("SESSION_PLAYABLE_FRAME_OK")
