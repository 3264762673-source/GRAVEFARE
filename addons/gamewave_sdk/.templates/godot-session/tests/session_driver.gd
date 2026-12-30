extends SceneTree

## Runs the actual template. Observations use public session/entity contracts.
var _scene: Node
var _elapsed := 0.0
var _lifetime := 0.0
var _departed := false
var _rejoined := false
var _observed: GameSession
var _failure_events := 0
var _progress_status := "offline"
var _visits := 0
var _config_file := ""
var _platform: Node
var _first_ready_at := -1
var _preferences: PlayerPreferences
var _preferences_edited := false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_platform = root.get_node("Platform")
	if "--require-server-pack" in OS.get_cmdline_user_args():
		assert(OS.has_feature("dedicated_server"))
		assert(ProjectSettings.get_setting_with_override("gui/theme/custom") == "")
	print("SESSION_PROFILE " + OS.get_user_data_dir())
	if "--preferences-fixture" in OS.get_cmdline_user_args() and not "--server" in OS.get_cmdline_user_args():
		InputMap.add_action(&"preferences_fixture")
		var key := InputEventKey.new()
		key.physical_keycode = KEY_F7
		InputMap.action_add_event(&"preferences_fixture", key)
	if "--server" in OS.get_cmdline_user_args():
		for arg: String in OS.get_cmdline_user_args():
			if arg.begins_with("--config-file="): _config_file = arg.trim_prefix("--config-file=")
		if not _config_file.is_empty():
			print("SESSION_CONFIG_FIXTURE_START")
			_platform.runtime_server.game_config.configure(_config_request)
			var result: SdkGameConfigResult = await _platform.runtime_server.game_config.start()
			assert(result.ok, "Fixture configuration starts through the actual SDK reader")
			print("SESSION_CONFIG_FIXTURE_LOADED")
	_scene = load("res://scenes/Main.tscn").instantiate()
	root.add_child(_scene)
	current_scene = _scene
	if "--preferences-fixture" in OS.get_cmdline_user_args() and not "--server" in OS.get_cmdline_user_args():
		_preferences = PlayerPreferences.acquire()
	if "--require-server-pack" in OS.get_cmdline_user_args():
		assert(not ResourceLoader.has_cached("res://client/session_hud.gd"))
		assert(not ResourceLoader.has_cached("res://client/ui_fonts.gd"))
		assert(not ResourceLoader.has_cached("res://client/dynamic_bold_font.gd"))
		assert(not ResourceLoader.exists("res://themes/ui_theme.tres"))
		print("SESSION_EXPORTED_SERVER_ISOLATED")
	_scene._storage.progress_changed.connect(func(status: String, visits: int) -> void:
		_progress_status = status
		_visits = visits)

func _process(delta: float) -> bool:
	_elapsed += delta
	_lifetime += delta
	if _elapsed < 0.1 or not is_instance_valid(_scene):
		return false
	_elapsed = 0.0
	var game: GameSession = _scene.session
	if game != null and game != _observed:
		_observed = game
		game.on_failed.connect(func(_error: SessionResult) -> void: _failure_events += 1)
		game.member_joined.connect(func(member: SessionMember) -> void: print("SESSION_NOTICE " + JSON.stringify({"name": member.display_name, "action": "joined"})))
		game.member_left.connect(func(member: SessionMember) -> void: print("SESSION_NOTICE " + JSON.stringify({"name": member.display_name, "action": "left"})))
	if game != null and game.is_ready():
		if _first_ready_at < 0: _first_ready_at = Time.get_ticks_msec()
		var context := game.context()
		assert(context != null and context.game_id == root.get_node("Platform").sdk_config.game_id,
			"READY publishes the project-bound game identity")
		if _preferences != null and _preferences.sync_status.is_empty() and not _preferences_edited:
			_preferences_edited = true
			if "--preferences-edit" in OS.get_cmdline_user_args():
				assert(_preferences.set_volume(&"Master", 0.31))
				assert(_preferences.set_muted(&"Master", true))
				assert(_preferences.rebind_primary(&"preferences_fixture", KEY_F8))
			elif "--preferences-reset" in OS.get_cmdline_user_args():
				assert(_preferences.reset())
	var admitted_entities := 0
	var local_position := Vector2.ZERO
	for peer_id: int in MoveSync.all():
		if peer_id != 1:
			admitted_entities += 1
		if peer_id == _scene.multiplayer.get_unique_id():
			local_position = (MoveSync.of(peer_id) as Node2D).position
	print("SESSION_SAMPLE " + JSON.stringify({
		"state": game.state() if game != null else "OFFLINE",
		"count": game.online_count if game != null else 0,
		"entities": admitted_entities,
		"position": [local_position.x, local_position.y],
		"progress": _progress_status, "visits": _visits,
		"departed": _departed, "rejoined": _rejoined,
		"failure_events": _failure_events,
		"config_revision": _platform.game_config.snapshot().revision if _platform.game_config.snapshot() != null else "",
		"session_title": _platform.game_config.get_value("session_title"),
		"notice_history_limit": _platform.game_config.get_value("notice_history_limit"),
		"checkpoint_interval_seconds": _platform.game_config.get_value("checkpoint_interval_seconds"),
		"hud_title": _scene._hud._title.text if _scene._hud != null else "",
		"preferences_volume": _preferences.volume(&"Master") if _preferences != null else 0.0,
		"preferences_muted": _preferences.muted(&"Master") if _preferences != null else false,
		"preferences_key_changed": _preferences.primary_key(&"preferences_fixture") == KEY_F8 if _preferences != null else false,
		"preferences_sync": _preferences.sync_status if _preferences != null else "",
	}))
	var ready_for_departure := _first_ready_at >= 0 and Time.get_ticks_msec() - _first_ready_at > 2000
	if "--cycle" in OS.get_cmdline_user_args() and game != null and game.is_ready() and not _departed and ready_for_departure:
		_departed = true
		_cycle.call_deferred()
	if "--leave-only" in OS.get_cmdline_user_args() and game != null and game.is_ready() and not _departed and ready_for_departure:
		_departed = true
		_scene.leave.call_deferred()
	return false

func _config_request(kind: String, payload: Dictionary) -> SdkDataResult:
	print("SESSION_CONFIG_FIXTURE_REQUEST " + kind)
	var definition: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://manifest.json")).game_config
	while true:
		var value: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_config_file))
		if kind != "watch" or GameConfigSnapshot.newer(value.revision, payload.after_revision):
			return SdkDataResult.success({"definition": definition, "snapshot": value})
		await create_timer(0.02).timeout
	return SdkDataResult.failure("FIXTURE_STOPPED", "Fixture stopped")

func _cycle() -> void:
	assert(_platform._playtime._play_state == GameWave.PlayState.PLAYING, "A ready client with input enabled is playing")
	_scene._open_settings()
	assert(_platform._playtime._play_state == GameWave.PlayState.INPUT_BLOCKED, "Opening settings blocks the current draw")
	await process_frame
	await process_frame
	assert(_platform._playtime._play_state == GameWave.PlayState.INPUT_BLOCKED, "Settings keep input blocked while open")
	_scene._settings_panel.close()
	# The closing control stays blocked through a neutral frame. The session
	# root samples the panel before it processes that frame.
	await process_frame
	assert(_platform._playtime._play_state == GameWave.PlayState.INPUT_BLOCKED, "Closing does not release input immediately")
	for _frame in 5:
		if not _scene.gameplay_input_blocked(): break
		await process_frame
	assert(not _scene.gameplay_input_blocked())
	await process_frame
	assert(_platform._playtime._play_state == GameWave.PlayState.PLAYING, "Closing settings resumes gameplay")
	await _scene.leave()
	assert(_platform._playtime._play_state == GameWave.PlayState.WAITING, "Leave keeps the offline scene waiting")
	await create_timer(0.5).timeout
	_rejoined = true
	_scene.join()
	assert(_platform._playtime._play_state == GameWave.PlayState.WAITING, "Rejoining waits for fresh readiness")
