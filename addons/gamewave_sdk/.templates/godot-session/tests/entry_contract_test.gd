extends SceneTree

## Exercise automatic entry, identity waiting and advanced target validation.
var _failures := 0
var _checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(label)
	else:
		print("PASS: " + label)

func _run() -> void:
	await process_frame
	var platform := root.get_node("Platform")
	var host := Node.new()
	root.add_child(host)
	var game := GameSession.start(host)
	var entry_transport := game.transport
	var started := game.start_operation()
	var identity_deadline := Time.get_ticks_msec() + 2000
	while platform.lifecycle_state != "waiting_identity" and Time.get_ticks_msec() < identity_deadline:
		await process_frame
	_check(not started.is_done() and platform.lifecycle_state == "waiting_identity", "Default entry waits for identity without a game-selected WorldShard")
	_check(not game.is_ready() and game.online_count == 0, "Identity waiting publishes no readiness or population")
	var left := game.leave()
	if not left.is_done(): await left.completed
	_check(left.result().ok and GameSession.instance() == null, "SDK-owned departure releases the active session")
	_check(started.is_done() and not started.result().ok, "Departure cancels unresolved default startup")
	await process_frame
	_check(host.get_child_count() == 0, "SDK-owned departure retires all entry nodes")
	_check(not is_instance_valid(entry_transport) and not host.multiplayer.has_meta(SessionTransport.META), "Departure frees its transport and clears the engine registry")
	game = GameSession.start(host, {"world_shard_id": "shard", "session_id": "assigned"})
	started = game.start_operation()
	if not started.is_done(): await started.completed
	_check(started.result().code == "SESSION_ENTRY_AMBIGUOUS", "Conflicting explicit targets fail without a fallback")
	left = game.leave()
	if not left.is_done(): await left.completed
	await process_frame
	host.queue_free()
	ProjectSettings.set_setting("session/world_shard_id", "shard")
	var explicit_host := Node.new()
	root.add_child(explicit_host)
	game = GameSession.start(explicit_host, {"session_id": "assigned"})
	await process_frame
	await process_frame
	var selection_deadline := Time.get_ticks_msec() + 2000
	while platform.lifecycle_state != "waiting_identity" and Time.get_ticks_msec() < selection_deadline:
		await process_frame
	_check(game.state() != GameSession.STATE_FAILED and platform.lifecycle_state == "waiting_identity", "Explicit assigned target overrides the project WorldShard default")
	left = game.leave()
	if not left.is_done(): await left.completed
	explicit_host.queue_free()
	await process_frame
	var scene: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(scene)
	_check(platform._playtime._play_state == GameWave.PlayState.PLAYING and not scene.gameplay_input_blocked(), "2D template leaves play state PLAYING and input unblocked")
	scene._suspend_3d_for_warmup()
	_check(platform._playtime._play_state == GameWave.PlayState.WAITING and scene.gameplay_input_blocked(), "3D warmup suspension sets play state WAITING and blocks gameplay input")
	scene._restore_3d_after_warmup()
	_check(platform._playtime._play_state == GameWave.PlayState.PLAYING and not scene.gameplay_input_blocked(), "Restoring after warmup resets play state PLAYING and unblocks gameplay input")
	scene._suspend_3d_for_warmup()
	await scene.leave()
	_check(platform._playtime._play_state == GameWave.PlayState.PLAYING and not scene.gameplay_input_blocked(), "Leaving during warmup restores play state PLAYING")
	scene.join()
	var ready_events: Array[int] = []
	scene.session.on_ready.connect(func(_context: GameSessionContext) -> void: ready_events.append(1))
	await process_frame
	await process_frame
	var deadline := Time.get_ticks_msec() + 2000
	while platform.lifecycle_state != "waiting_identity" and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(platform.lifecycle_state == "waiting_identity" and not scene.session.is_ready(), "Template waits for authenticated platform identity")
	_check(scene.submit_input({"move": Vector2.ZERO}) == ERR_UNAVAILABLE, "Gameplay input is rejected before readiness")
	scene.session.apply_connect_plan(SdkConnectPlanResult.failure("TIMEOUT", "Entry deadline expired", 408))
	platform.initialization_finished.emit(SdkDataResult.success({"status": "initialized"}))
	await process_frame
	_check(scene.session.state() == GameSession.STATE_FAILED and ready_events.is_empty(), "SDK failure retires startup before late identity completion")
	await scene.leave()
	platform.initialization_finished.emit(SdkDataResult.success({"status": "initialized"}))
	await process_frame
	_check(scene.session == null and GameSession.instance() == null and ready_events.is_empty(), "Template departure permits a fresh session and rejects late readiness")
	scene.queue_free()
	ProjectSettings.set_setting("session/world_shard_id", "")
	await process_frame
	print("ENTRY_CONTRACT_RESULT failures=%d checks=%d" % [_failures, _checks])
	quit(1 if _failures else 0)
