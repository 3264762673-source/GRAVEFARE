extends "res://addons/gamewave_sdk/platform/core/lifecycle/lifecycle_manager.gd"

const Bootstrap := preload("res://addons/gamewave_sdk/platform/core/bootstrap.gd")
const RuntimeClient := preload("res://addons/gamewave_sdk/platform/runtime/runtime_client.gd")
const RuntimeProtocol := preload("res://addons/gamewave_sdk/platform/runtime/runtime_protocol.gd")
const ConfigSync := preload("res://addons/gamewave_sdk/platform/core/runtime/game_config_sync.gd")

var _config_sync: PlatformGameConfigSync
# Scene replacement creates a new GameSession under the same loaded package.
# The platform owns this latch, scoped to that launch and player.
class ClientLaunch extends RefCounted:
	var game: String
	var release: String
	var generation: Variant
	var player: String
	var instance: String

	func matches(other: ClientLaunch, allow_login := false) -> bool:
		if other == null or game != other.game or release != other.release or not is_same(generation, other.generation):
			return false
		# GameSession can register before the initial identity exchange.
		return (allow_login and player.is_empty()) or (player == other.player and instance == other.instance)

var _entry_launch: ClientLaunch
var _relaunch_binding: ClientLaunch
const _MAX_PENDING_SHADER_WARMUPS := 8
var _shader_warmup_epoch := 0
var _shader_warmup_seq := 0
var _pending_shader_warmups: Array[Dictionary] = []
var _pending_play_state: Variant = null
var _reconfiguring := false

func _enter_tree() -> void:
	# Other autoloads and game children can enter before Platform._ready().
	if _preview == null and not _is_server_process():
		_preview = preload("res://addons/gamewave_sdk/platform/core/lifecycle/preview_gate.gd").install(self, GameWave._preview_ids())

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().set_auto_accept_quit(false)
	sdk_config = SDKConfig.from_project()
	var native := Application.read_native_context()
	if native.is_empty():
		native = Application.read_web_host_context()
	if not _is_server_process():
		i18n._receive_language(native.get("language", ""))
	if not native.is_empty() and sdk_config.validate_binding(native, {}).ok:
		var native_url := str(native.get("base_url", ""))
		if native_url.begins_with("https://") or native_url.begins_with("http://127.0.0.1:") or native_url.begins_with("http://localhost:"):
			sdk_config.base_url = native_url.trim_suffix("/")
	var runtime_protocol := RuntimeProtocol.new()
	runtime_protocol.name = "RuntimeProtocol"
	add_child(runtime_protocol)
	if _is_server_process():
		runtime_server = load("res://addons/gamewave_sdk/platform/server/server_runtime.gd").new(runtime_protocol, sdk_config)
		runtime_server.name = "RuntimeServer"
		add_child(runtime_server)
	else:
		runtime_client = RuntimeClient.new(runtime_protocol)
	_config_sync = ConfigSync.new()
	_config_sync.name = "GameConfigSync"
	add_child(_config_sync)
	_config_sync.configure(runtime_protocol, runtime_server)
	configure(sdk_config.base_url, sdk_config.telemetry_base_url)
	_initialize_lifecycle()

func _is_server_process() -> bool:
	if OS.has_feature("dedicated_server"):
		return true
	for arg in OS.get_cmdline_user_args():
		if arg in ["--server", "--headless"]:
			return true
	return false

func configure(url: String, telemetry_url: String = "") -> void:
	if _initializing or _shutdown_started or _reconfiguring:
		SdkLog.error("platform", "Platform cannot be reconfigured during initialization or shutdown")
		return
	if _login_connection_warmup != null:
		_login_connection_warmup.close()
		_login_connection_warmup = null
	if _lobby_connection_warmup != null:
		_lobby_connection_warmup.close()
		_lobby_connection_warmup = null
	_invalidate_generation()
	if game_config != null:
		game_config.update_scope("", "", -1, false)
		game_config._bind_values(null)
	if is_instance_valid(_config_sync): _config_sync.clear()
	_initialized = null
	_unsupported_host_error = null
	_identity_provider = Callable()
	_transport_retry = false
	_authenticated = false
	_shader_warmup_epoch += 1
	_pending_shader_warmups.clear()
	var reconfiguring := is_instance_valid(_playtime) or is_instance_valid(client) or _lifecycle_initialized
	if reconfiguring:
		_pending_play_state = null
		_reconfiguring = true
	if is_instance_valid(_playtime):
		_playtime.finish()
		_playtime._end_admission_retry()
		_playtime.queue_free()
		_playtime = null
	_finish_client_monitoring()
	if is_instance_valid(game):
		game.close()
	_detach_services()
	if is_instance_valid(online):
		online.close_provider("reconfigure")
	if is_instance_valid(telemetry):
		telemetry.close()
	if is_instance_valid(net_session):
		net_session.close_transport("reconfigure")
	if is_instance_valid(auth):
		auth.close()
	if is_instance_valid(client):
		client.close()
		client.queue_free()
	base_url = url.trim_suffix("/")
	Bootstrap.assemble(self, base_url, telemetry_url)
	_reconfiguring = false
	_pending_play_state = null
	if _lifecycle_initialized: _sync_launch_telemetry()

func configure_online_provider(provider: Variant, take_ownership: bool = false) -> Variant:
	if _shutdown_started:
		return lobby
	if online.provider != provider:
		if online.provider != null and _lobby_connection_warmup != null:
			_lobby_connection_warmup.close()
		_invalidate_generation()
		_cancel_initialization()
		_initialized = null
		_transport_retry = false
		game.cancel_connection()
		_detach_services()
		online.set_provider(provider, take_ownership)
		lobby.set_provider(provider)
		party.set_provider(provider)
		chat.set_provider(provider)
	else:
		online.set_provider(provider, take_ownership)
	return lobby

# Internal host adapter boundary; ordinary games use GameSession or MatchEntry.
func _register_native_gameplay(owner: Node, status: Callable, leave: Callable, priority: int) -> void:
	if priority == 0:
		if _preview != null: _preview.bind_entry(owner)
		_entry_launch = _client_launch_binding()
	if is_instance_valid(_config_sync) and priority == 0 and owner.has_signal("on_authenticated") and owner.has_signal("on_ready"):
		_config_sync._bind_gameplay(owner)
	if is_instance_valid(application) and is_instance_valid(application.native_bridge):
		application.native_bridge.register_gameplay(owner, status, leave, priority)
	elif is_instance_valid(application):
		application.register_gameplay(owner, leave, priority)
	if is_instance_valid(application) and priority == 0 and application.has_method("observe_entry_gameplay"):
		application.observe_entry_gameplay(owner)
	if is_instance_valid(_playtime) and priority == 0: _playtime.observe_gameplay(owner)

func _unregister_native_gameplay(owner: Node) -> void:
	if is_instance_valid(application):
		application.unregister_gameplay(owner)

func _observe_room_playtime(owner: Node, reason: String) -> void:
	if is_instance_valid(_playtime): _playtime.observe_room_state(owner, reason)

func _observe_match_failure(owner: Node, reason: String, current_match := false) -> void:
	if is_instance_valid(_playtime): _playtime.observe_match_failure(owner, reason, false, current_match)

func _watch_content_load(owner_id: int, pack_id: String) -> Callable:
	if not is_instance_valid(_playtime) or _shutdown_started: return Callable()
	return _playtime.watch_content_load(owner_id, pack_id)

func _set_client_play_state(state: int) -> void:
	if state not in GameWave.PlayState.values(): return
	if _preview != null and _preview.blocks_entry(): state = GameWave.PlayState.WAITING
	if is_instance_valid(_playtime):
		_playtime.set_play_state(state)
	elif not _is_server_process() and not _shutdown_started and not _reconfiguring:
		_pending_play_state = state
	if _preview != null: _preview.observe_play_state(state)

func _take_pending_play_state() -> int:
	var state: int = _pending_play_state if _pending_play_state is int and _pending_play_state in GameWave.PlayState.values() else GameWave.PlayState.PLAYING
	_pending_play_state = null
	return state

func _report_resource_pack_failure(failure: Dictionary) -> void:
	if _is_server_process() or _shutdown_started or not is_instance_valid(telemetry) or telemetry._closed:
		return
	var message := str(failure.get("message", ""))
	if message.is_empty():
		return
	var raw_details: Variant = failure.get("details")
	var details: Dictionary = raw_details.duplicate() if raw_details is Dictionary else {}
	var playtime_ctx: Dictionary = application._playtime_context() if is_instance_valid(application) and application.has_method("_playtime_context") else {}
	var host_binding: Dictionary = application.controlled_host.binding() if is_instance_valid(application) and is_instance_valid(application.controlled_host) else {}
	var base_ctx: Dictionary = telemetry._current_context()
	var game_id := _first_nonempty_text([
		playtime_ctx.get("game_id"),
		host_binding.get("game_id"),
		launch_context.get("game_id"),
		_game_options.get("game_id"),
		base_ctx.get("game_id"),
		sdk_config.game_id if sdk_config != null else "",
		ProjectSettings.get_setting("platform_sdk/game_id", ""),
	])
	var release_id := _first_nonempty_text([
		playtime_ctx.get("release_id"),
		playtime_ctx.get("client_release_id"),
		host_binding.get("client_release_id"),
		launch_context.get("release_id"),
		launch_context.get("client_release_id"),
		_game_options.get("release_id"),
		game.release_id if is_instance_valid(game) else "",
		base_ctx.get("release_id"),
		ProjectSettings.get_setting("platform_sdk/release_id", ""),
	])
	if is_instance_valid(_playtime) and _playtime.has_method("_current_play_session_id"):
		var play_session_id: String = _playtime.call("_current_play_session_id")
		var session_valid := not play_session_id.is_empty()
		if session_valid and _playtime.has_method("_play_session_matches_live_binding"):
			session_valid = bool(_playtime.call("_play_session_matches_live_binding", play_session_id, game_id, release_id))
		if session_valid:
			details["play_session_id"] = play_session_id
			message += " play_session_id=%s" % play_session_id
	var scope := PlatformTelemetry.ClientErrorCapture.Scope.new({
		"game_id": game_id,
		"session_id": telemetry._session_id({}, base_ctx),
		"release_id": release_id,
		"tags": telemetry._sanitize_tags(telemetry._merge_tags({}, base_ctx)),
	})
	telemetry._record_client_diagnostic("sdk", "resource_pack", message, "WARN", "assets", details, scope)

func _report_shader_warmup(record: Dictionary) -> void:
	if _is_server_process() or _shutdown_started or record.is_empty():
		return
	var safe := _sanitize_shader_warmup_record(record)
	_shader_warmup_seq += 1
	if _pending_shader_warmups.size() >= _MAX_PENDING_SHADER_WARMUPS:
		_pending_shader_warmups.pop_front()
	_pending_shader_warmups.append({"seq": _shader_warmup_seq, "record": safe})
	if not bool(safe.get("timed_out", false)) or not is_instance_valid(telemetry) or telemetry._closed:
		return
	var details := safe.duplicate()
	var parts := PackedStringArray([
		"shader_warmup",
		"timed_out=true",
		"mode=%s" % str(safe["mode"]),
		"backend=%s" % str(safe["backend"]),
		"driver=%s" % str(safe["driver"]),
		"elapsed_ms=%.1f" % float(safe["elapsed_ms"]),
		"warmed=%d/%d" % [int(safe["warmed_items"]), int(safe["total_items"])],
	])
	if not str(safe["scope"]).is_empty():
		parts.insert(1, "scope=%s" % str(safe["scope"]))
	var message := " ".join(parts)
	var playtime_ctx: Dictionary = application._playtime_context() if is_instance_valid(application) and application.has_method("_playtime_context") else {}
	var host_binding: Dictionary = application.controlled_host.binding() if is_instance_valid(application) and is_instance_valid(application.controlled_host) else {}
	var base_ctx: Dictionary = telemetry._current_context()
	var game_id := _first_nonempty_text([
		playtime_ctx.get("game_id"),
		host_binding.get("game_id"),
		launch_context.get("game_id"),
		_game_options.get("game_id"),
		base_ctx.get("game_id"),
		sdk_config.game_id if sdk_config != null else "",
		ProjectSettings.get_setting("platform_sdk/game_id", ""),
	])
	var release_id := _first_nonempty_text([
		playtime_ctx.get("release_id"),
		playtime_ctx.get("client_release_id"),
		host_binding.get("client_release_id"),
		launch_context.get("release_id"),
		launch_context.get("client_release_id"),
		_game_options.get("release_id"),
		game.release_id if is_instance_valid(game) else "",
		base_ctx.get("release_id"),
		ProjectSettings.get_setting("platform_sdk/release_id", ""),
	])
	if is_instance_valid(_playtime) and _playtime.has_method("_current_play_session_id"):
		var play_session_id: String = _playtime.call("_current_play_session_id")
		var session_valid := not play_session_id.is_empty()
		if session_valid and _playtime.has_method("_play_session_matches_live_binding"):
			session_valid = bool(_playtime.call("_play_session_matches_live_binding", play_session_id, game_id, release_id))
		if session_valid:
			details["play_session_id"] = play_session_id
			message += " play_session_id=%s" % play_session_id
	var scope := PlatformTelemetry.ClientErrorCapture.Scope.new({
		"game_id": game_id,
		"session_id": telemetry._session_id({}, base_ctx),
		"release_id": release_id,
		"tags": telemetry._sanitize_tags(telemetry._merge_tags({}, base_ctx)),
	})
	telemetry._record_client_diagnostic("sdk", "shader_warmup", message, "WARN", "assets", details, scope)

func _peek_pending_shader_warmups() -> Dictionary:
	var out: Array[Dictionary] = []
	var seqs: Array[int] = []
	for entry: Dictionary in _pending_shader_warmups:
		var rec: Variant = entry.get("record")
		if rec is Dictionary:
			out.append((rec as Dictionary).duplicate())
			seqs.append(int(entry.get("seq", 0)))
	var max_seq := seqs[seqs.size() - 1] if not seqs.is_empty() else 0
	return {"epoch": _shader_warmup_epoch, "max_seq": max_seq, "seqs": seqs, "records": out}

func _commit_pending_shader_warmups(epoch: int, max_seq: int) -> void:
	if epoch != _shader_warmup_epoch or max_seq <= 0 or _pending_shader_warmups.is_empty():
		return
	var remaining: Array[Dictionary] = []
	for entry: Dictionary in _pending_shader_warmups:
		if int(entry.get("seq", 0)) > max_seq:
			remaining.append(entry)
	_pending_shader_warmups = remaining

static func _safe_nonneg_ms(value: Variant) -> float:
	var raw := float(value)
	if not is_finite(raw) or raw < 0.0:
		return 0.0
	return snappedf(raw, 0.1)

static func _sanitize_shader_warmup_record(record: Dictionary) -> Dictionary:
	var raw_scope := str(record.get("scope", "")).strip_edges().left(64)
	var raw_mode := str(record.get("mode", "foreground")).strip_edges().to_lower()
	var mode := "background" if raw_mode == "background" else "foreground"
	var raw_backend := str(record.get("backend", "unknown")).strip_edges().left(32)
	var raw_driver := str(record.get("driver", "unknown")).strip_edges().to_lower().left(32)
	return {
		"scope": raw_scope,
		"mode": mode,
		"backend": raw_backend if not raw_backend.is_empty() else "unknown",
		"driver": raw_driver if not raw_driver.is_empty() else "unknown",
		"ok": bool(record.get("ok", false)),
		"cancelled": bool(record.get("cancelled", false)),
		"timed_out": bool(record.get("timed_out", false)),
		"total_items": maxi(0, int(record.get("total_items", 0))),
		"warmed_items": maxi(0, int(record.get("warmed_items", 0))),
		"skipped_warmed": maxi(0, int(record.get("skipped_warmed", 0))),
		"used_host_plan": bool(record.get("used_host_plan", false)),
		"used_async_prewarm": bool(record.get("used_async_prewarm", false)),
		"elapsed_ms": _safe_nonneg_ms(record.get("elapsed_ms", 0.0)),
		"scan_ms": _safe_nonneg_ms(record.get("scan_ms", 0.0)),
		"compile_ms": _safe_nonneg_ms(record.get("compile_ms", 0.0)),
		"drain_ms": _safe_nonneg_ms(record.get("drain_ms", 0.0)),
		"max_batch_ms": _safe_nonneg_ms(record.get("max_batch_ms", 0.0)),
		"batches": maxi(0, int(record.get("batches", 0))),
		"stall_count": maxi(0, int(record.get("stall_count", 0))),
	}

static func _first_nonempty_text(candidates: Array) -> String:
	for candidate: Variant in candidates:
		if candidate is String and not candidate.strip_edges().is_empty():
			return candidate.strip_edges()
	return ""

func _client_launch_binding() -> ClientLaunch:
	var release := str(launch_context.get("release_id", launch_context.get("client_release_id", "")))
	if release.is_empty() or release == "local" or _shutdown_started or _client_replaced \
			or _changing_identity or _client_conflict or not is_instance_valid(auth):
		return null
	var binding := ClientLaunch.new()
	binding.game = sdk_config.game_id
	binding.release = release
	binding.generation = Application.CapabilityLaunch.context().get("generation")
	binding.player = auth.principal.get("user_id", "")
	binding.instance = auth.client_instance_id
	return binding

func _client_relaunch_required() -> bool:
	if _relaunch_binding == null: return false
	if _relaunch_binding.matches(_client_launch_binding()): return true
	_relaunch_binding = null
	return false

func _report_client_relaunch(binding: ClientLaunch) -> void:
	var bridge := await GameWave.host_bridge()
	if is_instance_valid(bridge) and is_inside_tree() and binding == _relaunch_binding:
		bridge._report_relaunch_required(func() -> bool:
			return is_inside_tree() and binding == _relaunch_binding and binding.matches(_client_launch_binding()))

func _observe_client_lifecycle(owner: Node, previous: String, state: String, reason: String, confirmed_relaunch := false) -> void:
	# Departure callbacks can immediately register a new owner. Retire the
	# original preview work first, even if leave confirmation is still pending.
	if _preview != null and state in ["LEAVING", "IDLE", "CLOSED"] \
			and is_instance_valid(application) and application._session_gameplay_owner() == owner:
		_preview.entry_retired()
	if _entry_launch != null and (state == "READY" or (state == "FAILED" and confirmed_relaunch and reason == "CLIENT_RELAUNCH_REQUIRED")) \
			and is_instance_valid(application) and not owner.is_queued_for_deletion():
		var session_owner: Node = application._session_gameplay_owner()
		var binding := _client_launch_binding()
		if session_owner == owner and _entry_launch.matches(binding, true):
			_entry_launch = binding
			if state == "FAILED" and (_relaunch_binding == null or not _relaunch_binding.matches(binding)):
				_relaunch_binding = binding
				_report_client_relaunch(binding)
	if is_instance_valid(application) and application.has_method("observe_gameplay_connection"):
		application.observe_gameplay_connection(owner, state, reason)
	if is_instance_valid(_playtime): _playtime.observe_gameplay_state(owner, previous, state, reason)
	if _preview != null and state == "FAILED" and application._session_gameplay_owner() == owner:
		_preview.entry_failed()
