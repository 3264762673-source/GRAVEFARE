class_name PlatformServerRuntime
extends Node

const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const _CommerceJson := preload("res://addons/gamewave_sdk/platform/contracts/storage/storage_json.gd")

const PlatformPlayerScript := preload("res://addons/gamewave_sdk/platform/contracts/server/platform_player.gd")
const RosterStatusScript := preload("res://addons/gamewave_sdk/platform/contracts/server/roster_status.gd")
const WireFields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const JoinRejectionScript := preload("res://addons/gamewave_sdk/platform/contracts/server/join_rejection.gd")
const GameplayReady := preload("res://addons/gamewave_sdk/platform/contracts/server/gameplay_ready_context.gd")
const MatchWaitPolicy := preload("res://addons/gamewave_sdk/platform/server/match_wait_policy.gd")
const ConfigReader := preload("res://addons/gamewave_sdk/platform/server/game_config_reader.gd")
const LOCAL_PROFILE_SNAPSHOTS_VERSION := 1
const _ROOM_RUN_HTTP_META := &"_gamewave_room_run_http"

var game_config: GameConfigReader

signal match_changed(info: MatchInfo)
signal match_started(info: MatchInfo)
signal match_finished(info: MatchInfo)

signal player_joined(player)
signal player_preparing(player: PlatformPlayer)
signal player_rejected(rejection)
signal player_left(player)
# Emitted before normal Visit save/closure for an unexpected transport departure.
signal room_peer_lost(account: String, visit_id: String)
signal room_seat_window_changed(window_ms: int)
signal room_seat_deadline_confirmed(visit_id: String, until_ms: int)
signal roster_changed(status)
signal all_players_joined(status)
signal context_loaded(context: Dictionary)
signal ready_written(document: Dictionary)
signal gameplay_ready_written(document: Dictionary)
signal world_quiescing()
var _world_shared_save: Callable
var _world_shared_save_bound := false
var _world_shared_save_resumable := false
var _world_shared_save_confirmed := false
# A negotiated idle drain freezes both observations before sending its ACK.
var _idle_save_result: SdkResult
var _idle_storage_close: PersistenceSummary
var _world_shared_save_generation := 0

func bind_world_shared_save(save: Callable) -> void:
	_world_shared_save_generation += 1
	_idle_save_result = null
	_idle_storage_close = null
	_world_shared_save_confirmed = false
	_world_shared_save_resumable = false
	_world_shared_save = save
	_world_shared_save_bound = true
	if _world_control != null: _world_control.enable_release_updates()
# SDK-owned SessionServer wrapper can safely observe the same pending callback.
# Keep this separate from the retained one-argument override contract above.
func _enable_world_shared_save_resume(save: Callable) -> void:
	if _world_shared_save_bound and _world_shared_save == save:
		_world_shared_save_resumable = true

signal match_closing(context: MatchCloseContext)
signal finishing(document: Dictionary)
signal result_written(document: Dictionary)
signal failed(code: String, message: String)
signal world_visit_unavailable(visit_id: String, state: String)
signal world_drain_requested(command: DrainCommand)
signal world_control_unavailable(result: SdkDataResult)
signal global_match_assignments(assignments: Array[GlobalMatchAssignment])
signal world_visit_state_changed(visit_id: String, state: String)
signal world_session_failed(result: SdkDataResult)

const HostProxy := preload("./host_proxy_control.gd")
var _host_proxy: HostProxy

const REQUIRED_IDENTITY := ["game_session_id", "runtime_id", "assignment_digest"]
const WorldVisits := preload("res://addons/gamewave_sdk/platform/server/world_visits.gd")
const RuntimeHTTP := preload("res://addons/gamewave_sdk/platform/transport/http/runtime_http_transport.gd")
const ConfigHTTP := preload("res://addons/gamewave_sdk/platform/transport/http/http_transport.gd")
const CONFIG_INITIAL_ATTEMPTS := 3
const CONFIG_RETRY_DELAY_MS := 250
var _config_http: RuntimeHTTP
var _config_web_http: ConfigHTTP
var _config_request_generation := 0
const EntryProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd")
var _world_http: RuntimeHTTP
var _room_run_http: RuntimeHTTP
var _admission_http: RuntimeHTTP
const LOCAL_EXPECTED_PLAYERS := 1

## Client-replacement lookup is a control-plane poll, not a gameplay heartbeat.
## The endpoint may wait for a takeover receipt, so a short request deadline can
## turn an otherwise normal empty poll into a noisy transport error. Keep the
## wait bounded, then back off only this optional poll while leaving admission,
## World control and RTC processing independent.
const CLIENT_REPLACEMENT_POLL_INTERVAL_SECONDS := 2.0
const WORLD_REPLACEMENT_ACTIVE_SECONDS := 15.0
const WORLD_REPLACEMENT_IDLE_SECONDS := 60.0
const MATCH_REPLACEMENT_ACTIVE_SECONDS := 5.0
const MATCH_REPLACEMENT_IDLE_SECONDS := 30.0
const CLIENT_REPLACEMENT_REQUEST_TIMEOUT_SECONDS := 10.0
const CLIENT_REPLACEMENT_MAX_BACKOFF_SECONDS := 30.0
var _replacement_elapsed := 0.0
var _replacement_settled := false
var _replacement_requested := false
var _replacement_poll_delay_seconds := CLIENT_REPLACEMENT_POLL_INTERVAL_SECONDS
var _replacement_poll_timeouts := 0
var _replacement_busy := false
var _replacement_busy_generation := 0
var _replacement_completed: Array[String] = []
var _client_replacements: Dictionary[String, ClientReplacement] = {}
# World polls are snapshots. Only requests already in flight can return an
# earlier successful admission after its retirement disappears from a poll.
var _retired_world_visits: Dictionary[String, int] = {}
var _retired_through_generation := 0
var _context_generation := 0
var _biz_event_binding: RuntimeBinding
var _world_finishing_emitted := false
var _match_lifecycle: PlatformRuntimeMatch

var context: Dictionary = {}
var managed := false
var ready_marked := false
var gameplay_ready_marked := false
var _gameplay_ready_document: Dictionary = {}
var finished := false
var _finish_pending := false
var _finish_result: SdkDataResult
var exit_on_finish := true
var shutdown_delay_seconds := 0.15
## Timeout for Bot/Host proxy admission and speculative preconnection.
## Ordinary player admission has its own fixed fifteen-second recovery budget.
var admission_timeout_seconds := 5.0
const WORLD_REQUEST_TIMEOUT_SECONDS := 6.0
const _ROOM_DATA_MAX_ATTEMPTS := 3
const _ROOM_DATA_BACKOFF_SECONDS := [0.2, 0.5]
## Zero disables the corresponding game policy. MPS still owns first admission.
var match_roster_wait_seconds := 120.0
var match_empty_grace_seconds := 300.0
var _match_wait := MatchWaitPolicy.new()
var _expected_players: Array[PlatformPlayer] = []
var _joined_players: Dictionary[int, PlatformPlayer] = {}
# Secondary keys only; identity remains owned by _joined_players. Main-thread only.
# Preserve first admitted socket ordering for accounts with multiple connections.
var _account_peers: Dictionary[String, Array] = {}
var _all_players_joined_emitted := false
var _protocol: Node
# Only the owning generation is needed; display names come from admission.
var _pending_join_peers: Dictionary[int, int] = {}
var _pending_admission_owners: Dictionary[String, Callable] = {}
var _admission_options: Dictionary[int, Dictionary] = {}
var _admission_generation := 0
var _disconnecting_peers: Dictionary[int, bool] = {}
var _transport_retired := false
var _match_admission_closed := false
const MatchClose := preload("res://addons/gamewave_sdk/platform/server/match_close.gd")
var _match_close: MatchCloseCoordinator
const _MAX_RESULT_BYTES := 1048576

## Internal bounded close projection; outcome counts never replace negative evidence.
class PersistenceSummary extends RefCounted:
	const _MAX_SAMPLES := 16
	var confirmed: Array[Dictionary] = []
	var failed: Array[Dictionary] = []
	var unknown: Array[Dictionary] = []
	var confirmed_count := 0
	var failed_count := 0
	var unknown_count := 0
	var valid := true
	var status: String:
		get: return "unknown" if not valid or unknown_count > 0 or not unknown.is_empty() else "failed" if failed_count > 0 or not failed.is_empty() else "confirmed"
	func include(data: Dictionary, resource: String) -> void:
		for category: String in ["confirmed", "failed", "unknown"]:
			var items: Variant = data.get(category)
			if not items is Array:
				valid = false
				continue
			# Older services expose only the original complete arrays.
			var count: Variant = data.get(category + "_count", items.size())
			if not count is int or count < items.size() or (category != "confirmed" and count > 0 and items.is_empty()):
				valid = false
				continue
			match category:
				"confirmed": confirmed_count += count
				"failed": failed_count += count
				"unknown": unknown_count += count
			for item: Variant in items:
				if not item is Dictionary:
					valid = false
					continue
				if (category == "confirmed" and confirmed.size() >= _MAX_SAMPLES) or (category == "failed" and failed.size() >= _MAX_SAMPLES) or (category == "unknown" and unknown.size() >= _MAX_SAMPLES):
					continue
				var detached: Dictionary = item.duplicate(true)
				if resource != "storage": detached["resource"] = resource
				match category:
					"confirmed": confirmed.append(detached)
					"failed": failed.append(detached)
					"unknown": unknown.append(detached)
	func to_wire() -> Dictionary:
		return {"confirmed": confirmed.duplicate(true), "failed": failed.duplicate(true),
			"unknown": unknown.duplicate(true), "status": status,
			"confirmed_count": maxi(confirmed_count, confirmed.size()), "failed_count": maxi(failed_count, failed.size()), "unknown_count": maxi(unknown_count, unknown.size()),
			"samples_truncated": confirmed_count + failed_count + unknown_count > confirmed.size() + failed.size() + unknown.size()}

var _game_join_gate: Callable
var _run_config: Resource

func _init(protocol: Node = null, config: Resource = null) -> void:
	_protocol = protocol
	_run_config = config
const WorldControl := preload("res://addons/gamewave_sdk/platform/server/world_control.gd")
var _world_control: Node
var _world_visits: Node
var _rooms_manage_seats := false
## SDK-owned records sealed before a Visit closes (the map checkpoint):
## visit_id -> true when none of its writes is running or unresolved.
var _visit_writes_seal: Callable
## SessionServer-owned map checkpoint promotion. Empty for games without map persistence.
var _world_checkpoint_promote: Callable
## Visits whose SDK record write was unresolved when its owner released the
## seal. Nothing can confirm them any more, so they cannot close.
var _unresolved_record_visits: Dictionary[String, bool] = {}
const WorldSession := preload("res://addons/gamewave_sdk/platform/server/world_session.gd")
var _world_session: WorldSession
var _world_transfer: PlatformWorldTransfer
var _world_transfer_channel: WorldTransferChannel
var _world_frozen_peers: Dictionary[int, String] = {}
var _world_preparing_players: Dictionary[int, PlatformPlayer] = {}
const Storage := preload("res://addons/gamewave_sdk/platform/server/storage_service.gd")
const ReadyAck := preload("res://addons/gamewave_sdk/platform/server/runtime_ready_ack.gd")
var _ready_ack: ReadyAck
const Leaderboards := preload("res://addons/gamewave_sdk/platform/server/leaderboard_service.gd")
var leaderboards: Node
var storage: Node
var _storage_player_capacity := 0

func _ready() -> void:
	world_drain_requested.connect(_on_world_drain_requested)
	world_control_unavailable.connect(_on_world_control_unavailable)
	configure_from_args(OS.get_cmdline_user_args())
	if is_instance_valid(_protocol) and not _protocol.admission_requested.is_connected(_on_admission_requested):
		_protocol.admission_requested.connect(_on_admission_requested)
	if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	SdkLog.info("server", "PLATFORM_RUNTIME_SERVER_READY managed=%s admission_protocol=%s" % [managed, is_instance_valid(_protocol)])

# Keep the full reliable recovery window, including an unannounced OS pause.
# The inactivity policy and the control connection have independent lifetimes.
const _WORLD_UDP_RECOVERY_MS := 300000

func _enable_udp_resume(backend: MultiplayerPeer, peer_id: int) -> void:
	var visit_id := world_visit_id(peer_id)
	var expiry := _on_udp_unreachable_timeout.bind(peer_id, visit_id, _context_generation)
	var owner := _owns_udp_route.bind(backend.get_instance_id(), peer_id, _joined_players.get(peer_id), visit_id, _context_generation)
	backend.call("_enable_resume", peer_id, expiry, _WORLD_UDP_RECOVERY_MS, owner)

# Synchronous authorization only. The bridge retires the exact route it sampled,
# so a later handoff or reuse of the same numerical peer cannot inherit a kick.
func _owns_udp_route(backend_id: int, peer_id: int, player: PlatformPlayer, visit_id: String, generation: int) -> bool:
	if generation != _context_generation or _transport_retired or finished or not managed: return false
	if player == null or _joined_players.get(peer_id) != player or not is_peer_admitted(peer_id): return false
	if _disconnecting_peers.has(peer_id) or _world_session == null or not _world_session.accepting(): return false
	if visit_id.is_empty() or world_visit_id(peer_id) != visit_id or world_visit_state(visit_id) != "ACTIVE": return false
	var composite := multiplayer.multiplayer_peer if multiplayer != null else null
	if composite == null or not composite.has_method("_delivery_backend"): return false
	var backend: MultiplayerPeer = composite.call("_delivery_backend", peer_id)
	return backend != null and backend.get_instance_id() == backend_id

# Use only after the session owner validates its inactivity or delivery scope.
# Game-supplied removal codes must not opt a Player into reentry.
func _prepare_session_timeout(peer_id: int) -> void:
	var composite := multiplayer.multiplayer_peer if multiplayer != null else null
	if composite == null or not composite.has_method("_delivery_backend"): return
	var backend: MultiplayerPeer = composite.call("_delivery_backend", peer_id)
	if backend != null and backend.has_method("_prepare_session_timeout"):
		backend.call("_prepare_session_timeout", peer_id)

func _on_udp_unreachable_timeout(peer_id: int, visit_id: String, generation: int) -> void:
	# Rooms owns its own eligibility checks, including intentional exclusions.
	if _rooms_manage_seats or generation != _context_generation or _transport_retired or finished: return
	if _disconnecting_peers.has(peer_id) or _world_frozen_peers.has(peer_id) or not _joined_players.has(peer_id): return
	if _world_visits == null or _world_session == null or not _world_session.accepting(): return
	if not visit_id.is_empty() and world_visit_id(peer_id) == visit_id:
		_world_visits.hold_after_udp_timeout(visit_id)

func _on_peer_disconnected(peer_id: int) -> void:
	if not _disconnecting_peers.has(peer_id):
		var identity := world_player_identity(peer_id)
		var visit_id := world_visit_id(peer_id)
		if identity != null and _world_visits != null and _world_visits.visit_state(visit_id) == "ACTIVE" and not _world_frozen_peers.has(peer_id) and _world_session.accepting():
			room_peer_lost.emit(identity.user_id, visit_id)
		_record_player_left(peer_id)

func _hold_disconnected_room_seat(visit_id: String, until_ms: int) -> void:
	if _world_visits != null: _world_visits.hold_room_seat(visit_id, until_ms)

func _release_disconnected_room_seat(visit_id: String) -> void:
	if _world_visits != null: _world_visits.release_room_seat(visit_id)

func _room_seat_window_ms() -> int:
	return _world_visits.room_seat_window_ms() if _world_visits != null else 0

func _on_room_seat_window_changed(window_ms: int) -> void:
	room_seat_window_changed.emit(window_ms)

func _on_room_seat_deadline_confirmed(visit_id: String, until_ms: int) -> void:
	room_seat_deadline_confirmed.emit(visit_id, until_ms)

# The first report advertises the runtime protocol for this allocation.
# Keep pending handoffs and Match receipts fast even after the last peer leaves.
# Evaluate live counts (no roster copies) so admission shortens an idle wait.
func _replacement_interval() -> float:
	if not _replacement_settled or not _replacement_completed.is_empty():
		return _replacement_poll_delay_seconds
	if not _pending_join_peers.is_empty() or not _pending_admission_owners.is_empty() or not _world_preparing_players.is_empty():
		return _replacement_poll_delay_seconds
	var idle := _joined_players.is_empty()
	var interval := MATCH_REPLACEMENT_IDLE_SECONDS if idle else MATCH_REPLACEMENT_ACTIVE_SECONDS
	if game_session_id().begins_with("world:"):
		interval = WORLD_REPLACEMENT_IDLE_SECONDS if idle else WORLD_REPLACEMENT_ACTIVE_SECONDS
	# A timeout must never make an otherwise quiet server poll faster.
	return maxf(interval, _replacement_poll_delay_seconds)

# Coalesce a heartbeat batch and preserve a hint that races an earlier poll.
# Start the read on the next tick outside the Visit report callback.
func _on_remote_closing_observed() -> void:
	_replacement_requested = true

func _process(_delta: float) -> void:
	_replacement_elapsed += _delta
	if managed and ready_marked and not _transport_retired and not _replacement_busy and (_replacement_requested or _replacement_elapsed >= _replacement_interval()):
		if _replacement_requested: _replacement_settled = false
		_replacement_requested = false
		_replacement_elapsed = 0.0
		_poll_client_replacements()
	_expire_match_wait()

func _expire_match_wait() -> bool:
	if finished or _finish_pending or _transport_retired:
		return _transport_retired
	var reason := _match_wait.expire_reason(Time.get_ticks_msec())
	if reason.is_empty():
		return false
	# Retire before any awaited save or signal can admit another player.
	_match_wait.retire()
	retire_transport()
	finish_match({}, reason)
	return true

func _on_admission_requested(peer_id: int, display_name: String, credential: String) -> void:
	SdkLog.debug("admission", "PLATFORM_RUNTIME_ADMISSION_HANDLING peer=%d managed=%s finished=%s" % [peer_id, managed, finished])
	if _disconnecting_peers.has(peer_id) or not multiplayer.is_server() or finished or _transport_retired or _match_admission_closed:
		return
	if _world_session != null and not _world_session.accepting():
		_reject_managed_peer(peer_id, _failure("WORLD_DRAINING", "World is draining"))
		return
	if _joined_players.has(peer_id) or _world_preparing_players.has(peer_id) or _pending_join_peers.has(peer_id):
		return
	if _game_join_gate.is_valid():
		var owner_generation := _context_generation
		var gate: Variant = _game_join_gate.call()
		if finished or _transport_retired or _match_admission_closed or owner_generation != _context_generation: return
		if not gate is SdkResult:
			_reject_managed_peer(peer_id, _failure("SESSION_JOIN_GATE_INVALID", "join_gate must return SdkResult synchronously"))
			return
		if not gate.ok:
			_reject_managed_peer(peer_id, SdkDataResult.new({}, gate.status_code, gate.error))
			return
	_admission_generation += 1
	var request_generation := _admission_generation
	_pending_join_peers[peer_id] = request_generation
	var options := PlatformRuntimeProtocol.admission_options(credential)
	if not options.is_empty(): _admission_options[peer_id] = options
	if managed:
		_admit_managed_join(peer_id, credential, request_generation)
	else:
		_accept_local_join(peer_id, display_name, credential)

func configure_from_args(args: PackedStringArray) -> Dictionary:
	if _ready_ack != null:
		_ready_ack.retire()
		_ready_ack = null
	_context_generation += 1
	_biz_event_binding = null
	_replacement_settled = false
	_replacement_requested = false
	_replacement_elapsed = 0.0
	_replacement_poll_delay_seconds = CLIENT_REPLACEMENT_POLL_INTERVAL_SECONDS
	_replacement_poll_timeouts = 0
	_replacement_busy = false
	_replacement_busy_generation = _context_generation
	_world_shared_save = Callable()
	_world_shared_save_bound = false
	_world_shared_save_resumable = false
	_idle_save_result = null
	_idle_storage_close = null
	_world_shared_save_confirmed = false
	_world_shared_save_generation += 1
	_world_checkpoint_promote = Callable()
	var generation := _context_generation
	var previous_http := _world_http
	var previous_admission_http := _admission_http
	var previous_room_http := _room_run_http
	_world_http = null
	_admission_http = null
	_room_run_http = null
	if previous_http != null:
		previous_http.close()
	if previous_admission_http != null:
		previous_admission_http.close()
	if previous_room_http != null:
		previous_room_http.close()
	# Close detached owners even if resolving the first one synchronously
	# configures a replacement. Neither old owner can close its replacement.
	if generation != _context_generation: return context.duplicate(true)
	if _match_lifecycle != null: _match_lifecycle.close()
	_match_lifecycle = null
	_match_wait.retire()
	if _world_session != null:
		retire_transport()
	_host_proxy = null
	context = _parse_args(args)
	managed = _has_runtime_context(context)
	ready_marked = false
	gameplay_ready_marked = false
	_gameplay_ready_document.clear()
	finished = false
	_world_finishing_emitted = false
	_finish_pending = false
	_finish_result = null
	if storage == null:
		storage = Storage.new()
		storage.name = "Storage"
		add_child(storage)
	if leaderboards == null:
		leaderboards = Leaderboards.new()
		leaderboards.name = "Leaderboards"
		add_child(leaderboards)
	if not context.has("control_plane_url"):
		context["control_plane_url"] = str(_run_config.base_url) if _run_config != null else ""
	if not context.has("gamewave_cli_path"):
		context["gamewave_cli_path"] = str(_run_config.gamewave_cli_path) if _run_config != null else ""
	if managed:
		var decoded_context := _load_assignment_context()
		if not decoded_context.ok:
			_fail_startup(decoded_context)
			return context.duplicate(true)
		var game_context := decoded_context.data
		if game_context.has("control_mode"):
			context["control_plane_url"] = ""
			if game_context.control_mode != HostProxy.MODE:
				_fail_startup(_failure("LOCAL_CONTROL_PROTOCOL_MISMATCH", "Unsupported Host proxy mode"))
				return context.duplicate(true)
			_host_proxy = HostProxy.new()
			if not _host_proxy.configure(game_context):
				_host_proxy = null
				_fail_startup(_failure("LOCAL_CONTROL_HANDSHAKE_FAILED", "Host proxy context is invalid"))
				return context.duplicate(true)
		storage.configure_managed(str(context.control_plane_url), game_context)
		var ack_path := str(context.get("runtime_ready_ack_file", ""))
		if not ack_path.is_empty() and game_context.get("runtime_kind") == "world" \
				and context.get("runtime_epoch") is int and context.runtime_epoch > 0 \
				and not str(context.get("runtime_id", "")).is_empty():
			_ready_ack = ReadyAck.new(ack_path, context.runtime_id, context.runtime_epoch)
			storage._ready_ack = _ready_ack
		leaderboards.configure_managed(str(context.control_plane_url), game_context)
		_storage_player_capacity = _initial_player_capacity(game_context)
		_sync_storage_connection_capacity()
		if game_context.has("match_drain_protocol_version"):
			_match_close = MatchClose.new()
			if not _match_close.configure(self, game_context):
				_fail_startup(_failure("MATCH_DRAIN_CONTEXT_INVALID", "Match drain context is invalid"))
			else:
				add_child(_match_close)
	else:
		for service: Node in [storage, leaderboards]:
			service.configure_local_development(str(context.control_plane_url), str(_run_config.game_id) if _run_config != null else "", str(context.gamewave_cli_path))
		_storage_player_capacity = 0
		_sync_storage_connection_capacity()
	_configure_world_control()
	if game_config == null:
		game_config = ConfigReader.new()
		game_config.name = "GameConfig"
		game_config.stopped.connect(_close_config_http)
		add_child(game_config)
	game_config.configure(_game_config_request if managed else Callable())
	if not managed and OS.is_debug_build() and FileAccess.file_exists("res://manifest.json"):
		var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://manifest.json"))
		if manifest is Dictionary and manifest.has("game_config"):
			var definition := GameConfigDefinition.from_wire(manifest.game_config)
			if definition != null: game_config.configure_local_defaults(definition)
	# Warm the configured authority while the game initializes. Never await
	# this work or send an admission before a real credential has been checked.
	if managed and _host_proxy == null and not _transport_retired and not OS.has_feature("web") and is_inside_tree() and admission_timeout_seconds > 0:
		_admission_http = RuntimeHTTP.new(get_tree(), RuntimeHTTP.IDLE_LIFETIME_MS)
		_admission_http.preconnect_until_request(str(context.control_plane_url), admission_timeout_seconds)
	context_loaded.emit(context.duplicate(true))
	return context.duplicate(true)

func is_managed() -> bool:
	return managed

func bind_to_close(handler_id: String, handler: Callable) -> SdkDataResult:
	if not multiplayer.is_server(): return _failure("SERVER_ONLY", "Close callbacks are server-only")
	if _match_close == null: return _failure("MATCH_DRAIN_UNSUPPORTED", "Release does not declare Match drain")
	return _match_close.bind_handler(handler_id, handler)

func supports_match_drain() -> bool:
	return _match_close != null

func freeze_match_admission() -> void:
	_match_admission_closed = true
	_match_wait.retire()
	_admission_generation += 1
	_pending_join_peers.clear()

## A runtime incarnation serves one transport lifetime. Retire its admission
## state before closing the engine peer, which need not emit peer_disconnected.
## This does not report a backend game result or confirm remote World departure.
func retire_transport() -> void:
	if _match_lifecycle != null: _match_lifecycle.close()
	if _transport_retired:
		return
	_transport_retired = true
	_biz_event_binding = null
	_retired_world_visits.clear()
	_retired_through_generation = 0
	_client_replacements.clear()
	if managed and game_session_id().begins_with("world:"):
		_limit_world_writes(Time.get_ticks_msec())
	if _ready_ack != null:
		_ready_ack.retire()
	if _match_lifecycle != null: _context_generation += 1
	if game_config != null: game_config.stop()
	if _world_session != null:
		_world_session.retire()
	if _world_transfer != null: _world_transfer.retire()
	_world_frozen_peers.clear()
	_world_preparing_players.clear()
	if _world_visits != null:
		_world_visits.configure(Callable(), null)
	if _world_control != null:
		_world_control.configure(Callable(), null)
	_admission_generation += 1
	_pending_join_peers.clear()
	var players := joined_players()
	_world_preparing_players.clear()
	_clear_joined_players()
	_world_frozen_peers.clear()
	_all_players_joined_emitted = false
	# All authoritative state is retired before observers can reenter.
	if _admission_http != null: _admission_http.close()
	var previous_room_http := _room_run_http
	_room_run_http = null
	if previous_room_http != null: previous_room_http.close()
	for player: PlatformPlayer in players:
		player_left.emit(player)
	_publish_roster_status()

func is_transport_retired() -> bool:
	return _transport_retired

## Snapshot of the authoritative admitted roster. Consumers must listen to
## player_joined/player_left after reading it; mutating the returned array does
## not change runtime admission state.
func joined_players() -> Array:
	var players: Array = []
	for player in _joined_players.values():
		if player is PlatformPlayer:
			players.append(PlatformPlayerScript.from_wire(player.to_wire()))
	return players

func is_peer_admitted(peer_id: int) -> bool:
	return _joined_players.has(peer_id) and not _world_frozen_peers.has(peer_id)

func world_entry_context(peer_id: int) -> WorldEntryContext:
	return _entry_context_for_visit(world_visit_id(peer_id))

func _entry_context_for_visit(visit_id: String) -> WorldEntryContext:
	return _world_session.entry_for_visit(visit_id) if _world_session != null else null

func is_peer_present(peer_id: int) -> bool:
	return not _transport_retired and (_joined_players.has(peer_id) or _world_preparing_players.has(peer_id))

func preparing_players() -> Array[PlatformPlayer]:
	var players: Array[PlatformPlayer] = []
	for player: PlatformPlayer in _world_preparing_players.values(): players.append(PlatformPlayer.from_wire(player.to_wire()))
	return players

func world_player_identity(peer_id: int) -> PlatformPlayer:
	if _transport_retired: return null
	var player: PlatformPlayer = _joined_players.get(peer_id, _world_preparing_players.get(peer_id))
	if player != null: return PlatformPlayer.from_wire(player.to_wire())
	# Ordinary preparation already owns a registered Visit, but is intentionally
	# absent from both gameplay and transfer-arrival rosters until activation.
	return world_visit_identity(world_visit_id(peer_id))

func world_visit_identity(visit_id: String) -> PlatformPlayer:
	return _world_session.identity_for_visit(visit_id) if _world_session != null else null

func _world_runtime_authorized() -> bool:
	return not is_transport_retired() and (_world_visits == null or not _world_visits._authority_rejected)

# A terminal heartbeat can precede the result of a read already in flight.
# Only the original session can still own that preparation after peer loss.
func _retains_world_read(visit_id: String) -> bool:
	if not _world_runtime_authorized() or _world_session == null: return false
	if _world_session._terminal_preparation(visit_id): return true
	if _world_session.preparation_quiesced(visit_id): return false
	var entry := _world_session.entry_for_visit(visit_id)
	return entry != null and _requires_transfer_arrival(entry)

func enable_world_transfer(task_scope: String, checkpoint_protocol := 0) -> SdkResult:
	var binding := _world_binding_context()
	if _transport_retired or not ready_marked or _world_control == null or binding == null or not binding.is_complete():
		return SdkResult.new(409, SdkError.new("WORLD_TRANSFER_UNSUPPORTED", "A ready managed World is required"))
	if not _world_control.enable_transfer(task_scope, checkpoint_protocol): return SdkResult.new(409, SdkError.new("WORLD_TRANSFER_TASK_SCOPE_CONFLICT", "Task scope or checkpoint protocol is frozen for this runtime"))
	if _world_transfer == null:
		_world_transfer_channel = WorldTransferChannel.ensure(self)
		if _world_transfer_channel == null: return SdkResult.new(409, SdkError.new("WORLD_TRANSFER_RPC_PATH_OCCUPIED", "The SDK transfer RPC path is occupied"))
		_world_transfer = PlatformWorldTransfer.new()
		add_child(_world_transfer)
		_world_transfer.configure(self, binding, _world_transfer_channel)
		_world_control.transfers_observed.connect(_world_transfer.observe_cleanup)
		_world_control.transfer_progress_observed.connect(_world_transfer.observe_progress.bind(_world_transfer._generation), CONNECT_DEFERRED)
		_world_control.transfer_progress_unavailable.connect(_world_transfer.invalidate_progress.bind(_world_transfer._generation), CONNECT_DEFERRED)
		_world_control.set_transfer_progress_ids(_world_transfer.progress_ids, _world_transfer.has_pending_progress)
	return SdkResult.new()

func enable_global_matchmaking() -> SdkResult:
	var binding := _world_binding_context()
	if _transport_retired or not ready_marked or _world_control == null or binding == null or not binding.is_complete():
		return SdkResult.new(409, SdkError.new("MATCHMAKING_UNAVAILABLE", "A ready managed World is required"))
	_world_control.enable_matchmaking()
	return SdkResult.new()

func freeze_world_player(peer_id: int, visit_id: String) -> bool:
	var identity := world_visit_identity(visit_id)
	if identity == null or identity.peer_id != peer_id: return false
	if not _world_session.begin_transfer_close(peer_id, visit_id): return false
	if world_visit_id(peer_id) == visit_id:
		if _world_frozen_peers.has(peer_id): return false
		_world_frozen_peers[peer_id] = visit_id
	return true

func retire_world_player(peer_id: int, visit_id: String) -> bool:
	var current := world_visit_id(peer_id) == visit_id
	if _world_session == null or not _world_session.retire_for_transfer(peer_id, visit_id): return false
	var player: PlatformPlayer = _joined_players.get(peer_id, _world_preparing_players.get(peer_id)) if current else null
	if current:
		_remove_joined_player(peer_id)
		_world_preparing_players.erase(peer_id)
		_sync_storage_connection_capacity()
	if _world_transfer != null: _world_transfer.forget_arrival(peer_id, visit_id)
	if _world_visits != null: _world_visits.retire_visit(visit_id)
	if player != null: player_left.emit(player)
	_publish_roster_status()
	return true

func world_transfer_deadline(visit_id: String) -> int:
	if _world_transfer == null: return 0
	for arrival: PlatformWorldTransfer.Arrival in _world_transfer._arrivals.values():
		if arrival.visit_id == visit_id: return arrival.deadline
	return 0

## Internal identity projection; immutable account values require no DTO clone.
func _admitted_account_id(peer_id: int) -> String:
	var player: PlatformPlayer = _joined_players.get(peer_id)
	return player.user_id if player != null and player.peer_id == peer_id else ""

var _player_admission_meta: Dictionary[String, Dictionary] = {}

func _admitted_player_meta(account: String) -> Dictionary:
	return _player_admission_meta.get(account, {})

# Commit both indexes before any signal or awaited operation can observe them.
func _store_joined_player(peer_id: int, player: PlatformPlayer) -> void:
	var previous: PlatformPlayer = _joined_players.get(peer_id)
	if previous != null and previous.user_id != player.user_id:
		_remove_joined_player(peer_id)
	_joined_players[peer_id] = player
	_player_admission_meta[player.user_id] = {
		"client_platform": player.client_platform,
		"is_bot": player.is_bot,
	}
	if not _account_peers.has(player.user_id): _account_peers[player.user_id] = []
	var peers: Array = _account_peers[player.user_id]
	if not peers.has(peer_id): peers.append(peer_id)
	_sync_storage_connection_capacity()

func _remove_joined_player(peer_id: int) -> void:
	var previous: PlatformPlayer = _joined_players.get(peer_id)
	_joined_players.erase(peer_id)
	if previous == null: return
	var peers: Array = _account_peers.get(previous.user_id, [])
	peers.erase(peer_id)
	if peers.is_empty():
		_account_peers.erase(previous.user_id)
		if _match_lifecycle == null:
			_player_admission_meta.erase(previous.user_id)
	_sync_storage_connection_capacity()

func _clear_joined_players() -> void:
	_admission_options.clear()
	_joined_players.clear()
	_account_peers.clear()
	_player_admission_meta.clear()
	_sync_storage_connection_capacity()

func _initial_player_capacity(game_context: Dictionary) -> int:
	var cap := 0
	var max_players: Variant = game_context.get("max_players", context.get("max_players", 0))
	if max_players is int:
		cap = maxi(cap, max_players)
	elif max_players is float and is_finite(max_players):
		cap = maxi(cap, int(max_players))
	var roster: Variant = game_context.get("frozen_roster", [])
	if roster is Array:
		cap = maxi(cap, roster.size())
	return cap

func _sync_storage_connection_capacity() -> void:
	var effective := maxi(_storage_player_capacity, _joined_players.size() + _world_preparing_players.size())
	for service: Node in [storage, leaderboards]:
		if is_instance_valid(service) and service.has_method("sync_player_capacity"):
			service.sync_player_capacity(effective)

## Account lookup never scans or clones the full roster. Gameplay may skip
## frozen sockets; persistence still needs their admitted account/Visit binding.
func _admitted_peer_id(account: String, gameplay_only: bool = false) -> int:
	if account.is_empty() or not _account_peers.has(account): return 0
	for peer_id: int in _account_peers[account]:
		if _admitted_account_id(peer_id) == account and (not gameplay_only or is_peer_admitted(peer_id)):
			return peer_id
	return 0

func game_session_id() -> String:
	return str(context.get("game_session_id", ""))

## The canonical project binding, independent of runtime credentials or files.
func game_id() -> String:
	return _run_config.game_id if _run_config != null else ""

func _admission_available() -> bool:
	if _transport_retired or _match_admission_closed or not managed or (_host_proxy == null and str(context.get("control_plane_url", "")).strip_edges().is_empty()):
		return false
	for key in REQUIRED_IDENTITY:
		if str(context.get(key, "")).is_empty():
			return false
	return true

## Server transport adapters use this helper after all declared listeners have
## actually bound. Runtime Host treats the returned listener list as the
## readiness proof, not as another copy of the controller advertisement.
func mark_ready_from_transport(transport_server: Object, details: Dictionary = {}) -> SdkDataResult:
	if _transport_retired:
		return _failure("RUNTIME_TRANSPORT_RETIRED", "runtime transport incarnation is retired")
	if transport_server == null or not transport_server.has_method("listener_status"):
		return _failure("TRANSPORT_STATUS_UNAVAILABLE", "transport server does not expose listener_status()")
	var listeners: Variant = transport_server.call("listener_status")
	if not listeners is Array or listeners.is_empty():
		return _failure("TRANSPORT_LISTENERS_NOT_READY", "transport server has no bound listeners")
	for listener in listeners:
		if not listener is Dictionary or listener.get("ready") != true:
			return _failure("TRANSPORT_LISTENERS_NOT_READY", "one or more transport listeners are not ready")
	var enriched := details.duplicate(true)
	enriched["listeners"] = listeners.duplicate(true)
	mark_ready(enriched)
	return _success("ready", {"listeners": listeners.duplicate(true)}) if ready_marked else _failure("TRANSPORT_READY_FAILED", "runtime did not become ready")

func _host_proxy_hello() -> SdkDataResult:
	if _host_proxy == null:
		return SdkDataResult.success()
	var owner := _host_proxy
	var result: SdkDataResult = await owner.hello(self)
	if owner != _host_proxy or _transport_retired:
		return _failure("RUNTIME_TRANSPORT_RETIRED", "Runtime retired during Host proxy handshake")
	return result


func transport_listener_config() -> SdkDataResult:
	if _transport_retired:
		return _failure("RUNTIME_TRANSPORT_RETIRED", "runtime transport incarnation is retired")
	if _host_proxy != null:
		return _success("listeners", {"listeners": _host_proxy.listeners})
	var path := str(context.get("transport_listeners_json", "")).strip_edges()
	if path.is_empty():
		return _failure("TRANSPORT_LISTENERS_CONFIG_MISSING", "runtime did not provide a listener config path")
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("TRANSPORT_LISTENERS_CONFIG_OPEN_FAILED", error_string(FileAccess.get_open_error()))
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Array or parsed.is_empty():
		return _failure("TRANSPORT_LISTENERS_CONFIG_INVALID", "listener config must be a non-empty array")
	return _success("listeners", {"listeners": parsed})

## Read the short-lived Runtime Host WebRTC capability and resolve signaling_url.
## Startup adapters use this configuration without reading context or assembling platform URLs.
## Delete the consumed file so socket tickets and signaling tokens do not remain in shared storage.
func server_signaling_capability() -> SdkDataResult:
	if _transport_retired:
		return _failure("RUNTIME_TRANSPORT_RETIRED", "runtime transport incarnation is retired")
	if _host_proxy != null:
		var options: Dictionary = _host_proxy.options()
		options["public_candidate_mapping"] = _host_proxy.public_candidate_mapping
		return _success("server_signaling_capability", options)
	var path := str(context.get("server_signaling_capability_file", "")).strip_edges()
	if path.is_empty():
		return _failure("SERVER_SIGNALING_CAPABILITY_MISSING", "runtime did not provide a signaling capability path")
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("SERVER_SIGNALING_CAPABILITY_OPEN_FAILED", error_string(FileAccess.get_open_error()))
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	var remove_error := _remove_runtime_file(path)
	if remove_error != OK:
		return _failure("SERVER_SIGNALING_CAPABILITY_DELETE_FAILED", error_string(remove_error))
	return _decode_server_signaling_capability(parsed)


## Renew signaling for the same live runtime, using the existing fenced endpoint.
## Consumed startup tickets are never replayed and no runtime authority is created.
func refresh_server_signaling_capability(timeout_seconds: float = 5.0) -> SdkDataResult:
	if not managed or finished or _finish_pending or _transport_retired:
		return _failure("RUNTIME_TRANSPORT_RETIRED", "runtime is no longer accepting signaling")
	var binding := _world_binding_context()
	if binding == null or not binding.is_complete():
		return _failure("RUNTIME_BINDING_INCOMPLETE", "signaling renewal requires the current runtime binding")
	var request := {"runtime_id": binding.runtime_id, "runtime_generation": binding.provider_allocation_generation}
	var generation := _context_generation
	var deadline := Time.get_ticks_msec() + int(timeout_seconds * 1000)
	var request_timeout := minf(WORLD_REQUEST_TIMEOUT_SECONDS, timeout_seconds) if timeout_seconds > 0.0 else WORLD_REQUEST_TIMEOUT_SECONDS
	var result := await _assignment_request("signaling-capabilities", request, "SERVER_SIGNALING", request_timeout)
	var current := _world_binding_context()
	if generation != _context_generation or finished or _finish_pending or _transport_retired or current == null or current.to_wire() != binding.to_wire():
		return _failure("RUNTIME_TRANSPORT_RETIRED", "runtime retired during signaling renewal")
	if not result.ok:
		if _world_control != null and binding.game_session_id.begins_with("world:"):
			if result.error.http_status == 409 and result.error.reason == "RUNTIME_NOT_READY":
				var observation_deadline := mini(deadline, Time.get_ticks_msec() + int(WORLD_REQUEST_TIMEOUT_SECONDS * 1000))
				await _world_control._observe_listener_rejection(observation_deadline)
				current = _world_binding_context()
				if generation != _context_generation or finished or _finish_pending or _transport_retired or current == null or current.to_wire() != binding.to_wire():
					return _failure("RUNTIME_TRANSPORT_RETIRED", "runtime retired during control observation")
			else:
				_world_control._check_authority(result, _world_session != null and _world_session._owns_listener_shutdown())
		return result
	var decoded := _decode_server_signaling_capability(result.data)
	if decoded.ok and (decoded.data.game_session_id != binding.game_session_id or decoded.data.runtime_id != binding.runtime_id or decoded.data.runtime_generation != binding.provider_allocation_generation or decoded.data.role != "game_server"):
		return _failure("SERVER_SIGNALING_CAPABILITY_INVALID", "renewed capability belongs to another runtime")
	return decoded


func _decode_server_signaling_capability(parsed: Variant) -> SdkDataResult:
	if not parsed is Dictionary:
		return _failure("SERVER_SIGNALING_CAPABILITY_INVALID", "server signaling capability must be an object")
	for key in ["game_session_id", "role", "signaling_token", "signaling_version", "socket_ticket", "connection_attempt_id", "connection_grant_id", "runtime_id", "runtime_generation"]:
		if str(parsed.get(key, "")).strip_edges().is_empty():
			return _failure("SERVER_SIGNALING_CAPABILITY_INVALID", "server signaling capability is missing %s" % key)
	if parsed.get("socket_ticket_single_use") != true:
		return _failure("SERVER_SIGNALING_CAPABILITY_INVALID", "server signaling socket ticket is not single use")
	var base_url := str(context.get("control_plane_url", "")).strip_edges().trim_suffix("/")
	if not base_url.begins_with("http://") and not base_url.begins_with("https://"):
		return _failure("SERVER_SIGNALING_CAPABILITY_INVALID", "runtime control plane URL must use HTTP or HTTPS")
	var scheme := "wss" if base_url.begins_with("https://") else "ws"
	var capability := (parsed as Dictionary).duplicate(true)
	capability["signaling_url"] = "%s://%s/v1/ws" % [scheme, base_url.trim_prefix("http://").trim_prefix("https://")]
	return _success("server_signaling_capability", capability)


## Compatibility wrapper for games using the pre-runtime-server public API.
func admission_available() -> bool:
	return _admission_available()

func mark_ready(details: Dictionary = {}) -> SdkDataResult:
	if _transport_retired:
		return _failure("RUNTIME_TRANSPORT_RETIRED", "runtime transport incarnation is retired")
	if ready_marked:
		return _success("already_ready", {})
	if not managed:
		ready_marked = true
		return _success("local_mode", {})
	var validation := _validate_managed_context("bootstrap_ready_file")
	if not validation.ok:
		_fail_startup(validation)
		return validation
	var decoded_context := _load_assignment_context()
	if not decoded_context.ok:
		_fail_startup(decoded_context)
		return decoded_context
	var game_context := decoded_context.data
	_load_expected_roster(game_context)
	var listen_port := int(context.get("port", 0))
	var transport := str(context.get("transport", "ws"))
	var document := {
		"schema_version": 1,
		"management_mode": "host-managed",
		"state": "ready",
		"game_session_id": context.game_session_id,
		"runtime_id": context.runtime_id,
		"assignment_digest": context.assignment_digest,
		"runtime_epoch": int(context.get("runtime_epoch", 0)),
		"roster_digest": str(game_context.get("roster_digest", "")),
		"admission_ready": _admission_available(),
		"listen_port": listen_port,
		"transport": transport,
		"ready_at_unix_ms": Time.get_unix_time_from_system() * 1000.0,
		"details": details.duplicate(true),
		"gamewave_sdk_version": preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_version.gd").installed(),
	}
	if details.get("listeners", null) is Array:
		document["listeners"] = (details["listeners"] as Array).duplicate(true)
	var write_error := _write_json_atomic(str(context.bootstrap_ready_file), document)
	if not write_error.ok:
		_fail_startup(write_error)
		return write_error
	ready_marked = true
	if _ready_ack != null:
		_ready_ack.arm()
	# Gameplay initialization has its own Host/MPS deadline. Player waiting
	# starts only after the explicit marker for releases using that protocol.
	if str(game_context.get("gameplay_ready_protocol_version", "")).is_empty():
		_arm_match_wait(game_context)
	return _success("ready", document)

func _arm_match_wait(game_context: Dictionary) -> void:
	_match_wait.configure(str(game_context.get("runtime_kind", "")), Time.get_ticks_msec(),
		int(match_roster_wait_seconds * 1000.0), int(match_empty_grace_seconds * 1000.0))

## Games call this after their scene, rules and required initial state are ready.
## Listener readiness and admitted-player counts never invoke this method.
func mark_gameplay_ready() -> SdkDataResult:
	if finished or _finish_pending or _transport_retired:
		return _failure("RUNTIME_TRANSPORT_RETIRED", "runtime incarnation is finished or retired")
	if not managed:
		return _success("local_mode", {})
	var decoded := _read_game_context()
	if not decoded.ok: return decoded
	if not decoded.data.has("gameplay_ready_protocol_version") or decoded.data.gameplay_ready_protocol_version == "":
		return _success("legacy_protocol", {})
	var readiness := GameplayReady.from_wire(decoded.data)
	if readiness == null:
		return _failure("GAMEPLAY_READY_CONTEXT_INVALID", "invalid GameplayReady runtime context")
	if not ready_marked:
		return _failure("RUNTIME_NOT_READY", "bootstrap must be ready before gameplay initialization commits")
	var validation := _validate_managed_context("gameplay_ready_file")
	if not validation.ok: return validation
	if readiness.binding.game_session_id != game_session_id() or readiness.binding.runtime_id != context.runtime_id \
			or readiness.binding.runtime_epoch != context.get("runtime_epoch") or readiness.assignment_digest != context.assignment_digest:
		return _failure("GAMEPLAY_READY_CONTEXT_INVALID", "GameplayReady binding does not match launch context")
	var document := readiness.signal_document()
	if gameplay_ready_marked:
		return _success("already_ready", document) if document == _gameplay_ready_document else _failure("GAMEPLAY_READY_CONTEXT_INVALID", "GameplayReady incarnation changed")
	var result := _write_json_atomic(str(context.gameplay_ready_file), document)
	if not result.ok: return result
	_gameplay_ready_document = document.duplicate(true)
	gameplay_ready_marked = true
	_arm_match_wait(decoded.data)
	gameplay_ready_written.emit(document.duplicate(true))
	return _success("ready", document)

func _record_player_joined(peer_id: int, user_id: String, client_instance_id: String, display_name: String = "") -> RosterStatus:
	if _match_admission_closed or _expire_match_wait():
		return _build_roster_status()
	var player := PlatformPlayerScript.new()
	player.peer_id = peer_id
	player.user_id = user_id
	player.client_instance_id = client_instance_id
	player.display_name = display_name
	player.joined_at_unix_ms = int(Time.get_unix_time_from_system() * 1000.0)
	_store_joined_player(peer_id, player)
	player_joined.emit(player)
	var status := _publish_roster_status()
	return status

func _record_player_rejected(peer_id: int, code: String, message: String, retryable: bool = false) -> void:
	player_rejected.emit(JoinRejectionScript.from_values(peer_id, code, message, retryable))

func _record_player_left(peer_id: int, departed_visit_id: String = "") -> RosterStatus:
	var visit_id := departed_visit_id if not departed_visit_id.is_empty() else world_visit_id(peer_id)
	if _world_transfer != null:
		_world_transfer.forget_arrival(peer_id, visit_id)
	if _world_session != null:
		_world_session.depart(peer_id)
	_pending_join_peers.erase(peer_id)
	_prune_world_retirements()
	_admission_options.erase(peer_id)
	var player: Variant = _joined_players.get(peer_id, _world_preparing_players.get(peer_id))
	_remove_joined_player(peer_id)
	_world_preparing_players.erase(peer_id)
	_world_frozen_peers.erase(peer_id)
	_sync_storage_connection_capacity()
	if player is PlatformPlayer:
		if player._commerce_active and not game_session_id().begins_with("world:"):
			_commerce_depart.call_deferred(player._commerce_session_id, player._commerce_connection_epoch)
		player_left.emit(player)
	return _publish_roster_status()

func _accept_local_join(peer_id: int, display_name: String, credential: String = "") -> void:
	if managed:
		return
	_pending_join_peers.erase(peer_id)
	var local_id := "local-peer-%d" % peer_id
	var local_instance_id := "local-client-%d" % peer_id
	if OS.is_debug_build() and not credential.is_empty():
		var fixture: Variant = JSON.parse_string(credential)
		if fixture is Dictionary and fixture.has("local_user_id"):
			var requested := str(fixture.local_user_id).strip_edges()
			if "--local-platform" in OS.get_cmdline_user_args():
				if not fixture.local_user_id is String or requested.is_empty() or requested.length() > 128 or requested != fixture.local_user_id or CharacterDescription._has_control(requested):
					_reject_local_join(peer_id, "Invalid local platform account ID")
					return
			else:
				if requested.is_empty() or requested.length() > 20 or requested.begins_with("0"):
					_reject_local_join(peer_id, "Local user ID must contain 1 to 20 digits without a leading zero")
					return
				for character: String in requested:
					if not character in "0123456789":
						_reject_local_join(peer_id, "Local user ID must use decimal digits")
						return
			local_id = requested
			if fixture.has("local_client_instance_id"):
				var incarnation: Variant = fixture.local_client_instance_id
				if not incarnation is String or incarnation.is_empty() or incarnation.length() > 128:
					_reject_local_join(peer_id, "Invalid local client incarnation")
					return
				local_instance_id = incarnation
	_record_player_joined(peer_id, local_id, local_instance_id, display_name)

## A rejected debug identity must terminate its connection just like rejected
## managed admission. Entity absence alone leaves startup waiting for its deadline.
func _reject_local_join(peer_id: int, message: String) -> void:
	_admission_options.erase(peer_id)
	var api := multiplayer
	var peer := api.multiplayer_peer if api != null else null
	# Commit transport retirement before publishing the rejection. Observers can
	# reenter admission or replace a transport; no outer cleanup may affect it.
	if not _transport_retired and peer != null and peer_id in api.get_peers():
		peer.disconnect_peer(peer_id)
	_record_player_rejected(peer_id, "INVALID_LOCAL_USER_ID", message)

## Internal once-only subscription for the already admitted peer. A transfer
## preparation retains the options until its target Visit is admitted.
func _take_admission_option(peer_id: int, key: String) -> String:
	if not is_peer_admitted(peer_id) or not _admission_options.has(peer_id): return ""
	var options: Dictionary = _admission_options[peer_id]
	var token: String = options.get(key, "")
	options.erase(key)
	if options.is_empty(): _admission_options.erase(peer_id)
	return token

func _authorize_udp_resume(peer_id: int, credential: String) -> int:
	if _transport_retired or finished or not is_peer_admitted(peer_id) or _world_session == null or not _world_session.accepting(): return 0
	var visit := world_visit_id(peer_id)
	var player := _joined_players[peer_id] as PlatformPlayer
	var ticket := _parse_ticket(credential)
	if visit.is_empty() or world_visit_state(visit) != "ACTIVE" or ticket == null or not ticket.ticket_id.begins_with("resume_ticket_"): return 0
	if ticket.user_id != player.user_id or ticket.client_instance_id != player.client_instance_id: return 0
	var generation := _context_generation
	var result := await admit_player(credential)
	if not result.ok or generation != _context_generation or _transport_retired or finished or not is_peer_admitted(peer_id): return 0
	if _joined_players.get(peer_id) != player or world_visit_id(peer_id) != visit or world_visit_state(visit) != "ACTIVE" or not _world_session.accepting(): return 0
	var data: Dictionary = result.data
	if data.get("visit_id") != visit or data.get("visit_state") != "ACTIVE" or data.get("connection_attempt_id") != ticket.connection_attempt_id or data.get("ticket_id") != ticket.ticket_id: return 0
	return ticket.ticket_generation

func _admit_managed_join(peer_id: int, credential: String, request_generation: int) -> void:
	var diagnostic := EntryProbe.new("server_join", context)
	diagnostic.bind({"peer_id": peer_id})
	diagnostic.mark("join_received")
	var owner := _ensure_world_session()
	var generation: int = owner.admission_started() if owner != null else 0
	var started := Time.get_ticks_msec()
	# Reserve before invoking the overridable entry: an override may await before
	# calling super. Another join must never replace this invocation's predicate.
	var owner_key := credential.sha256_text()
	var admission: SdkDataResult
	if _pending_admission_owners.has(owner_key):
		admission = SdkDataResult.failure("TICKET_REJECTED", "This credential already has a pending admission", 409)
	else:
		var current := func() -> bool: return _pending_is_current(peer_id, request_generation)
		_pending_admission_owners[owner_key] = current
		admission = await admit_player(credential)
		_pending_admission_owners.erase(owner_key)
	diagnostic.bind(admission.data)
	diagnostic.mark("admission_returned", {"http_status": admission.status_code})
	await _complete_managed_join(peer_id, request_generation, admission, started + 30000, diagnostic)
	_prune_world_retirements()
	diagnostic.finish("join_continuation_returned")
	if is_instance_valid(owner):
		owner.admission_finished(generation)

## A late admission may already have created a backend Visit. Register and close
## it without publishing gameplay; never admit/disconnect a replacement peer ID.
## INVALID_ADMISSION_RESPONSE rejects malformed Visit material or entry context.
func _complete_managed_join(peer_id: int, request_generation: int, admission: SdkDataResult, transfer_deadline: int = 0, diagnostic: RefCounted = null) -> void:
	if _transport_retired or _expire_match_wait():
		return
	var current := _pending_is_current(peer_id, request_generation)
	if not admission.ok:
		if current:
			_pending_join_peers.erase(peer_id)
			_reject_managed_peer(peer_id, admission)
		return
	var data: Dictionary = admission.data
	var document := _read_game_context()
	var exposed := PlayerIdentity.decode(data, document.ok and document.data.has("player_identity_protocol"))
	var user_id: String = exposed.player_id if exposed != null else ""
	if not document.ok or user_id.is_empty() or (exposed.mode == "opaque" and not document.data.has("player_identity_protocol")):
		if current:
			_pending_join_peers.erase(peer_id)
			_reject_managed_peer(peer_id, _failure("INVALID_ADMISSION_RESPONSE", "Admission game identity is missing, invalid or unsupported"))
		return
	if current:
		var rejection: SdkDataResult
		if game_session_id().begins_with("world:"):
			rejection = _world_admission_rejection(request_generation, user_id, str(data.get("client_instance_id", "")), str(data.get("visit_id", "")))
		else:
			var replacement: ClientReplacement = _client_replacements.get(user_id)
			if replacement != null and (replacement.retire_only or str(data.get("client_instance_id", "")) != replacement.client_instance_id):
				rejection = SdkDataResult.failure("CLIENT_REPLACED", "Client ownership was replaced", 409)
		if rejection != null:
			_pending_join_peers.erase(peer_id)
			_reject_managed_peer(peer_id, rejection)
			current = false
	data = data.merged(exposed.fields(), true)
	var player := PlatformPlayerScript.from_wire(data)
	if WireFields.strings(data, ["player_session_id"], ["player_session_id"]) and WireFields.unsigned(data.get("connection_epoch"), 1):
		player._commerce_session_id = data.player_session_id
		player._commerce_connection_epoch = int(data.connection_epoch)
	player.peer_id = peer_id
	player.joined_at_unix_ms = int(Time.get_unix_time_from_system() * 1000.0)
	var owner := _ensure_world_session()
	var transfer_entry := false
	var before_activation := Callable()
	if owner != null:
		current = current and _pending_is_current(peer_id, request_generation)
		if not WireFields.strings(data, ["user_id", "client_instance_id", "display_name", "visit_id", "visit_state"], ["user_id", "client_instance_id", "visit_id", "visit_state"]) or not WireFields.unsigned(data.get("visit_sequence")):
			if current:
				_reject_managed_peer(peer_id, _failure("INVALID_ADMISSION_RESPONSE", "World admission requires player identity and Visit material"))
			return
		var entry: WorldEntryContext
		if data.has("entry_context"):
			entry = WorldEntryContext.from_wire(data.entry_context)
			if entry == null or entry.destination_world_shard_id != game_session_id().trim_prefix("world:"):
				if current: _reject_managed_peer(peer_id, _failure("INVALID_ADMISSION_RESPONSE", "World entry context is invalid"))
				return
			transfer_entry = _requires_transfer_arrival(entry)
			if transfer_entry and (not current or _world_transfer == null):
				# MPS owns abandonment for a transfer that never acquired a local arrival.
				if current: _reject_managed_peer(peer_id, _failure("WORLD_TRANSFER_UNSUPPORTED", "This runtime has no transfer assembly"))
				if diagnostic != null: diagnostic.mark("transfer_arrival_abandoned")
				return
			if entry.checkpoint_protocol == 3 and entry.checkpoint_handoff != null \
					and entry.checkpoint_handoff.action == CheckpointHandoff.ACTION_PROMOTE:
				before_activation = _promote_direct_checkpoint.bind(entry.checkpoint_handoff.transfer_id)
		if diagnostic != null: diagnostic.mark("world_prepare_started")
		var prepared: SdkDataResult = await owner.prepare_player(player, data, current, transfer_entry,
			transfer_deadline, diagnostic, before_activation, entry, request_generation)
		if diagnostic != null: diagnostic.mark("world_prepare_returned", {"result_status": prepared.status_code})
		if not _pending_is_current(peer_id, request_generation):
			return
		if not prepared.ok:
			_pending_join_peers.erase(peer_id)
			_reject_managed_peer(peer_id, prepared, str(data.visit_id))
			return
		if transfer_entry:
			_pending_join_peers.erase(peer_id)
			# prepare_player can already have read WorldPersistence progress.
			# Try to reuse admission before player_preparing starts checkpoint reads.
			if storage != null and storage._adopt_admission_connection(_admission_http) and diagnostic != null:
				diagnostic.mark("storage_admission_connection_adopted")
			_world_transfer.prepare_arrival(peer_id)
			player_preparing.emit(PlatformPlayer.from_wire(player.to_wire()))
			return
	elif not current:
		return
	_pending_join_peers.erase(peer_id)
	_store_joined_player(peer_id, player)
	if not _take_admission_option(peer_id, "udp_resume_v1").is_empty() and not world_visit_id(peer_id).is_empty():
		var composite := multiplayer.multiplayer_peer
		if composite != null and composite.has_method("_delivery_backend"):
			var backend: MultiplayerPeer = composite.call("_delivery_backend", peer_id)
			if backend != null and backend.has_method("_enable_resume"): _enable_udp_resume(backend, peer_id)
	player_joined.emit(player)
	_publish_roster_status()
	if diagnostic != null: diagnostic.mark("roster_published")

# Required only by explicit protocol-3 PROMOTE; absence is a failed preparation,
# never permission to acknowledge ACTIVE without durable checkpoint evidence.
func _promote_direct_checkpoint(player: PlatformPlayer, visit_id: String, transfer_id: String) -> SdkDataResult:
	if _transport_retired or world_visit_id(player.peer_id) != visit_id:
		return _failure("WORLD_VISIT_RETIRED", "Checkpoint preparation owner changed")
	if not _world_checkpoint_promote.is_valid():
		return _failure("MAP_CHECKPOINT_PROMOTE_RETIRED", "Required checkpoint promotion owner is unavailable")
	var promoted: Variant = await _world_checkpoint_promote.call(player.peer_id, visit_id, transfer_id)
	if _transport_retired or world_visit_id(player.peer_id) != visit_id:
		return _failure("WORLD_VISIT_RETIRED", "Checkpoint preparation owner changed")
	return promoted if promoted is SdkDataResult else _failure("MAP_CHECKPOINT_PROMOTE_FAILED", "Invalid checkpoint promotion result")

func _register_world_arrival(player: PlatformPlayer, entry: WorldEntryContext, visit_id: String, deadline: int) -> void:
	_world_preparing_players[player.peer_id] = player
	_sync_storage_connection_capacity()
	_world_transfer.register_arrival(player.peer_id, entry, visit_id, deadline if deadline > 0 else Time.get_ticks_msec() + 30000)

func _requires_transfer_arrival(entry: WorldEntryContext) -> bool:
	if entry.checkpoint_protocol == 3:
		return entry.checkpoint_handoff != null \
			and entry.checkpoint_handoff.action == CheckpointHandoff.ACTION_PREPARE
	return entry.kind == "transfer" or entry.kind == "transfer_return"

func activate_transfer_player(peer_id: int, visit_id: String, transfer_id := "") -> SdkDataResult:
	var player: PlatformPlayer = _world_preparing_players.get(peer_id)
	if player == null or world_visit_id(peer_id) != visit_id or _world_frozen_peers.has(peer_id) or _transport_retired: return _failure("WORLD_VISIT_RETIRED", "Target preparation no longer owns this Visit")
	var entry := world_entry_context(peer_id)
	var diagnostic := EntryProbe.new("world_transfer_activation", {"game_session_id": game_session_id(),
		"runtime_id": str(context.get("runtime_id", "")), "runtime_epoch": int(context.get("runtime_epoch", 0)),
		"visit_id": visit_id, "transfer_id": entry.transfer_id if entry != null else transfer_id,
		"peer_id": peer_id})
	if not transfer_id.is_empty() and not _world_checkpoint_promote.is_null():
		if not _world_checkpoint_promote.is_valid(): return _failure("MAP_CHECKPOINT_PROMOTE_RETIRED", "Checkpoint promotion owner retired")
		diagnostic.mark("target_checkpoint_promotion_started")
		var promoted: SdkDataResult = await _world_checkpoint_promote.call(peer_id, visit_id, transfer_id)
		diagnostic.mark("target_checkpoint_promotion_returned", {"result_status": promoted.status_code})
		if not promoted.ok: return promoted
	diagnostic.mark("target_active_started")
	var activated: SdkDataResult = await _world_session.activate_preparing(peer_id, visit_id)
	diagnostic.mark("target_active_returned", {"result_status": activated.status_code})
	if not activated.ok: return activated
	if _world_preparing_players.get(peer_id) != player or _transport_retired: return _failure("WORLD_VISIT_RETIRED", "Target preparation owner changed")
	_world_preparing_players.erase(peer_id)
	_store_joined_player(peer_id, player)
	player_joined.emit(PlatformPlayer.from_wire(player.to_wire()))
	_publish_roster_status()
	return SdkDataResult.success()

## The World Visit of an admitted peer, "" outside a managed World session or
## when the peer has no current Visit. The SDK's map checkpoint binds its writes
## to this Visit.
func world_visit_id(peer_id: int) -> String:
	return _world_session.visit_id_for(peer_id) if _world_session != null else ""

func _enforces_inactivity_timeout(peer_id: int) -> bool:
	return _world_session == null or _world_session.enforces_inactivity_timeout(peer_id)

## End an admission that gameplay refuses or abandons: a map entry the SDK
## cannot complete, or a client that never reports readiness. The connection
## closes first, so observers cannot readmit this incarnation, and the player
## then leaves the roster through the ordinary departure path (World Visit
## close, player_left). `code` and `message` are diagnostics for the log.
func remove_player(peer_id: int, code: String, message: String) -> void:
	if _joined_players.has(peer_id) or _pending_join_peers.has(peer_id):
		SdkLog.info("server", "[platform] removing player %d: %s %s" % [peer_id, code, message])
	_disconnect_player(peer_id)

func _reject_managed_peer(peer_id: int, result: SdkDataResult, visit_id: String = "") -> void:
	_disconnect_player(peer_id, visit_id)
	_record_player_rejected(peer_id, result.error.code, result.error.message, result.error.retryable)

func _disconnect_player(peer_id: int, visit_id: String = "") -> void:
	if _disconnecting_peers.has(peer_id): return
	_disconnecting_peers[peer_id] = true
	var api := multiplayer
	var transport: MultiplayerPeer = api.multiplayer_peer if api != null else null
	var detached_scene_peer := false
	if transport != null and peer_id in api.get_peers():
		if api is SceneMultiplayer:
			# A forced native disconnect can leave SceneMultiplayer's roster intact.
			api.disconnect_peer(peer_id)
			detached_scene_peer = true
		else:
			transport.disconnect_peer(peer_id, true)
	_record_player_left(peer_id, visit_id)
	# SceneMultiplayer suppresses its signal during an explicit disconnect.
	# Notify the other SDK consumers after both rosters have been updated.
	if detached_scene_peer and is_instance_valid(api) and api == multiplayer \
			and api.multiplayer_peer == transport and peer_id not in api.get_peers():
		api.peer_disconnected.emit(peer_id)
	_disconnecting_peers.erase(peer_id)

func _ensure_world_session() -> WorldSession:
	if not managed or not game_session_id().begins_with("world:") or _transport_retired:
		return null
	if _world_session == null:
		_world_session = WorldSession.new(self)
		add_child(_world_session)
	return _world_session

## Optional game persistence, configured before World admission. Both callbacks
## receive (PlatformPlayer, visit_id) and return SdkDataResult, synchronously or
## asynchronously. Preparation precedes ACTIVE; saving follows CLOSING. An
## unsuccessful/unknown save never permits CLOSED or successful drain ACK.
func configure_world_persistence(prepare_player: Callable, save_player: Callable) -> SdkDataResult:
	var owner := _ensure_world_session()
	if owner == null:
		return _failure("WORLD_SESSION_REQUIRED", "A managed World runtime is required")
	return owner.configure_persistence(prepare_player, save_player)

func _on_world_drain_requested(command: DrainCommand) -> void:
	var owner := _ensure_world_session()
	if owner != null:
		owner.drain(command)

func _on_world_control_unavailable(_result: SdkDataResult) -> void:
	var peer := multiplayer.multiplayer_peer
	retire_transport()
	if peer != null:
		peer.close()

func _world_player_unavailable(peer_id: int, visit_id: String = "") -> void:
	_disconnect_player(peer_id, visit_id)

func _retire_world_players() -> void:
	# Commit every roster removal before emitting callbacks. Pending HTTP admits
	# remain tracked by the World owner until their responses/cleanup finish.
	_pending_join_peers.clear()
	_prune_world_retirements()
	var players := joined_players()
	_world_preparing_players.clear()
	_clear_joined_players()
	_world_frozen_peers.clear()
	for player: PlatformPlayer in players:
		player_left.emit(player)
	_publish_roster_status()
	if multiplayer.multiplayer_peer != null:
		for peer_id: int in multiplayer.get_peers():
			multiplayer.multiplayer_peer.disconnect_peer(peer_id, true)

func _world_visit_writes_confirmed(visit_id: String) -> SdkDataResult:
	# A seal owner freed without releasing it never falls back to success.
	if _unresolved_record_visits.has(visit_id) or (not _visit_writes_seal.is_null() and (not _visit_writes_seal.is_valid() or not _visit_writes_seal.call(visit_id))):
		return SdkDataResult.failure("WORLD_VISIT_WRITE_PENDING", "An SDK record write of this Visit is unresolved")
	return SdkDataResult.success()

## The seal owner (SessionServer's map checkpoints) stops: other Visits close
## freely again, while `unresolved` retain their blocking receipt evidence.
func _release_visit_writes_seal(seal: Callable, unresolved: Array[String]) -> void:
	if _visit_writes_seal != seal: return
	_visit_writes_seal = Callable()
	for visit_id: String in unresolved: _unresolved_record_visits[visit_id] = true

func _observe_shared_save(generation: int, save_generation: int) -> SdkDataResult:
	if _world_shared_save_bound and not _world_shared_save_confirmed and not _world_shared_save.is_valid():
		return _failure("WORLD_SAVE_OWNER_RETIRED", "Shared save owner retired before drain")
	if _world_shared_save.is_valid() and not _world_shared_save_confirmed:
		_world_persistence_event("shared_save_started")
		var saved: Variant = await _world_shared_save.call()
		if generation != _context_generation or _transport_retired or save_generation != _world_shared_save_generation:
			return _failure("CONNECTION_CANCELLED", "Shared save belongs to a retired runtime")
		if not saved is SdkResult:
			return _failure("WORLD_SAVE_RESULT_INVALID", "Shared save must return SdkResult")
		if not saved.ok:
			var failed := SdkDataResult.new({}, saved.status_code, saved.error)
			if not _world_shared_save_resumable: failed.error.retryable = false
			return failed
		_world_shared_save_confirmed = true
	return SdkDataResult.success()

func _limit_world_writes(deadline_ms: int) -> void:
	for service: Node in [storage, leaderboards]:
		if service != null and service.has_method("limit_write_deadline"):
			service.limit_write_deadline(maxi(1, deadline_ms))

func _close_world_persistence() -> SdkDataResult:
	var generation := _context_generation
	var save_generation := _world_shared_save_generation
	if _transport_retired: return _failure("RUNTIME_TRANSPORT_RETIRED", "World save owner retired")
	var command := current_world_drain()
	var report := command != null and command.report_final_save
	if report and _idle_storage_close != null: return SdkDataResult.success()
	if not report or _idle_save_result == null:
		var saved := await _observe_shared_save(generation, save_generation)
		if generation != _context_generation or _transport_retired or save_generation != _world_shared_save_generation:
			return _failure("CONNECTION_CANCELLED", "Shared save belongs to a retired runtime")
		_world_persistence_event("shared_save_returned", "" if saved.ok else saved.error.code)
		if report:
			_idle_save_result = saved
			# Either close can yield while confirming receipts. Seal both writers first.
			var deadline := Time.get_ticks_msec()
			for service: Node in [storage, leaderboards]:
				if service != null: service.limit_write_deadline(deadline)
		elif not saved.ok: return saved
	_world_persistence_event("sdk_persistence_close_started")
	var summary := await _close_persistence()
	if generation != _context_generation or _transport_retired or save_generation != _world_shared_save_generation:
		return _failure("CONNECTION_CANCELLED", "Persistence close belongs to a retired runtime")
	_world_persistence_event("sdk_persistence_close_returned", "WORLD_PERSISTENCE_UNCONFIRMED" if summary.status != "confirmed" else "")
	if report and summary.valid:
		_idle_storage_close = summary
		return SdkDataResult.success()
	if summary.status != "confirmed":
		var result := _failure("WORLD_PERSISTENCE_UNCONFIRMED", "Drain persistence is not confirmed")
		# Recheck only unresolved receipts. A known failed write never becomes ACK.
		result.error.retryable = summary.valid and summary.failed_count == 0 and summary.unknown_count > 0
		return result
	return SdkDataResult.success()

func _world_persistence_event(stage: String, code: String = "") -> void:
	var command: DrainCommand = _world_control.current_command() if _world_control != null else null
	if command == null: return
	SdkLog.event(SdkLog.Level.INFO if code.is_empty() else SdkLog.Level.WARN, "world",
		{"stage": stage, "operation_id": command.operation_id, "runtime_id": command.runtime_id,
		"runtime_epoch": command.runtime_epoch, "code": code}, "WORLD_DRAIN_DIAGNOSTIC ")

func _pending_is_current(peer_id: int, request_generation: int) -> bool:
	return not _transport_retired and not _match_admission_closed and _pending_join_peers.has(peer_id) and _pending_join_peers[peer_id] == request_generation

func admit_player(ticket_value: Variant) -> SdkDataResult:
	var current: Callable = _pending_admission_owners.get(str(ticket_value).sha256_text(), Callable())
	if _match_admission_closed: return _failure("MATCH_DRAINING", "Match player admission is closed")
	if _transport_retired:
		return _failure("RUNTIME_TRANSPORT_RETIRED", "runtime transport incarnation is retired")
	if not managed:
		return _success("local_mode", {})
	var ticket := _parse_ticket(ticket_value)
	if ticket == null:
		return _failure("MALFORMED_TICKET", "join ticket is malformed")
	# A normal pending join must never redeem a route replacement or run
	# prepare_player for an already active Visit. Only the handoff owns it.
	if ticket.ticket_id.begins_with("resume_ticket_") and not current.is_null():
		return _failure("TICKET_REJECTED", "Transport ticket requires an active player")
	if ticket.game_session_id != str(context.get("game_session_id", "")):
		return _failure("WRONG_SESSION", "join ticket belongs to another game session")
	var document := _read_game_context()
	if not document.ok: return document
	if document.data.has("player_identity_protocol") and (ticket.identity == null or not ticket.identity.declared):
		return _failure("MALFORMED_TICKET", "Game identity metadata is required")
	if _host_proxy != null:
		var owner := _host_proxy
		var result: SdkDataResult = await owner.admit(self, ticket.to_wire(), admission_timeout_seconds)
		if owner != _host_proxy or _transport_retired or _match_admission_closed:
			return _failure("RUNTIME_TRANSPORT_RETIRED", "Runtime retired during Host proxy admission")
		return _validate_admission_player(result.data, ticket) if result.ok else result
	var runtime_validation := _validate_managed_context("control_plane_url")
	if not runtime_validation.ok:
		return runtime_validation
	var prepared := _prepare_admission(ticket)
	if not prepared.ok:
		return prepared
	var request_payload: Dictionary = prepared.data
	var admission_generation := _context_generation
	# Bot admission retains its separate non-consuming confirmation protocol.
	var recover_player := not (str(request_payload.game_session_id).begins_with("world:") and str(request_payload.ticket_id).begins_with("bot_ticket_"))
	var admission_deadline := Time.get_ticks_msec() + 15000
	var encoded_payload := JSON.stringify(request_payload)
	var retired := func() -> bool:
		return _transport_retired or admission_generation != _context_generation
	var diagnostic := EntryProbe.new("admission_http", request_payload)
	diagnostic.bind(context)

	var control_plane_url := str(context.control_plane_url).strip_edges().trim_suffix("/")
	var url := "%s/internal/v1/game-sessions/%s/runtime/admit" % [
		control_plane_url, str(context.game_session_id).uri_encode()
	]
	var completed: Array = [HTTPRequest.RESULT_TIMEOUT, 0, PackedStringArray(), PackedByteArray()]
	var connection_details := {}
	for attempt in range(2 if recover_player else 1):
		if retired.call() or (not current.is_null() and not current.call()):
			diagnostic.finish("retired")
			return _failure("RUNTIME_TRANSPORT_RETIRED", "Admission owner retired")
		var timeout := admission_timeout_seconds
		if recover_player:
			var remaining_seconds := float(admission_deadline - Time.get_ticks_msec()) / 1000.0
			timeout = minf(10.0 if attempt == 0 else 5.0, remaining_seconds)
		if recover_player and timeout <= 0: break
		var retry_transport: RuntimeHTTP = RuntimeHTTP.new(get_tree(), RuntimeHTTP.IDLE_LIFETIME_MS) if attempt > 0 and not OS.has_feature("web") else null
		var transport := retry_transport if retry_transport != null else _admission_http
		if not OS.has_feature("web") and timeout > 0 and transport != null and transport.has_available_lane():
			var response := await transport.request(url, PackedStringArray(["Content-Type: application/json"]), encoded_payload, timeout, diagnostic.transport_event, HTTPClient.METHOD_POST, retired, true, current)
			connection_details = response.diagnostics()
			completed = [response.result, response.status, PackedStringArray(), response.body]
		else:
			var request := HTTPRequest.new()
			request.timeout = timeout
			add_child(request)
			diagnostic.attach(request)
			diagnostic.mark("request_called")
			var request_error := request.request(url, PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, encoded_payload)
			diagnostic.mark("request_returned", {"result": request_error})
			if request_error != OK:
				diagnostic.finish("start_failed")
				request.queue_free()
				return _failure("ADMISSION_UNAVAILABLE", error_string(request_error))
			completed = await request.request_completed
			request.queue_free()
		if retry_transport != null: retry_transport.close()
		# Refusal headers are definitive even when their response body is lost.
		if int(completed[1]) >= 300: break
		if int(completed[0]) not in [HTTPRequest.RESULT_TIMEOUT, HTTPRequest.RESULT_CONNECTION_ERROR, HTTPRequest.RESULT_NO_RESPONSE, HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_CHUNKED_BODY_SIZE_MISMATCH]: break
		# Only the admission owner may repeat the exact operation. The generic
		# HTTP transport still never replays a dispatched POST.
		if retired.call() or (not current.is_null() and not current.call()): break
	diagnostic.mark("transport_callback", {"http_status": int(completed[1]), "result": int(completed[0])})
	if _transport_retired or admission_generation != _context_generation:
		diagnostic.finish("retired")
		return _failure("RUNTIME_TRANSPORT_RETIRED", "runtime transport retired while admission was pending")
	var transport_result := int(completed[0])
	var status := int(completed[1])
	if transport_result != HTTPRequest.RESULT_SUCCESS:
		connection_details["transport_result"] = transport_result
		diagnostic.finish("ADMISSION_UNAVAILABLE", connection_details)
		var failure := _failure("ADMISSION_UNAVAILABLE", "runtime admission request failed")
		failure.error.details = connection_details
		return await _confirm_unknown_bot_admission(request_payload, admission_generation, failure, ticket)
	var diagnostic_decode_started := Time.get_ticks_usec()
	var json := JSON.new()
	var body: Variant = json.data if json.parse((completed[3] as PackedByteArray).get_string_from_utf8()) == OK else null
	diagnostic.mark("decoded", {"decode_us": Time.get_ticks_usec()-diagnostic_decode_started, "http_status": status})
	diagnostic.finish("http_completed")
	if status < 200 or status >= 300:
		var code := "TICKET_REJECTED" if status in [400, 401, 403, 404, 409, 410, 422] else "ADMISSION_UNAVAILABLE"
		var failure := _failure(code, _response_message(body, "runtime admission returned HTTP %d" % status))
		if status >= 500:
			return await _confirm_unknown_bot_admission(request_payload, admission_generation, failure, ticket)
		return failure
	if not body is Dictionary:
		return await _confirm_unknown_bot_admission(request_payload, admission_generation, _failure("INVALID_ADMISSION_RESPONSE", "runtime admission response is not an object"), ticket)
	var validated := _validate_admission_response(body.get("data"), request_payload, ticket)
	return validated if validated.ok else await _confirm_unknown_bot_admission(request_payload, admission_generation, validated, ticket)

func _validate_admission_response(data: Variant, payload: Dictionary, ticket: AdmissionCredential) -> SdkDataResult:
	var validated := _validate_admission_player(data, ticket)
	if not validated.ok:
		return validated
	if str(payload.get("game_session_id", "")).begins_with("world:") and str(payload.get("ticket_id", "")).begins_with("bot_ticket_"):
		# A valid identity alone cannot register or close a committed Bot Visit.
		# Initial and confirmation replies must preserve the same Visit binding.
		if data.get("user_id") != payload.user_id \
			or data.get("client_instance_id") != payload.client_instance_id \
			or data.get("ticket_id") != payload.ticket_id \
			or data.get("game_session_id") != payload.game_session_id \
			or data.get("connection_attempt_id") != payload.connection_attempt_id \
			or data.get("visit_state") != "ACTIVE" \
			or not WireFields.strings(data, ["visit_id", "display_name"], ["visit_id"]) \
			or not WireFields.unsigned(data.get("visit_sequence")):
			return _failure("INVALID_ADMISSION_RESPONSE", "Admission changed or omitted the Bot Visit binding")
		if data.has("entry_context"):
			var entry := WorldEntryContext.from_wire(data.entry_context)
			if entry == null or entry.destination_world_shard_id != str(payload.game_session_id).trim_prefix("world:"):
				return _failure("INVALID_ADMISSION_RESPONSE", "Bot admission entry context is invalid")
	return validated

# Both direct adapters and managed joins consume the same authenticated result.
# The response may not change the identity frozen in the client's credential.
func _validate_admission_player(data: Variant, ticket: AdmissionCredential) -> SdkDataResult:
	var document := _read_game_context()
	if not document.ok: return document
	var required := document.data.has("player_identity_protocol")
	var exposed := PlayerIdentity.decode(data, required)
	if ticket == null or exposed == null or exposed.player_id != ticket.user_id \
			or (exposed.mode == "opaque" and not required) \
			or (ticket.identity != null and ticket.identity.declared and not ticket.identity.same_binding(exposed)):
		return _failure("INVALID_ADMISSION_RESPONSE", "Admission changed or omitted the ticket's game identity")
	if (required or data.has("client_instance_id")) and data.get("client_instance_id") != ticket.client_instance_id:
		return _failure("INVALID_ADMISSION_RESPONSE", "Admission changed the ticket's client binding")
	return _success("admitted", data.merged(exposed.fields(), true))

func _confirm_unknown_bot_admission(payload: Dictionary, generation: int, original: SdkDataResult, ticket: AdmissionCredential) -> SdkDataResult:
	if not str(payload.get("game_session_id", "")).begins_with("world:") or not str(payload.get("ticket_id", "")).begins_with("bot_ticket_"):
		return original
	# A separate, non-consuming endpoint cannot replay admission on old MPS.
	# The exact original operation/binding/ticket remains the only authority.
	var url := "%s/internal/v1/game-sessions/%s/runtime/bot-admission-confirmation" % [
		str(context.control_plane_url).trim_suffix("/"), str(payload.game_session_id).uri_encode()]
	for attempt in range(3):
		if _transport_retired or generation != _context_generation:
			return _failure("RUNTIME_TRANSPORT_RETIRED", "Runtime retired during admission confirmation")
		var request := HTTPRequest.new()
		request.timeout = 5.0
		request.body_size_limit = 65536
		request.max_redirects = 0
		add_child(request)
		var completed: Array = []
		if request.request(url, PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, JSON.stringify(payload)) == OK:
			completed = await request.request_completed
		request.queue_free()
		if _transport_retired or generation != _context_generation:
			return _failure("RUNTIME_TRANSPORT_RETIRED", "Runtime retired during admission confirmation")
		if not completed.is_empty() and int(completed[0]) == HTTPRequest.RESULT_SUCCESS:
			var status := int(completed[1])
			var body: Variant = JSON.parse_string((completed[3] as PackedByteArray).get_string_from_utf8())
			if status == 200 and body is Dictionary:
				var validated := _validate_admission_response(body.get("data"), payload, ticket)
				return validated if validated.ok else original
			# Older servers return 404. A refusal is never permission to submit
			# another admission. Only a missing receipt may race the first commit.
			var pending: bool = status == 409 and body is Dictionary and body.get("data") is Dictionary and body.data.get("reason") == "ADMISSION_NOT_CONFIRMED"
			if status < 500 and not pending:
				return original
		if attempt < 2:
			await get_tree().create_timer(0.25 * (attempt + 1)).timeout
	return original

func _prepare_admission(ticket: AdmissionCredential) -> SdkDataResult:
	var decoded_context := _read_game_context()
	if not decoded_context.ok:
		return decoded_context
	var game_context := decoded_context.data
	var raw_binding: Variant = game_context.get("runtime_binding", {})
	if not raw_binding is Dictionary:
		return _failure("RUNTIME_BINDING_MISSING", "game context does not contain runtime_binding")
	var binding := RuntimeBinding.from_wire(raw_binding)
	if binding == null or not binding.is_complete():
		return _failure("RUNTIME_BINDING_INCOMPLETE", "game context has an invalid or incomplete runtime binding")
	if binding.game_session_id != game_session_id() or binding.runtime_id != str(context.get("runtime_id", "")):
		return _failure("RUNTIME_BINDING_MISMATCH", "runtime binding belongs to another session or runtime")
	if ticket == null:
		return _failure("MALFORMED_TICKET", "join credential is incomplete")
	if game_context.has("player_identity_protocol") and (ticket.identity == null or not ticket.identity.declared):
		return _failure("MALFORMED_TICKET", "Game identity metadata is required")
	# Client fields are explicitly allowlisted; host binding always owns identity.
	var request := binding.to_wire()
	request.merge(ticket.to_wire(), false)
	if ticket.operation_id.is_empty():
		request["operation_id"] = "godot-admit-%s-%s" % [ticket.connection_attempt_id, ticket.ticket_id]

	return _success("prepared", request)

func _game_kv_request(operation: String, payload: Dictionary) -> SdkDataResult:
	return await _assignment_request("game-kv/" + operation, payload, "GAME_KV")

## Internal chat transport material for the current runtime context.
func _runtime_chat_connection() -> RuntimeChatConnection:
	if not managed or finished or is_transport_retired() or not game_session_id().begins_with("world:"): return null
	var binding := _world_binding_context()
	if binding == null or not binding.is_complete(): return null
	var result := RuntimeChatConnection.new()
	result.binding = binding
	if _host_proxy != null:
		result.credential = _host_proxy.world_assignment_bearer()
		result.url = _host_proxy.world_chat_url()
		return result
	var base := str(context.get("control_plane_url", "")).trim_suffix("/")
	var credential := OS.get_environment("GAMEWAVE_RUNTIME_ASSIGNMENT_TOKEN").strip_edges()
	if credential.is_empty() or (not base.begins_with("https://") and not base.begins_with("http://")): return null
	result.credential = credential
	result.url = base.replace("https://", "wss://").replace("http://", "ws://") + "/internal/v1/game-sessions/" + game_session_id().uri_encode() + "/runtime/chat"
	return result

func _world_binding_context() -> RuntimeBinding:
	var path: String = str(context.get("game_context_file", ""))
	var document: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if not path.is_empty() and FileAccess.file_exists(path) else null
	return _binding_from_context(document)

func _binding_from_context(document: Variant) -> RuntimeBinding:
	if not document is Dictionary or not document.get("runtime_binding") is Dictionary:
		return null
	var binding := RuntimeBinding.from_wire(document.runtime_binding)
	if binding == null: return null
	if str(binding.game_session_id) != game_session_id() or str(binding.runtime_id) != str(context.get("runtime_id", "")) or int(binding.runtime_epoch) != int(context.get("runtime_epoch", 0)) or str(document.get("assignment_digest", "")) != str(context.get("assignment_digest", "")):
		return null
	return binding

func _configure_world_control() -> void:
	if not managed or not game_session_id().begins_with("world:"):
		if _world_control != null:
			_world_control.configure(Callable(), null)
		return
	var binding := _world_binding_context()
	if binding == null:
		# A rejected replacement must retire the previous binding and command too.
		if _world_control != null:
			_world_control.configure(Callable(), null)
		return
	if _world_control == null:
		_world_control = WorldControl.new()
		_world_control.drain_requested.connect(func(command: DrainCommand): world_drain_requested.emit(command))
		_world_control.authority_lost.connect(func(result: SdkDataResult): world_control_unavailable.emit(result.copy()))
		_world_control.match_assignments_observed.connect(func(assignments: Array[GlobalMatchAssignment]): global_match_assignments.emit(assignments))
		add_child(_world_control)
	_world_control.configure(_world_control_request, binding)
	if _world_shared_save_bound and _world_shared_save.is_valid():
		_world_control.enable_release_updates()

func _world_control_request(path: String, payload: Dictionary, timeout_seconds := -1.0) -> SdkDataResult:
	var result := await _assignment_request("runtime/" + path, payload, "WORLD_CONTROL", timeout_seconds)
	if not result.ok: return result
	var document := _read_game_context()
	if not document.ok: return document
	if not document.data.has("player_identity_protocol"): return result
	for key: String in ["match_assignments", "room_run_progress"]:
		if not result.data.get(key, []) is Array:
			return SdkDataResult.failure("WORLD_CONTROL_RESPONSE_INVALID", "Invalid identity inventory", 502)
		for raw: Variant in result.data.get(key, []):
			if key == "match_assignments":
				if PlayerIdentity.decode(raw, true) == null:
					return SdkDataResult.failure("WORLD_CONTROL_RESPONSE_INVALID", "Game identity metadata is required", 502)
			elif RoomRunAssignment.decode(raw, true) == null:
				return SdkDataResult.failure("WORLD_CONTROL_RESPONSE_INVALID", "Room player identity metadata is required", 502)
	return result

func global_matchmaking_enqueue(ticket_id: String, visit_id: String, queue_key: String, target_map_id := "") -> SdkDataResult:
	var current := _world_binding_context()
	if current == null: return _failure("MATCHMAKING_UNAVAILABLE", "Runtime binding is unavailable")
	var payload := current.to_wire()
	payload.merge({"ticket_id": ticket_id, "visit_id": visit_id, "queue_key": queue_key})
	if not target_map_id.is_empty(): payload["target_map_id"] = target_map_id
	return await _assignment_request("runtime/matchmaking/enqueue", payload, "MATCHMAKING")

func global_matchmaking_cancel(ticket_id: String, visit_id: String, queue_key: String, target_map_id := "") -> SdkDataResult:
	var current := _world_binding_context()
	if current == null: return _failure("MATCHMAKING_UNAVAILABLE", "Runtime binding is unavailable")
	var payload := current.to_wire()
	payload.merge({"ticket_id": ticket_id, "visit_id": visit_id, "queue_key": queue_key})
	if not target_map_id.is_empty(): payload["target_map_id"] = target_map_id
	return await _assignment_request("runtime/matchmaking/cancel", payload, "MATCHMAKING")

func global_matchmaking_ack(assignment_id: String) -> SdkDataResult:
	var current := _world_binding_context()
	if current == null: return _failure("MATCHMAKING_UNAVAILABLE", "Runtime binding is unavailable")
	var payload := current.to_wire()
	payload["assignment_id"] = assignment_id
	return await _assignment_request("runtime/matchmaking/ack", payload, "MATCHMAKING")

func current_world_drain() -> DrainCommand:
	return _world_control.current_command() if _world_control != null else null

func acknowledge_world_drain(operation_id: String) -> SdkDataResult:
	if _world_control == null:
		return _failure("WORLD_CONTROL_UNAVAILABLE", "managed World control is not configured")
	if _idle_storage_close == null:
		return await _world_control.acknowledge(operation_id)
	var report := {"status": "confirmed", "storage_status": _idle_storage_close.status}
	if not _idle_save_result.ok:
		var code := _idle_save_result.error.code
		var unknown := code in ["OUTCOME_UNKNOWN", "SAVE_BUDGET_EXCEEDED"] or code.ends_with("TIMEOUT") or code.ends_with("TIMED_OUT") or _idle_save_result.status_code in [408, 504]
		report["status"] = "unknown" if unknown else "failed"
		report["error_code"] = code
	return await _world_control.acknowledge(operation_id, report)

func register_world_visit(admission: Dictionary) -> SdkDataResult:
	if _transport_retired:
		return _failure("RUNTIME_TRANSPORT_RETIRED", "Retired runtime cannot register a Visit")
	if not managed or str(admission.get("visit_id", "")).is_empty():
		return _failure("WORLD_VISIT_INVALID", "managed World admission is required")
	if _world_visits == null:
		var binding := _world_binding_context()
		if binding == null:
			return _failure("WORLD_VISIT_CONTEXT_INVALID", "runtime binding context does not match assignment")
		_world_visits = WorldVisits.new()
		_world_visits.remote_closing_observed.connect(_on_remote_closing_observed)
		_world_visits.room_seat_window_changed.connect(_on_room_seat_window_changed)
		_world_visits.room_seat_deadline_confirmed.connect(_on_room_seat_deadline_confirmed)
		_world_visits.visit_state_changed.connect(_on_world_visit_state_changed)
		_world_visits.visit_unavailable.connect(_on_world_visit_unavailable)
		add_child(_world_visits)
		_world_visits.configure(_world_visit_request, binding)
	return _world_visits.register_visit(admission)

func _on_world_visit_state_changed(visit_id: String, state: String) -> void:
	world_visit_state_changed.emit(visit_id, state)

func _on_world_visit_unavailable(visit_id: String, state: String) -> void:
	if not _client_replacements.is_empty():
		var player := world_visit_identity(visit_id)
		if player != null:
			var receipt: ClientReplacement = _client_replacements.get(player.user_id)
			if receipt != null and receipt.old_visit_id == visit_id:
				_client_replacements.erase(player.user_id)
	# A heartbeat can confirm CLOSED before local departure. The exact
	# Visit owner also handles the synchronous reply to its own close.
	if _world_session != null:
		_world_session.unavailable(visit_id, state)
	world_visit_unavailable.emit(visit_id, state)

func activate_world_visit(visit_id: String) -> SdkDataResult:
	return await _transition_world_visit(visit_id, "ACTIVE")

func closing_world_visit(visit_id: String) -> SdkDataResult:
	return await _transition_world_visit(visit_id, "CLOSING")

func close_world_visit(visit_id: String) -> SdkDataResult:
	return await _transition_world_visit(visit_id, "CLOSED")

func world_visit_state(visit_id: String) -> String:
	return _world_visits.visit_state(visit_id) if _world_visits != null else ""

func _transition_world_visit(visit_id: String, state: String, deadline_ms: int = 0) -> SdkDataResult:
	if _world_visits == null:
		return _failure("WORLD_VISIT_UNKNOWN", "World Visit is not registered")
	return await _world_visits.transition(visit_id, state, deadline_ms)

# Optional exact-history lookup. Failure is absence of cleanup authority, not
# an admission failure. The existing assignment transport owns credentials.
func _checkpoint_history_discard_authorized(peer_id: int, transfer_id: String) -> bool:
	var generation := _context_generation
	var visit := world_visit_id(peer_id)
	var player := world_player_identity(peer_id)
	var entry := world_entry_context(peer_id)
	var binding := _world_binding_context()
	if transfer_id.is_empty() or player == null or binding == null or entry == null \
			or entry.checkpoint_protocol != 3 or entry.checkpoint_handoff == null \
			or entry.checkpoint_handoff.action not in [CheckpointHandoff.ACTION_NONE, CheckpointHandoff.ACTION_DISCARD] \
			or entry.destination_world_shard_id != game_session_id().trim_prefix("world:") \
			or not _checkpoint_history_owner_current(peer_id, visit, player.user_id, generation):
		return false
	var result := await _assignment_request("runtime/world-transfers/%s/status" % transfer_id.uri_encode(),
		{"runtime_binding": binding.to_wire(), "current_visit_id": visit}, "WORLD_TRANSFER", WORLD_REQUEST_TIMEOUT_SECONDS)
	if not _checkpoint_history_owner_current(peer_id, visit, player.user_id, generation) \
			or not result.ok or not result.data is Dictionary or result.data.get("current_visit_id") != visit:
		return false
	var proof := CheckpointHandoff.from_wire(result.data.get("checkpoint_handoff"))
	return proof != null and proof.action == CheckpointHandoff.ACTION_DISCARD \
		and proof.transfer_id == transfer_id and proof.authority_world_shard_id == entry.destination_world_shard_id


func _checkpoint_history_owner_current(peer_id: int, visit: String, user: String, generation: int) -> bool:
	if _transport_retired or generation != _context_generation or visit.is_empty() \
			or world_visit_id(peer_id) != visit or world_visit_state(visit) not in ["PREPARING", "ACTIVE"]:
		return false
	var player := world_player_identity(peer_id)
	return player != null and not user.is_empty() and player.user_id == user


func _world_visit_request(payload: Dictionary, timeout_seconds: float = 0.0) -> SdkDataResult:
	return await _assignment_request("runtime/world-visits", payload, "WORLD_VISIT", timeout_seconds)

const AvatarProfile := preload("res://addons/gamewave_sdk/platform/server/avatar_profile.gd")
var _avatar_profile: AvatarProfile

var _avatar_scope := ""

func _read_character_profile(account: String, _allowed_asset_hosts: PackedStringArray) -> UserProfileResult:
	if _transport_retired or account.is_empty():
		return UserProfileResult.new(null, 409, SdkError.new("PROFILE_RETIRED", "Runtime has retired"))
	if not AvatarProfile.supports_account(account):
		return await read_user_profile(account)
	var request: Callable
	var scope: String
	if managed:
		var binding := _world_binding_context()
		if binding == null or not binding.is_complete():
			return UserProfileResult.new(null, 409, SdkError.new("RUNTIME_BINDING_INCOMPLETE", "A complete binding is required"))
		scope = JSON.stringify(binding.to_wire()) + ":" + str(_context_generation)
		request = _read_runtime_appearance.bind(binding, _context_generation)
	elif OS.is_debug_build() and "--local-platform" in OS.get_cmdline_user_args():
		var snapshot := _read_local_profile_snapshot(account)
		if snapshot != null: return snapshot
		var platform := get_node_or_null("/root/Platform")
		if platform == null or not is_instance_valid(platform.auth) or platform.auth.principal.get("user_id") != account:
			return UserProfileResult.new(null, 403, SdkError.new("PROFILE_FORBIDDEN", "Only the signed-in player's appearance is available"))
		scope = "local:%s:%s:%s" % [account, platform.auth.get_instance_id(), platform.auth.generation]
		request = _read_local_appearance.bind(platform, platform.auth, platform.auth.generation)
	else:
		return await read_user_profile(account)
	if _avatar_profile == null or scope != _avatar_scope:
		var previous := _avatar_profile
		_avatar_scope = scope
		_avatar_profile = AvatarProfile.new(request)
		add_child(_avatar_profile)
		if previous != null: previous.retire()
	var result := await _avatar_profile.read(account)
	if _transport_retired or scope != _avatar_scope:
		return UserProfileResult.new(null, 409, SdkError.new("PROFILE_RETIRED", "Appearance reader changed"))
	return result

func _read_runtime_appearance(resource: String, account: String, timeout_seconds: int, binding: RuntimeBinding, generation: int) -> SdkDataResult:
	var current := _world_binding_context()
	if _transport_retired or generation != _context_generation or current == null or current.to_wire() != binding.to_wire():
		return SdkDataResult.failure("PROFILE_RETIRED", "Assignment changed", 409)
	var payload := binding.to_wire()
	payload.player_ids = [account]
	payload.appearance = resource
	var result := await _assignment_request("user-profiles/read", payload, "APPEARANCE", timeout_seconds)
	current = _world_binding_context()
	if _transport_retired or generation != _context_generation or current == null or current.to_wire() != binding.to_wire():
		return SdkDataResult.failure("PROFILE_RETIRED", "Assignment changed", 409)
	return result

func _read_local_appearance(resource: String, account: String, timeout_seconds: int, platform: Node, identity: RefCounted, generation: int) -> SdkDataResult:
	if not is_instance_valid(platform) or platform.auth != identity or identity.generation != generation or identity.principal.get("user_id") != account:
		return SdkDataResult.failure("PROFILE_RETIRED", "Local identity changed", 409)
	var result: SdkDataResult = await platform.client.request(HTTPClient.METHOD_GET, "/v1/me/appearance/" + resource, null, {"timeout_seconds":timeout_seconds})
	if _transport_retired or not is_instance_valid(platform) or platform.auth != identity or identity.generation != generation:
		return SdkDataResult.failure("PROFILE_RETIRED", "Local identity changed", 409)
	return result

## Profile requests share the current assignment and never accept a client account.
func read_user_profile(account: String) -> UserProfileResult:
	if _transport_retired or account.is_empty(): return UserProfileResult.new(null, 409, SdkError.new("PROFILE_RETIRED", "Runtime has retired"))
	if not managed:
		if OS.is_debug_build() and "--local-platform" in OS.get_cmdline_user_args():
			var snapshot := _read_local_profile_snapshot(account)
			if snapshot != null: return snapshot
			var platform := get_node_or_null("/root/Platform")
			if platform == null or not is_instance_valid(platform.auth) or str(platform.auth.principal.get("user_id", "")) != account:
				return UserProfileResult.new(null, 403, SdkError.new("PROFILE_FORBIDDEN", "Local platform identity can only read its own profile"))
			var identity: RefCounted = platform.auth
			var generation: int = identity.generation
			var profile: UserProfileResult = await platform._read_own_profile()
			if _transport_retired or not is_instance_valid(platform) or platform.auth != identity or identity.generation != generation:
				return UserProfileResult.new(null, 409, SdkError.new("PROFILE_RETIRED", "Local profile request owner retired"))
			return profile
		# Explicit local test data; no claim of platform identity or persistence.
		var raw := {"schema_version":1, "revision":"0", "updated_at":"", "character":CharacterDescription.default_avatar().to_wire()}
		if OS.is_debug_build():
			for arg: String in OS.get_cmdline_user_args():
				if arg.begins_with("--character-profiles="):
					var fixtures: Variant = JSON.parse_string(FileAccess.get_file_as_string(arg.trim_prefix("--character-profiles=")))
					if fixtures is Dictionary and fixtures.get(account) is Dictionary: raw = fixtures[account]
		return UserProfileResult.new(UserProfile.from_wire(raw))
	var binding := _world_binding_context()
	if binding == null or not binding.is_complete(): return UserProfileResult.new(null, 409, SdkError.new("RUNTIME_BINDING_INCOMPLETE", "A complete binding is required"))
	var stamp := JSON.stringify(binding.to_wire())
	var payload := binding.to_wire()
	payload.player_ids = [account]
	var result := await _assignment_request("user-profiles/read", payload, "PROFILE")
	var current := _world_binding_context()
	if _transport_retired or current == null or JSON.stringify(current.to_wire()) != stamp: return UserProfileResult.new(null, 409, SdkError.new("PROFILE_RETIRED", "Profile request owner retired"))
	if not result.ok:
		var status := result.error.http_status if result.error.http_status > 0 else result.status_code
		return UserProfileResult.new(null, status, result.error)
	if not result.data.get("profiles") is Dictionary: return UserProfileResult.new()
	return UserProfileResult.new(UserProfile.from_wire(result.data.profiles.get(account)))

# 本地宿主在玩家认证后写入按账号隔离的快照；正式 Runtime 始终使用 assignment 授权。
func _read_local_profile_snapshot(account: String) -> UserProfileResult:
	if "--local-direct" not in OS.get_cmdline_user_args(): return null
	for argument: String in OS.get_cmdline_user_args():
		if not argument.begins_with("--character-profiles="): continue
		var filename := argument.trim_prefix("--character-profiles=")
		var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(filename)) if FileAccess.file_exists(filename) else null
		if not raw is Dictionary or not raw.get(account) is Dictionary:
			return UserProfileResult.new(null, 404, SdkError.new("PROFILE_UNAVAILABLE", "本地临时玩家角色快照不存在"))
		var profile: UserProfile = UserProfile.from_wire(raw[account])
		if profile == null:
			return UserProfileResult.new(null, 502, SdkError.new("PROFILE_INVALID", "本地临时玩家角色快照无效"))
		return UserProfileResult.new(profile)
	return null

func _game_config_request(operation: String, values: Dictionary) -> SdkDataResult:
	if _transport_retired or not is_inside_tree(): return _config_cancelled()
	var binding := _world_binding_context()
	if binding == null or not binding.is_complete(): return _failure("RUNTIME_BINDING_INCOMPLETE", "A complete runtime binding is required")
	var payload := binding.to_wire()
	var stamp := JSON.stringify(payload)
	var generation := _context_generation
	payload.merge(values)
	if OS.has_feature("web"):
		if _config_web_http == null:
			_config_web_http = ConfigHTTP.new()
			add_child(_config_web_http)
	elif _config_http == null:
		_config_http = RuntimeHTTP.new(get_tree())
	var owner := _config_request_generation
	var attempts := CONFIG_INITIAL_ATTEMPTS if operation == "get" else 1
	var timeout := 30.0 if operation == "watch" else maxf(0.1, admission_timeout_seconds)
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0) * attempts
	var result := SdkDataResult.failure("GAME_CONFIG_REQUEST_FAILED", "Initial configuration deadline exceeded", 504)
	for attempt: int in attempts:
		if not _config_request_current(owner, generation, stamp): return _config_cancelled()
		var remaining := (deadline - Time.get_ticks_msec()) / 1000.0
		# The shared transport has a 100 ms minimum. Do not extend the total budget.
		if remaining < 0.1: return result
		result = await _assignment_request("game-config/" + operation, payload, "GAME_CONFIG", minf(timeout, remaining))
		if not _config_request_current(owner, generation, stamp): return _config_cancelled()
		# Reader policy needs the observed HTTP status, not the legacy default.
		if not result.ok and result.error.http_status > 0: result.status_code = result.error.http_status
		if result.ok or not result.error.retryable or attempt + 1 == attempts: return result
		var retry_at := mini(deadline, Time.get_ticks_msec() + CONFIG_RETRY_DELAY_MS * (attempt + 1))
		while Time.get_ticks_msec() < retry_at:
			if owner != _config_request_generation or generation != _context_generation or _transport_retired: return _config_cancelled()
			await get_tree().process_frame
	return result

func _config_request_current(owner: int, generation: int, stamp: String) -> bool:
	if owner != _config_request_generation or generation != _context_generation or _transport_retired or not is_inside_tree(): return false
	var binding := _world_binding_context()
	return binding != null and JSON.stringify(binding.to_wire()) == stamp

func _close_config_http() -> void:
	# Detach before resolving callbacks: they may start a replacement reader.
	_config_request_generation += 1
	var previous := _config_http
	var previous_web := _config_web_http
	_config_http = null
	_config_web_http = null
	if previous != null: previous.close()
	if is_instance_valid(previous_web):
		previous_web.close()
		previous_web.queue_free()

func _config_cancelled() -> SdkDataResult:
	return SdkDataResult.failure("GAME_CONFIG_CANCELLED", "Runtime configuration owner was retired", 409)

# Keep the four-argument override used by injected runtimes. Only an actual
# base HTTP attempt owns the observation carried by its freshly created result.
func _assignment_request(path: String, payload: Dictionary, error_prefix: String, timeout_seconds: float = -1.0) -> SdkDataResult:
	var receipt := {}
	if error_prefix == "ROOM_RUN":
		receipt["stage"] = "local_precondition"
		var binding: Variant = payload.get("runtime_binding")
		if binding is Dictionary and binding.get("runtime_epoch") is int:
			receipt["runtime_epoch"] = binding.runtime_epoch
	var result := await _perform_assignment_http(path, payload, error_prefix, timeout_seconds, receipt)
	if not receipt.is_empty(): result.set_meta(_ROOM_RUN_HTTP_META, receipt)
	return result

func _perform_assignment_http(path: String, payload: Dictionary, error_prefix: String, timeout_seconds: float, room_receipt: Dictionary) -> SdkDataResult:
	if not managed:
		return _success("local_mode", {})
	var session_id := game_session_id()
	var world_proxy := _host_proxy if session_id.begins_with("world:") else null
	var proxy_generation := _context_generation
	var config_generation := _config_request_generation
	var url: String
	var token: String
	if world_proxy != null:
		url = world_proxy.world_assignment_url(path)
		token = world_proxy.world_assignment_bearer()
	else:
		var control_plane_url := str(context.get("control_plane_url", "")).strip_edges().trim_suffix("/")
		if control_plane_url.is_empty():
			return _failure(error_prefix + "_UNAVAILABLE", "managed runtime context is incomplete")
		url = "%s/internal/v1/game-sessions/%s/%s" % [control_plane_url, session_id.uri_encode(), path]
		token = OS.get_environment("GAMEWAVE_RUNTIME_ASSIGNMENT_TOKEN").strip_edges()
	if session_id.is_empty() or token.is_empty():
		return _failure(error_prefix + "_UNAVAILABLE", "managed runtime context is incomplete")
	var request_timeout := timeout_seconds if timeout_seconds > 0 else admission_timeout_seconds
	var world_request := error_prefix in ["WORLD_CONTROL", "WORLD_VISIT", "WORLD_TRANSFER", "WORLD_CONTEXT", "ROOM_DATA"]
	if world_request:
		request_timeout = minf(WORLD_REQUEST_TIMEOUT_SECONDS, timeout_seconds) if timeout_seconds > 0 else WORLD_REQUEST_TIMEOUT_SECONDS
	var started_ms := Time.get_ticks_msec()
	var client_request_id := Crypto.new().generate_random_bytes(16).hex_encode()
	# MPS hashes a valid supplied ID before logging it. Derive the same ID so
	# an aborted request remains searchable without having response headers.
	var request_id := "trace_" + client_request_id.sha256_text().left(32)
	var diagnostics := {"request_id": request_id, "timeout_ms": int(request_timeout * 1000.0)}
	if not room_receipt.is_empty():
		room_receipt["request_id"] = request_id
		room_receipt["timeout_ms"] = diagnostics.timeout_ms
	var headers := PackedStringArray(["Content-Type: application/json", "Authorization: Bearer " + token, "X-Request-Id: " + client_request_id])
	# The activation owner's bounded confirmation is distinct from periodic Visit heartbeats.
	var activation_request := error_prefix == "WORLD_VISIT" and timeout_seconds > 0.0
	if activation_request:
		headers.append("X-Gamewave-Visit-Activation: 1")
	var activation_report := false
	if activation_request and payload.get("reports") is Array:
		for report: Variant in payload.reports:
			if report is Dictionary and str(report.get("state", "")) == "ACTIVE":
				activation_report = true
				break
	var completed: Array
	if error_prefix == "GAME_CONFIG" and not OS.has_feature("web"):
		var config_http := _config_http
		if config_http == null: return _config_cancelled()
		var response: RuntimeHTTP.Response = await config_http.request(url, headers, JSON.stringify(payload), request_timeout)
		# Intentional stop/retirement closes the dedicated config transport; return
		# cancelled before logging WORLD_RUNTIME_HTTP_FAILURE for the aborted socket.
		if config_generation != _config_request_generation or _config_http != config_http or proxy_generation != _context_generation or _transport_retired or not is_inside_tree():
			return _config_cancelled()
		diagnostics.merge(response.diagnostics())
		completed = [response.result, response.status, PackedStringArray(), response.body]
	elif error_prefix == "GAME_CONFIG":
		var config_web_http := _config_web_http
		if config_web_http == null: return _config_cancelled()
		var response: Dictionary = await config_web_http.request(HTTPClient.METHOD_POST, url, headers, JSON.stringify(payload).to_utf8_buffer(), request_timeout, client_request_id, 0)
		if config_generation != _config_request_generation or _config_web_http != config_web_http or proxy_generation != _context_generation or _transport_retired or not is_inside_tree():
			return _config_cancelled()
		if not response.has("transport_result"):
			if response.get("error") in ["REQUEST_CANCELLED", "TRANSPORT_CLOSED"]: return _config_cancelled()
			return SdkDataResult.failure("GAME_CONFIG_UNAVAILABLE", "Runtime configuration request could not start", 503)
		completed = [response.transport_result, response.status_code, response.get("headers", PackedStringArray()), response.get("body", PackedByteArray())]
	elif (world_request or error_prefix == "ROOM_RUN") and not OS.has_feature("web"):
		var transport: RuntimeHTTP
		# Admission has just completed before the initial ACTIVE report. Reuse
		# its idle socket only when it is live and targets this same authority.
		# Otherwise keep the independent World path; never replay a sent report.
		if error_prefix == "ROOM_RUN":
			if _room_run_http == null:
				_room_run_http = RuntimeHTTP.new(get_tree(), RuntimeHTTP.IDLE_LIFETIME_MS)
				if path == "runtime/room-runs/context":
					_room_run_http.adopt_idle_connection(_admission_http, url)
			transport = _room_run_http
			diagnostics["connection_pool"] = "room_run"
		elif activation_report and _admission_http != null and _admission_http.has_reusable_connection(url):
			transport = _admission_http
			diagnostics["connection_pool"] = "admission"
		else:
			if _world_http == null:
				_world_http = RuntimeHTTP.new(get_tree())
				_world_http.reuse_while_connecting = true
			transport = _world_http
			diagnostics["connection_pool"] = "world"
		var response: RuntimeHTTP.Response = await transport.request(url, headers, JSON.stringify(payload), request_timeout)
		diagnostics.merge(response.diagnostics())
		completed = [response.result, response.status, PackedStringArray(), response.body]
	else:
		var request := HTTPRequest.new()
		request.timeout = request_timeout
		if world_proxy != null or error_prefix == "APPEARANCE": request.max_redirects = 0
		if error_prefix == "APPEARANCE": request.body_size_limit = (2 * 1024 * 1024 if payload.get("appearance") == "catalog" else 128 * 1024) + 1024
		add_child(request)
		var error := request.request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(payload))
		if error != OK:
			request.queue_free()
			diagnostics["elapsed_ms"] = Time.get_ticks_msec() - started_ms
			diagnostics["request_error"] = error
			if not room_receipt.is_empty():
				room_receipt["stage"] = "request_start_failed"
				room_receipt["elapsed_ms"] = diagnostics.elapsed_ms
				room_receipt["request_error"] = error
			var failure := SdkDataResult.failure(error_prefix + "_UNAVAILABLE", "runtime API request could not start")
			failure.error.details = diagnostics
			if world_request or error_prefix in ["ROOM_RUN", "APPEARANCE"]: failure.error.retryable = error in [ERR_CANT_CONNECT, ERR_CANT_RESOLVE, ERR_CONNECTION_ERROR, ERR_TIMEOUT]
			SdkLog.event(SdkLog.Level.WARN if failure.error.retryable else SdkLog.Level.ERROR, "server", failure.error.to_wire(), "WORLD_RUNTIME_HTTP_FAILURE ")
			return failure
		completed = await request.request_completed
		request.queue_free()
	if world_proxy != null and (world_proxy != _host_proxy or proxy_generation != _context_generation or _transport_retired):
		return _assignment_http_failure(error_prefix, 409, {"data": {"reason": "RUNTIME_FENCED"}})
	diagnostics["elapsed_ms"] = Time.get_ticks_msec() - started_ms
	var transport_result := int(completed[0])
	diagnostics["transport_result"] = transport_result
	for constant: String in ClassDB.class_get_integer_constant_list("HTTPRequest"):
		if constant.begins_with("RESULT_") and ClassDB.class_get_integer_constant("HTTPRequest", constant) == transport_result:
			diagnostics["transport_result_name"] = constant
			break
	var status := int(completed[1])
	if not room_receipt.is_empty():
		room_receipt["elapsed_ms"] = diagnostics.elapsed_ms
		for field: String in ["connect_ms", "queue_ms", "phase", "connection_reused"]:
			if diagnostics.has(field): room_receipt[field] = diagnostics[field]
		room_receipt["transport_result"] = transport_result
		if diagnostics.has("transport_result_name"): room_receipt["transport_result_name"] = diagnostics.transport_result_name
		room_receipt["stage"] = "transport_failed"
		if transport_result == HTTPRequest.RESULT_SUCCESS:
			if status > 0: room_receipt["http_status"] = status
			room_receipt["stage"] = "http_rejected" if status < 200 or status >= 300 else "response_invalid"
	if activation_report:
		SdkLog.event(SdkLog.Level.INFO, "server", {
			"event": "world_visit_activation_http_timing",
			"request_id": request_id,
			"game_session_id": session_id,
			"elapsed_ms": diagnostics.elapsed_ms,
			"queue_ms": diagnostics.get("queue_ms", -1),
			"connect_ms": diagnostics.get("connect_ms", -1),
			"connection_reused": diagnostics.get("connection_reused", false),
			"connection_pool": diagnostics.get("connection_pool", "other"),
			"transport_result": transport_result,
			"http_status": status,
		}, "WORLD_VISIT_ACTIVATION_HTTP_TIMING ")
	if transport_result != HTTPRequest.RESULT_SUCCESS:
		var failure := SdkDataResult.failure(error_prefix + "_REQUEST_FAILED", "runtime API transport failed: " + str(diagnostics.get("transport_result_name", transport_result)))
		failure.error.details = diagnostics
		var replacement_poll_timeout := error_prefix == "CLIENT_REPLACEMENT" and transport_result == HTTPRequest.RESULT_TIMEOUT
		if world_request or error_prefix in ["GAME_CONFIG", "ROOM_RUN", "APPEARANCE"] or replacement_poll_timeout:
			failure.error.retryable = _world_transport_retryable(transport_result)
		if not replacement_poll_timeout:
			SdkLog.event(SdkLog.Level.WARN if failure.error.retryable else SdkLog.Level.ERROR, "server", failure.error.to_wire(), "WORLD_RUNTIME_HTTP_FAILURE ")
		return failure
	var json := JSON.new()
	var body: Variant = null
	if json.parse((completed[3] as PackedByteArray).get_string_from_utf8()) == OK:
		body = json.data
	if status < 200 or status >= 300:
		# Only completed HTTP responses carry authoritative rejection metadata.
		var failure := _assignment_http_failure(error_prefix, status, body)
		failure.error.details = diagnostics
		var replacement_poll_unavailable := error_prefix == "CLIENT_REPLACEMENT" and world_proxy != null and status == 503 and failure.error.reason in ["DEPENDENCY_UNAVAILABLE", "LOCAL_BUSY"]
		if world_request or error_prefix in ["GAME_CONFIG", "ROOM_RUN", "APPEARANCE"] or replacement_poll_unavailable:
			failure.error.retryable = status in [429, 500, 502, 503, 504] and failure.error.reason not in ["FENCED", "RUNTIME_FENCED"]
		if not replacement_poll_unavailable:
			SdkLog.event(SdkLog.Level.WARN if failure.error.retryable else SdkLog.Level.ERROR, "server", failure.error.to_wire(), "WORLD_RUNTIME_HTTP_FAILURE ")
		return failure
	if not body is Dictionary:
		return _failure(error_prefix + "_RESPONSE_INVALID", "runtime API response is not an object")
	var data: Variant = (body as Dictionary).get("data", {})
	if not (data is Dictionary):
		return _failure(error_prefix + "_RESPONSE_INVALID", "runtime API data is not an object")
	if not room_receipt.is_empty(): room_receipt["stage"] = "response_received"
	return _success(path, data)

static func _world_transport_retryable(result: int) -> bool:
	return result in [HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CONNECTION_ERROR, HTTPRequest.RESULT_NO_RESPONSE, HTTPRequest.RESULT_TIMEOUT]

func _assignment_http_failure(error_prefix: String, status: int, body: Variant) -> SdkDataResult:
	var reason := ""
	if status != 0 and body is Dictionary:
		for key: String in ["data", "context"]:
			var details: Variant = body.get(key)
			if details is Dictionary and details.get("reason") is String:
				reason = details.reason
				break
	if error_prefix == "GAME_CONFIG" and status == 404 and reason == "GAME_CONFIG_DISABLED":
		# An authenticated release with no declaration is an optional capability.
		var disabled := SdkDataResult.failure("GAME_CONFIG_DISABLED", "This release declares no parameters", status)
		disabled.error.http_status = status
		disabled.error.reason = reason
		return disabled
	var failure := SdkDataResult.failure(error_prefix + "_REQUEST_FAILED", "runtime API returned HTTP %d" % status)
	failure.error.http_status = status
	failure.error.reason = reason
	return failure

func finish(reason: String, result_payload: Dictionary = {}) -> SdkDataResult:
	if _match_close != null: return await _match_close.finish(result_payload, reason)
	if finished:
		return _success("already_finished", {})
	if not managed:
		if _match_lifecycle != null and _match_lifecycle.snapshot().persistence_requested:
			var local_generation := _context_generation
			var summary := await _close_persistence()
			if local_generation != _context_generation or _transport_retired: return _failure("CONNECTION_CANCELLED", "Local save belongs to a retired runtime")
			return _success("local_mode", {"storage_save": summary.to_wire()})
		return _success("local_mode", {})
	var generation := _context_generation
	if _finish_pending:
		while _finish_pending and generation == _context_generation:
			await get_tree().process_frame
		return _finish_result.copy() if generation == _context_generation else _failure("CONNECTION_CANCELLED", "Runtime context changed during finalization")
	_finish_pending = true
	if game_config != null: game_config.stop()
	var completed := await _finish_with_storage(reason, result_payload)
	if generation != _context_generation:
		return _failure("CONNECTION_CANCELLED", "Late finalization cannot replace the current runtime result")
	_finish_result = completed
	_finish_pending = false
	if _finish_result.ok:
		_match_wait.retire()
	return _finish_result.copy()

func _close_persistence() -> PersistenceSummary:
	var storage_summary := PersistenceSummary.new()
	var save_deadline := Time.get_ticks_msec() + 20000
	for service: Node in [storage, leaderboards]:
		if service == null: continue
		var closed: SdkDataResult = await service.close(maxi(0, save_deadline - Time.get_ticks_msec()))
		if not closed.ok:
			storage_summary.valid = false
			continue
		storage_summary.include(closed.data, "leaderboard" if service == leaderboards else "storage")
	if _match_lifecycle != null:
		var game_save := _match_lifecycle.save_result()
		if game_save != null and not game_save.ok:
			var category := "unknown" if game_save.error.code == "OUTCOME_UNKNOWN" else "failed"
			var item := {"resource": "game", "error": game_save.error.to_wire()}
			if category == "unknown":
				storage_summary.unknown.append(item)
				storage_summary.unknown_count += 1
			else:
				storage_summary.failed.append(item)
				storage_summary.failed_count += 1
	return storage_summary

func _finish_with_storage(reason: String, result_payload: Dictionary) -> SdkDataResult:
	reason = reason.strip_edges()
	var generation := _context_generation
	var save_generation := _world_shared_save_generation
	var reported: bool = reason == "world_drained" and _idle_storage_close != null and _world_control != null and _world_control.final_save_acknowledged(str(result_payload.get("drain_operation_id", "")))
	var storage_summary := _idle_storage_close if reported else await _close_persistence()
	if generation != _context_generation or (reason == "world_drained" and save_generation != _world_shared_save_generation):
		return _failure("CONNECTION_CANCELLED", "Finalization outlived its runtime context")
	if not storage_summary.valid:
		return _failure("WORLD_PERSISTENCE_UNCONFIRMED", "Persistence summary could not be verified")
	if reason == "world_drained" and _transport_retired:
		return _failure("RUNTIME_TRANSPORT_RETIRED", "Retired World cannot publish a drain result")
	if reason == "world_drained" and not reported and storage_summary.status != "confirmed":
		return _failure("WORLD_PERSISTENCE_UNCONFIRMED", "World drain cannot publish an unconfirmed save")
	var validation := _validate_managed_context("result_file")
	if not validation.ok:
		return validation
	var decoded_context := _read_game_context()
	if not decoded_context.ok:
		return decoded_context
	var game_context := decoded_context.data
	var document := {
		"schema_version": 1,
		"management_mode": "host-managed",
		"game_session_id": context.game_session_id,
		"runtime_id": context.runtime_id,
		"runtime_epoch": int(context.get("runtime_epoch", 0)),
		"assignment_digest": context.assignment_digest,
		"roster_digest": str(game_context.get("roster_digest", "")),
		"result_id": "%s-%d-%d" % [context.runtime_id, Time.get_unix_time_from_system(), Time.get_ticks_msec()],
		"end_reason": reason.strip_edges() if not reason.strip_edges().is_empty() else "completed",
		"result_payload": result_payload.duplicate(true),
		"storage_save": storage_summary.to_wire(),
	}
	if _match_lifecycle != null and document.result_payload.get("details") is Dictionary:
		document.result_payload.details["storage_save"] = storage_summary.to_wire()
		document.result_payload.details["persistence_requested"] = _match_lifecycle.snapshot().persistence_requested
	if reason == "world_drained" and _world_session != null:
		var allowed: SdkDataResult = _world_session._validate_drain_publication(str(result_payload.get("drain_operation_id", "")))
		if not allowed.ok: return allowed
	var write_error := _write_json_atomic(str(context.result_file), document, _MAX_RESULT_BYTES)
	if not write_error.ok:
		return write_error
	finished = true
	return _success("finished", document)

func finish_match(result_payload: Dictionary = {}, reason: String = "completed") -> SdkDataResult:
	if _match_close != null:
		var kind := "abort" if reason == "local_admission_timeout" else "result"
		return await _match_close.finish(result_payload, reason, kind)
	var was_finished := finished
	var generation := _context_generation
	var result := await finish(reason, result_payload)
	if generation != _context_generation:
		return _failure("CONNECTION_CANCELLED", "Finalization belongs to a replaced runtime context")
	if not result.ok or not managed or was_finished:
		if not result.ok:
			if exit_on_finish:
				_match_wait.retire()
				retire_transport()
			_fail_runtime(result)
			if exit_on_finish:
				# Apply the same terminal failure path to game-owned and timeout finishes.
				get_tree().quit(1)
		return result
	var current_peer := multiplayer.multiplayer_peer
	if game_session_id().begins_with("world:"):
		if _world_finishing_emitted:
			return result
		_world_finishing_emitted = true
		# Persistence and the result file are committed. Retire the gameplay owner
		# synchronously before peer closure or SceneTree teardown can look abnormal.
		finishing.emit(result.data.duplicate(true))
		if generation != _context_generation:
			return _failure("CONNECTION_CANCELLED", "Finishing observer replaced the runtime context")
		if multiplayer.multiplayer_peer != current_peer and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
			return _failure("CONNECTION_CANCELLED", "Finishing observer installed a replacement peer")
	if current_peer != null and multiplayer.multiplayer_peer == current_peer:
		current_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if not exit_on_finish:
		return result
	var shutdown_peer := multiplayer.multiplayer_peer
	if shutdown_delay_seconds > 0.0:
		await get_tree().create_timer(shutdown_delay_seconds).timeout
	if generation != _context_generation or multiplayer.multiplayer_peer != shutdown_peer:
		return _failure("CONNECTION_CANCELLED", "Shutdown outlived its runtime or peer ownership")
	get_tree().quit(0)
	return result

func _parse_args(args: PackedStringArray) -> Dictionary:
	var parsed := {}
	for raw_arg in args:
		var arg := str(raw_arg)
		if not arg.begins_with("--") or not arg.contains("="):
			continue
		var separator := arg.find("=")
		var key := arg.substr(2, separator - 2).replace("-", "_")
		var value := arg.substr(separator + 1)
		if key in [
			"game_session_id", "runtime_id", "runtime_epoch", "assignment_ref", "port", "transport",
			"assignment_digest", "bootstrap_ready_file", "runtime_ready_ack_file", "result_file", "control_plane_url",
			"gamewave_cli_path", "game_context_file", "transport_listeners_json", "server_signaling_capability_file", "gameplay_ready_file"
		]:
			# Runtime Host treats runtime_epoch as a JSON number when binding the
			# bootstrap document to the claimed assignment. Keep malformed values
			# unchanged so the host rejects them instead of accepting int("bad") == 0.
			parsed[key] = int(value) if key == "runtime_epoch" and value.is_valid_int() else value
	return parsed

# Only configuration and listener readiness publish a binding for gameplay.
# Keep ordinary control-plane reads independent of event admission.
func _load_assignment_context() -> SdkDataResult:
	_biz_event_binding = null
	var decoded := _read_game_context()
	if decoded.ok:
		var binding := _binding_from_context(decoded.data)
		if binding != null and binding.is_complete() and binding.release_id.to_utf8_buffer().size() <= 128:
			_biz_event_binding = binding
	return decoded

func _read_game_context() -> SdkDataResult:
	var path := str(context.get("game_context_file", "")).strip_edges()
	if path.is_empty():
		return SdkDataResult.success()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("GAME_CONTEXT_OPEN_FAILED", error_string(FileAccess.get_open_error()))
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		return _failure("GAME_CONTEXT_INVALID", "game context must be a JSON object")
	if not PlayerIdentity.valid_protocol(parsed):
		return _failure("GAME_CONTEXT_INVALID", "Unsupported game player identity protocol")
	if not parsed.get("frozen_roster", []) is Array:
		return _failure("GAME_CONTEXT_INVALID", "Frozen roster must be an array")
	for member: Variant in parsed.get("frozen_roster", []):
		var identity := PlayerIdentity.decode(member, parsed.has("player_identity_protocol"))
		if identity == null or (identity.mode == "opaque" and not parsed.has("player_identity_protocol")):
			return _failure("GAME_CONTEXT_INVALID", "Frozen roster game identity is invalid")
	return SdkDataResult.success(parsed)

func _load_expected_roster(game_context: Dictionary) -> void:
	_expected_players.clear()
	_clear_joined_players()
	_all_players_joined_emitted = false
	var roster: Variant = game_context.get("frozen_roster", [])
	if not roster is Array:
		return
	for member in roster:
		if member is Dictionary:
			_expected_players.append(PlatformPlayerScript.from_wire(member))

func _build_roster_status() -> RosterStatus:
	var status := RosterStatusScript.new()
	status.expected_players = _expected_players.duplicate()
	status.expected_count = _expected_players.size()
	if not managed and status.expected_count == 0:
		status.expected_count = LOCAL_EXPECTED_PLAYERS
	for player in _joined_players.values():
		if player is PlatformPlayer:
			status.joined_players.append(player)
	status.joined_count = status.joined_players.size()
	for expected in status.expected_players:
		var found := false
		for joined in status.joined_players:
			if expected.user_id == joined.user_id and expected.client_instance_id == joined.client_instance_id:
				found = true
				break
		if not found:
			status.missing_players.append(expected)
	status.all_arrived = status.expected_count > 0 and (
		status.missing_players.is_empty() if managed else status.joined_count >= status.expected_count
	)
	return status

func _publish_roster_status() -> RosterStatus:
	var status := _build_roster_status()
	_match_wait.observe(status.joined_count, status.all_arrived, Time.get_ticks_msec())
	# Capture the owned barrier before observers can mutate their view. Their
	# synchronous close decisions must run before a new Match start is published.
	if _match_lifecycle != null: _match_lifecycle.observe(status, false)
	roster_changed.emit(status)
	if _transport_retired or _match_admission_closed:
		return status
	if _match_lifecycle != null: _match_lifecycle._try_start()
	if _transport_retired or _match_admission_closed: return status
	if not status.all_arrived:
		_all_players_joined_emitted = false
	elif not _all_players_joined_emitted:
		_all_players_joined_emitted = true
		all_players_joined.emit(status)
	return status

func _has_runtime_context(values: Dictionary) -> bool:
	for key in REQUIRED_IDENTITY:
		if not str(values.get(key, "")).is_empty():
			return true
	return not str(values.get("bootstrap_ready_file", "")).is_empty() or not str(values.get("result_file", "")).is_empty()

func _validate_managed_context(required_value: String) -> SdkDataResult:
	for key in REQUIRED_IDENTITY:
		if str(context.get(key, "")).is_empty():
			return _failure("RUNTIME_CONTEXT_INCOMPLETE", "missing runtime argument: --%s" % key.replace("_", "-"))
	if str(context.get(required_value, "")).is_empty():
		return _failure("RUNTIME_CONTEXT_INCOMPLETE", "missing runtime argument: --%s" % required_value.replace("_", "-"))
	return SdkDataResult.success()


func _parse_ticket(ticket_value: Variant) -> AdmissionCredential:
	var parsed: Variant = JSON.parse_string(ticket_value) if ticket_value is String else ticket_value
	return AdmissionCredential.from_wire(parsed)

func _response_message(body: Variant, fallback: String) -> String:
	if body is Dictionary:
		var error: Variant = (body as Dictionary).get("error", {})
		if error is Dictionary and not str((error as Dictionary).get("message", "")).is_empty():
			return str((error as Dictionary).message)
		if not str((body as Dictionary).get("message", "")).is_empty():
			return str((body as Dictionary).message)
	return fallback

func _write_json_atomic(path: String, document: Dictionary, max_bytes: int = 0) -> SdkDataResult:
	var text := JSON.stringify(document)
	if max_bytes > 0 and text.to_utf8_buffer().size() > max_bytes:
		return _failure("RUNTIME_RESULT_TOO_LARGE", "Runtime result exceeds the host byte limit")
	var directory := path.get_base_dir()
	if not directory.is_empty():
		var mkdir_error := DirAccess.make_dir_recursive_absolute(directory)
		if mkdir_error != OK:
			return _failure("RUNTIME_FILE_DIRECTORY_FAILED", error_string(mkdir_error))
	var temporary := "%s.tmp.%d.%d" % [path, OS.get_process_id(), Time.get_ticks_msec()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return _failure("RUNTIME_FILE_OPEN_FAILED", error_string(FileAccess.get_open_error()))
	file.store_string(text)
	file.flush()
	file.close()
	# On the managed Linux host, same-directory rename replaces the old file
	# atomically. Do not delete the last committed marker before that step.
	var rename_error := _rename_runtime_file(temporary, path)
	if rename_error != OK:
		_remove_runtime_file(temporary)
		return _failure("RUNTIME_FILE_COMMIT_FAILED", error_string(rename_error))
	return SdkDataResult.success()

func _rename_runtime_file(source: String, destination: String) -> Error:
	return DirAccess.rename_absolute(source, destination)

func _remove_runtime_file(path: String) -> Error:
	return DirAccess.remove_absolute(path)

func _success(status: String, data: Dictionary) -> SdkDataResult:
	var result := SdkDataResult.success(data)
	result.status = status
	return result

func _failure(code: String, message: String) -> SdkDataResult:
	SdkLog.error("server", "Platform.runtime_server %s: %s" % [code, message])
	return SdkDataResult.failure(code, message)

func _fail_startup(result: SdkDataResult) -> void:
	_fail_runtime(result)
	get_tree().quit(1)

func _fail_runtime(result: SdkDataResult) -> void:
	var error: SdkError = result.error
	SdkLog.error("server", "Platform.runtime_server startup/finish failed code=%s message=%s" % [
		str(error.code),
		str(error.message),
	])

func _exit_tree() -> void:
	retire_transport()
	if _world_http != null: _world_http.close()


## Optional whole-game lifecycle, enabled by SessionServer's match game adapter.
func configure_match() -> SdkResult:
	if _match_lifecycle != null: return SdkResult.new()
	var decoded := _read_game_context() if managed else _local_match_context()
	if not decoded.ok: return decoded
	if not managed:
		_load_expected_roster(decoded.data)
		_arm_match_wait(decoded.data)
	var lifecycle := PlatformRuntimeMatch.new()
	var configured := lifecycle.configure(self, decoded.data)
	if not configured.ok: return configured
	_match_lifecycle = lifecycle
	lifecycle.changed.connect(match_changed.emit)
	lifecycle.started.connect(match_started.emit)
	lifecycle.finished.connect(match_finished.emit)
	return SdkResult.new()

func match_account_id(participant_id: String) -> String:
	return _match_lifecycle.account_id(participant_id) if _match_lifecycle != null and not _transport_retired else ""

func bind_match_save(callback: Callable) -> SdkResult:
	return _match_lifecycle.bind_save(callback) if _match_lifecycle != null else SdkResult.new(409, SdkError.new("MATCH_UNAVAILABLE", "Runtime has no Match"))

func current_match() -> MatchInfo:
	return _match_lifecycle.snapshot() if _match_lifecycle != null else null

func match_initialized() -> void:
	if _match_lifecycle == null or _transport_retired or _match_admission_closed: return
	_match_lifecycle.initialized(false)
	if not _transport_retired and not _match_admission_closed: _match_lifecycle._try_start()

func complete_match(outcome: MatchOutcome) -> SdkDataResult:
	if _match_lifecycle == null: return _failure("MATCH_UNAVAILABLE", "Runtime has no match lifecycle")
	return await _match_lifecycle.finish_match(outcome)



func _local_match_context() -> SdkDataResult:
	if not OS.is_debug_build() or "--local-direct" not in OS.get_cmdline_user_args():
		return _failure("MANAGED_RUNTIME_REQUIRED", "Local match requires explicit debug fixture mode")
	var count := 2
	var session_id := "local-session"
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--expected-players="):
			var value := argument.trim_prefix("--expected-players=")
			if not value.is_valid_int(): return _failure("LOCAL_MATCH_CONFIG_INVALID", "Expected player count must be an integer")
			count = int(value)
		if argument.begins_with("--session-id="): session_id = argument.trim_prefix("--session-id=")
	if count < 1 or count > 64 or session_id.is_empty(): return _failure("LOCAL_MATCH_CONFIG_INVALID", "Local match assignment is invalid")
	var binding := {"game_session_id": session_id, "runtime_id": "local-" + Crypto.new().generate_random_bytes(8).hex_encode(), "runtime_epoch": 1}
	for field: String in RuntimeBinding.STRING_FIELDS:
		if not binding.has(field): binding[field] = "local-fixture"
	var roster: Array = []
	for index in range(count): roster.append({"user_id": "fixture-%d" % index, "client_instance_id": "fixture-%d" % index, "display_name": "Player %d" % (index + 1), "participant_id": "participant-%d" % index})
	return SdkDataResult.success({"runtime_kind": "match", "management_mode": "local-fixture", "runtime_binding": binding, "frozen_roster": roster})

## Internal room coordinator uses the current assignment. Returns [code]ROOM_RUN_UNSUPPORTED[/code] without a current managed World.
func room_run_request(action: String, payload: Dictionary) -> SdkDataResult:
	var binding := _world_binding_context()
	if not managed or binding == null or not binding.is_complete() or is_transport_retired():
		var failure := _failure("ROOM_RUN_UNSUPPORTED", "Dedicated runs require a current managed World")
		failure.set_meta(_ROOM_RUN_HTTP_META, {"stage": "local_precondition"})
		return failure
	var request := payload.duplicate(true)
	request["runtime_binding"] = binding.to_wire()
	var result := await _assignment_request("runtime/room-runs" + ("/" + action if not action.is_empty() else ""), request, "ROOM_RUN", 15.0 if action in ["context", "ready"] else 5.0)
	if result.ok:
		var document := _read_game_context()
		if not document.ok: return document
		if document.data.has("player_identity_protocol") and RoomRunAssignment.decode(result.data, true) == null:
			return SdkDataResult.failure("ROOM_RUN_CONTEXT_INVALID", "Room player identity metadata is required", 502)
	return result

# A custom runtime may return its own result, including arbitrary Object metadata.
# Only native HTTP fields with recognized types and values reach the SDK log.
static func _room_run_http_fields(result: SdkDataResult) -> Dictionary:
	var raw: Variant = result.get_meta(_ROOM_RUN_HTTP_META, {})
	if not raw is Dictionary or not raw.get("stage") is String or raw.stage not in ["local_precondition", "request_start_failed",
			"transport_failed", "http_rejected", "response_invalid", "response_received"]:
		return {"stage": "unobserved"}
	var fields := {"stage": raw.stage}
	var request_id: Variant = raw.get("request_id")
	if request_id is String and request_id.length() == 38 and request_id.begins_with("trace_"):
		var digest: String = request_id.substr(6)
		if digest[0] in "0123456789abcdef" and digest.is_valid_hex_number() and digest == digest.to_lower():
			fields["request_id"] = request_id
	for key: String in ["runtime_epoch", "elapsed_ms", "timeout_ms", "request_error", "connect_ms", "queue_ms"]:
		var value: Variant = raw.get(key)
		if value is int and value >= 0: fields[key] = value
	if raw.get("connection_reused") is bool: fields["connection_reused"] = raw.connection_reused
	if raw.get("phase") is String and raw.phase in ["queue", "connect", "request", "response", "body"]: fields["phase"] = raw.phase
	var name: Variant = raw.get("transport_result_name")
	var value: Variant = raw.get("transport_result")
	if value is int and name is String and name.begins_with("RESULT_") and name.length() <= 48 \
			and ClassDB.class_has_integer_constant("HTTPRequest", name) and ClassDB.class_get_integer_constant("HTTPRequest", name) == value:
		fields["transport_result"] = value
		fields["transport_result_name"] = name
	var status: Variant = raw.get("http_status")
	if status is int and status >= 100 and status <= 599: fields["http_status"] = status
	return fields

func _world_admission_rejection(generation: int, user: String, client: String, visit: String) -> SdkDataResult:
	var receipt: ClientReplacement = _client_replacements.get(user)
	var replaced := receipt != null and (receipt.old_visit_id == visit if receipt.retire_only else receipt.old_client_instance_id == client)
	if not replaced and not _retired_world_visits.is_empty():
		replaced = generation <= _retired_world_visits.get("visit:" + visit, 0) \
			or generation <= _retired_world_visits.get(JSON.stringify([user, client]), 0)
	if replaced:
		return SdkDataResult.failure("CLIENT_REPLACED", "Client ownership was replaced", 409)
	if generation <= _retired_through_generation:
		# Eviction cannot prove which user was replaced. Permit a fresh retry.
		var uncertain := SdkDataResult.failure("ADMISSION_UNAVAILABLE", "Admission overlapped expired retirement history", 503)
		uncertain.error.retryable = true
		return uncertain
	return null

func _remember_world_retirement(receipt: ClientReplacement) -> void:
	if _pending_join_peers.is_empty(): return
	var key := "visit:" + receipt.old_visit_id if receipt.retire_only else JSON.stringify([receipt.user_id, receipt.old_client_instance_id])
	# Refresh in insertion order. If an override stalls across an entire
	# history window, fail closed only for requests that predate eviction.
	_retired_world_visits.erase(key)
	if _retired_world_visits.size() >= WorldVisits.MAX_CLOSED:
		var oldest: String = _retired_world_visits.keys()[0]
		_retired_through_generation = maxi(_retired_through_generation, _retired_world_visits[oldest])
		_retired_world_visits.erase(oldest)
	_retired_world_visits[key] = _admission_generation

func _prune_world_retirements() -> void:
	if _retired_world_visits.is_empty() and _retired_through_generation == 0: return
	var first := _admission_generation + 1
	for generation: int in _pending_join_peers.values():
		first = mini(first, generation)
	if first > _retired_through_generation: _retired_through_generation = 0
	for key: String in _retired_world_visits.keys():
		if _retired_world_visits[key] < first: _retired_world_visits.erase(key)

## Server-owned fencing also removes uncooperative clients. A new admission is
## allowed only after removal; World readiness additionally waits for CLOSED.
func _poll_client_replacements() -> void:
	var binding := _world_binding_context()
	if binding == null or not binding.is_complete(): return
	_replacement_busy = true
	var generation := _context_generation
	_replacement_busy_generation = generation
	var completed := _replacement_completed.duplicate()
	var payload := binding.to_wire()
	payload.completed = completed
	payload.game_client_protocol = "game-client-owner-v1"
	var result := await _assignment_request("runtime/client-replacements", payload, "CLIENT_REPLACEMENT", CLIENT_REPLACEMENT_REQUEST_TIMEOUT_SECONDS)
	if _replacement_busy_generation == generation:
		_replacement_busy = false
	if generation != _context_generation or _transport_retired:
		return
	if _client_replacement_poll_timed_out(result):
		_replacement_poll_timeouts += 1
		_replacement_poll_delay_seconds = minf(CLIENT_REPLACEMENT_MAX_BACKOFF_SECONDS, maxf(CLIENT_REPLACEMENT_POLL_INTERVAL_SECONDS, _replacement_poll_delay_seconds * 2.0))
		SdkLog.event(SdkLog.Level.DEBUG, "server", {
			"event": "client_replacement_poll_timeout",
			"timeout_count": _replacement_poll_timeouts,
			"next_poll_delay_seconds": _replacement_interval(),
		}, "CLIENT_REPLACEMENT_POLL_TIMEOUT ")
	elif result.ok:
		_replacement_poll_timeouts = 0
		_replacement_poll_delay_seconds = CLIENT_REPLACEMENT_POLL_INTERVAL_SECONDS
	if not result.ok: return
	for id: String in completed: _replacement_completed.erase(id)
	if not result.data.get("replacements") is Array: return
	var roster_updated := false
	var document := _read_game_context()
	if not document.ok: return
	var world := game_session_id().begins_with("world:")
	var receipts: Array[ClientReplacement] = []
	for raw: Variant in result.data.replacements:
		var receipt := ClientReplacement.from_wire(raw, document.data.has("player_identity_protocol"))
		if receipt == null or (world and receipt.retire_only and receipt.old_visit_id.is_empty()):
			if not world: continue
			_replacement_settled = false
			return
		receipts.append(receipt)
	# Only a complete World snapshot supersedes the previous one. Match
	# replacements still guard the frozen roster after acknowledgement.
	if world:
		_client_replacements.clear()
		_prune_world_retirements()
		for replacement: ClientReplacement in receipts:
			_remember_world_retirement(replacement)
			if world_visit_state(replacement.old_visit_id) in ["CLOSED", "EXPIRED"]: continue
			_client_replacements[replacement.user_id] = replacement
	_replacement_settled = true
	for replacement: ClientReplacement in receipts:
		if generation != _context_generation or _transport_retired: return
		if replacement.status == "pending": _replacement_settled = false
		if not world: _client_replacements[replacement.user_id] = replacement
		if _world_session != null:
			for peer_id: int in _world_session.peers_for_client(replacement.user_id, replacement.old_client_instance_id, replacement.old_visit_id if replacement.retire_only else ""):
				remove_player(peer_id, "CLIENT_REPLACED", "Continued in another client")
		else:
			for player: PlatformPlayer in joined_players():
				if player.user_id == replacement.user_id and (replacement.retire_only or player.client_instance_id != replacement.client_instance_id): remove_player(player.peer_id, "CLIENT_REPLACED", "Continued in another client")
		if not world and _pending_join_peers.is_empty():
			if replacement.retire_only:
				for index in range(_expected_players.size() - 1, -1, -1):
					if _expected_players[index].user_id == replacement.user_id:
						_expected_players.remove_at(index)
						roster_updated = true
			for expected: PlatformPlayer in _expected_players:
				if expected.user_id == replacement.user_id and expected.client_instance_id != replacement.client_instance_id:
					expected.client_instance_id = replacement.client_instance_id
					roster_updated = true
			if replacement.status == "pending" and not _replacement_completed.has(replacement.id): _replacement_completed.append(replacement.id)
	if roster_updated: _publish_roster_status()

func _client_replacement_poll_timed_out(result: SdkDataResult) -> bool:
	if result == null or result.ok or result.error == null: return false
	if int(result.error.details.get("transport_result", -1)) == HTTPRequest.RESULT_TIMEOUT:
		return true
	return result.error.http_status == 503 and result.error.reason in ["DEPENDENCY_UNAVAILABLE", "LOCAL_BUSY"]

## Assignment-scoped World content descriptor. No credentials escape this layer.
func world_runtime_context() -> SdkDataResult:
	var binding := _world_binding_context()
	if not managed or binding == null or not binding.is_complete() or is_transport_retired():
		return _failure("WORLD_CONTEXT_UNAVAILABLE", "A current managed World is required")
	var result: SdkDataResult
	for attempt in range(3):
		result = await _assignment_request("runtime/world-context", {"runtime_binding": binding.to_wire()}, "WORLD_CONTEXT", WORLD_REQUEST_TIMEOUT_SECONDS)
		if is_transport_retired() or result.ok or (result.error == null or not result.error.retryable): break
		await get_tree().create_timer(0.1 * (attempt + 1)).timeout
	var current := _world_binding_context()
	if is_transport_retired() or current == null or current.to_wire() != binding.to_wire():
		return _failure("WORLD_CONTEXT_RETIRED", "Assignment changed during context lookup")
	return result

# Internal assignment-owned settings exchange; game code uses SessionServer.
func room_data_read() -> SdkDataResult:
	return await _room_data_request("runtime/room-data", {})

func room_data_confirm(revision: int, data: Dictionary) -> SdkDataResult:
	return await _room_data_request("runtime/room-data/confirm", {"expected_revision": revision, "data": data.duplicate(true)})

func _room_data_request(path: String, payload: Dictionary) -> SdkDataResult:
	var generation := _context_generation
	var binding := _world_binding_context()
	if not managed or binding == null or not binding.is_complete() or is_transport_retired():
		return _failure("GAME_ROOM_DATA_UNAVAILABLE", "A current managed World is required")
	var binding_wire := binding.to_wire()
	payload = payload.duplicate(true)
	payload["runtime_binding"] = binding_wire
	var result: SdkDataResult
	for attempt: int in range(_ROOM_DATA_MAX_ATTEMPTS):
		result = await _assignment_request(path, payload.duplicate(true), "ROOM_DATA", WORLD_REQUEST_TIMEOUT_SECONDS)
		var current := _world_binding_context()
		if is_transport_retired() or _context_generation != generation or current == null or current.to_wire() != binding_wire:
			return _failure("WORLD_CONTEXT_RETIRED", "Assignment changed during room configuration")
		if result.ok or result.error == null or not result.error.retryable or attempt + 1 >= _ROOM_DATA_MAX_ATTEMPTS:
			break
		if not is_inside_tree():
			return _failure("WORLD_CONTEXT_RETIRED", "Assignment changed during room configuration")
		var delay_seconds: float = _ROOM_DATA_BACKOFF_SECONDS[mini(attempt, _ROOM_DATA_BACKOFF_SECONDS.size() - 1)]
		await get_tree().create_timer(delay_seconds).timeout
		current = _world_binding_context()
		if not is_inside_tree() or is_transport_retired() or _context_generation != generation or current == null or current.to_wire() != binding_wire:
			return _failure("WORLD_CONTEXT_RETIRED", "Assignment changed during room configuration")
	return result

## Internal commerce transport. It always uses the verified managed roster.
func _commerce_polling_closed(reference: String) -> bool:
	return _world_visits != null and _world_visits._close_started(reference)

func _commerce_admission(account: String, preferred_peer: int) -> Dictionary:
	if not managed or _transport_retired: return {}
	var peer := preferred_peer
	if peer <= 1:
		var peers: Array = _account_peers.get(account, [])
		if peers.size() != 1: return {}
		peer = int(peers[0])
	var player: PlatformPlayer = _joined_players.get(peer)
	if player == null or player.user_id != account or player._commerce_session_id.is_empty() or _world_frozen_peers.has(peer):
		return {}
	var game_context := _read_game_context()
	if not game_context.ok: return {}
	var binding := RuntimeBinding.from_wire(game_context.data.get("runtime_binding"))
	if binding == null or not binding.is_complete(): return {}
	player._commerce_active = true
	return {"admission_ref": player._commerce_session_id, "connection_epoch": player._commerce_connection_epoch,
		"runtime_binding": binding.to_wire(), "game_version": str(context.get("game_version", "1.0"))}

func _commerce_request(operation: String, payload: Dictionary, commerce_context: String) -> Dictionary:
	if not managed or _transport_retired or not is_inside_tree():
		return {"code": -5, "error": "PERMISSION_DENIED"}
	# Persisted JSON reads represent integral quantities as floats. Canonical JSON
	# keeps their original values while restoring integer wire forms for MPS.
	var encoded := _CommerceJson.encode(payload, 16384)
	if not encoded.ok: return {"code": -4, "error": "INVALID_INPUT"}
	var base_url := str(context.get("control_plane_url", "")).trim_suffix("/")
	var credential := OS.get_environment("GAMEWAVE_RUNTIME_ASSIGNMENT_TOKEN").strip_edges()
	var url := base_url + "/v1/commerce/" + operation
	if _host_proxy != null:
		url = _host_proxy.world_assignment_url("commerce/" + operation)
		credential = _host_proxy.world_assignment_bearer()
	elif base_url.is_empty():
		return {"code": -6, "error": "NOT_SUPPORTED"}
	if credential.is_empty(): return {"code": -5, "error": "PERMISSION_DENIED"}
	var headers := PackedStringArray(["Content-Type: application/json", "Authorization: Bearer " + credential])
	if not commerce_context.is_empty():
		headers.append("X-GW-Commerce-Context: " + commerce_context)
	var request := HTTPRequest.new()
	request.max_redirects = 0
	request.timeout = 12.0
	request.body_size_limit = 256 * 1024
	add_child(request)
	if request.request(url, headers, HTTPClient.METHOD_POST, encoded.data.text) != OK:
		request.queue_free()
		return {"code": -1, "error": "NETWORK_ERROR"}
	var completed: Array = await request.request_completed
	request.queue_free()
	if completed[0] == HTTPRequest.RESULT_TIMEOUT:
		return {"code": -2, "error": "TIMEOUT"}
	if completed[0] != HTTPRequest.RESULT_SUCCESS:
		return {"code": -1, "error": "NETWORK_ERROR"}
	var bytes: PackedByteArray = completed[3]
	var reply: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	if not reply is Dictionary or not reply.get("code") is float and not reply.get("code") is int:
		return {"code": -7, "error": "PARSE_ERROR"}
	var status: int = completed[1]
	if status >= 200 and status < 300 and int(reply.code) == 0 and reply.get("data") is Dictionary:
		reply.code = 0
		return reply
	if _host_proxy != null and status == 503 and reply.get("data") is Dictionary \
			and str(reply.data.get("error_code", "")) in ["DEPENDENCY_UNAVAILABLE", "LOCAL_BUSY"]:
		return {"code": -1, "error": "NETWORK_ERROR", "_commerce_http_status": status, "_commerce_trace": reply.get("trace_id")}
	reply["_commerce_http_status"] = status
	reply.code = -5 if status == 403 else -3
	reply.error = "PERMISSION_DENIED" if status == 403 else "HTTP_ERROR"
	return reply

func _commerce_depart(reference: String, epoch: int) -> void:
	var game_context := _read_game_context()
	if not game_context.ok or not is_inside_tree(): return
	var binding := RuntimeBinding.from_wire(game_context.data.get("runtime_binding"))
	if binding == null or not binding.is_complete(): return
	var request := {"runtime_binding": binding.to_wire(), "admission_ref": reference, "connection_epoch": epoch}
	for attempt in range(2):
		var reply := await _commerce_request("session/depart", request, "")
		if reply.get("code") not in [-1, -2] or not is_inside_tree(): return
		await get_tree().create_timer(0.25).timeout
