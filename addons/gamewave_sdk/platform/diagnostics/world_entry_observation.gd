extends Node

## Internal passive World entry adapter. The host owns the root and terminal;
## this component only reads current SDK evidence and emits fixed-schema signals.
const MAX_PENDING := 128
const MAX_PACKET_BYTES := 4000
const PROTOCOL := "gw.entry-observation/v1"
const Realtime := preload("res://addons/gamewave_sdk/platform/protocol/clients/realtime_client.gd")
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

class Context extends RefCounted:
	var attempt := ""
	var generation := ""
	var game := ""
	var release := ""
	var channel := ""
	var platform := ""
	var build := ""
	var kind := ""
	var deadline := 0
	var supports_failure_outcome := false

	static func safe_id(value: String) -> bool:
		return not value.is_empty() and value.length() <= 128 and RegEx.create_from_string("^[A-Za-z0-9][A-Za-z0-9_.:-]*$").search(value) != null


	static func decode(raw: Variant, game_id: String, release_id: String) -> Context:
		if not raw is Dictionary or raw.get("protocol") != PROTOCOL or raw.get("version") != 1 or raw.get("enabled") != true:
			return null
		for key: String in ["launch_attempt_id", "client_generation", "game_id", "client_release_id", "host_build"]:
			if not raw.get(key) is String or not safe_id(raw[key]): return null
		if raw.game_id != game_id or raw.client_release_id != release_id or raw.get("channel") not in ["public", "testing"] \
				or raw.get("platform") not in ["web", "desktop", "android", "ios"] or raw.get("kind") not in ["initial", "reconnect", "transfer"] \
				or not Fields.unsigned(raw.get("deadline_ms"), 1) or raw.deadline_ms > 900000:
			return null
		var value := Context.new()
		value.attempt = raw.launch_attempt_id
		value.generation = raw.client_generation
		value.game = raw.game_id
		value.release = raw.client_release_id
		value.channel = raw.channel
		value.platform = raw.platform
		value.build = raw.host_build
		value.kind = raw.kind
		value.deadline = int(raw.deadline_ms)
		var cap: Variant = raw.get("supports_failure_outcome", false)
		value.supports_failure_outcome = cap is bool and cap
		return value

class Evidence extends RefCounted:
	var session := ""
	var world := ""
	var visit := ""
	var runtime := ""
	var epoch := ""
	var release := ""
	var connection := ""

	func complete() -> bool:
		for value: String in [session, world, visit, runtime, epoch, release, connection]:
			if not Context.safe_id(value): return false
		return true

	func to_wire() -> Dictionary:
		return {"session_id": session, "world_id": world, "visit_id": visit,
			"runtime_id": runtime, "runtime_epoch": epoch, "server_release_id": release}

# Internal self-only candidate. Full public member snapshots are never retained.
class WireEvidence extends RefCounted:
	var revision := 0
	var scope := ""
	var evidence: Evidence

var _runtime: WeakRef
var _owner: WeakRef
var _context: Context
var _sink: Callable
var _sequence := 0
var _ready_sent := false
var _failed_sent := false
var _identity := ""
var _client_instance := ""
var _connected := false
var _authenticated := false
var _sdk_attempt := ""
var _started_us := 0
var _retired := false
var _ready_observed := false
var _ready_source_key := ""
var _pending: Array[Dictionary] = []
var _drain_scheduled := false
var _wire_source: WeakRef
var _wire_provider: WeakRef
var _wire_generation := -1
var _wire_provider_generation := -1
var _wire_callback: Callable
var _wire_evidence: WireEvidence


func configure(runtime: Node, raw: Variant, sink: Callable) -> bool:
	if not is_instance_valid(runtime) or not sink.is_valid(): return false
	var release: Variant = runtime.launch_context.get("release_id", runtime.launch_context.get("client_release_id", ""))
	if not release is String: return false
	var context := Context.decode(raw, str(runtime.sdk_config.game_id), release)
	if context == null: return false
	if _context != null:
		# A root is bound once. Credential refreshes or duplicate host messages
		# cannot reset its sequence, ownership or once-only ready observation.
		return context.attempt == _context.attempt and context.generation == _context.generation \
			and context.game == _context.game and context.release == _context.release
	_context = context
	_started_us = Time.get_ticks_usec()
	_runtime = weakref(runtime)
	_sink = sink
	if "events" in runtime and runtime.events != null and not runtime.events.event_published.is_connected(_on_runtime_event):
		runtime.events.event_published.connect(_on_runtime_event)
	if runtime.world != null and runtime.world.has_signal("snapshot_changed") and not runtime.world.snapshot_changed.is_connected(_on_world_snapshot):
		runtime.world.snapshot_changed.connect(_on_world_snapshot)
	_identity_current()
	_attach_realtime()
	return true

func observe_gameplay(owner: Node) -> void:
	if _context == null or not is_instance_valid(owner) or not owner.has_signal("on_ready") or not owner.has_signal("on_failed"):
		return
	if _owner != null:
		return
	_owner = weakref(owner)
	owner.connect("on_connected", _on_connected)
	owner.connect("on_authenticated", _on_authenticated)
	owner.connect("on_ready", _on_ready)
	owner.connect("on_failed", _on_failed)
	_emit("authentication")

func _current(delivery: bool = false) -> bool:
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	var owner: Node = _owner.get_ref() if _owner != null else null
	if _context == null or not is_instance_valid(runtime) or not is_instance_valid(owner) or not owner.is_inside_tree() \
			or owner.is_queued_for_deletion() or _retired or (not delivery and (_ready_sent or _failed_sent)):
		return false
	if not _identity_current(): return false
	return str(runtime.sdk_config.game_id) == _context.game \
		and runtime.launch_context.get("release_id", runtime.launch_context.get("client_release_id", "")) == _context.release


func _on_runtime_event(_event: Dictionary) -> void:
	if not _identity_current():
		_detach_realtime()
		return
	_attach_realtime()

func _identity_current() -> bool:
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	if not is_instance_valid(runtime) or _retired: return false
	var principal: Variant = runtime.auth.principal.get("user_id", "")
	if not principal is String: return false
	if not principal.is_empty():
		if _identity.is_empty(): _identity = principal
		elif principal != _identity:
			_retired = true
			return false
	elif not _identity.is_empty():
		_retired = true
		return false
	var instance: Variant = runtime.auth.client_instance_id
	if not instance is String: return false
	if not instance.is_empty():
		if _client_instance.is_empty(): _client_instance = instance
		elif instance != _client_instance:
			_retired = true
			return false
	elif not _client_instance.is_empty():
		_retired = true
		return false
	return not _retired

func _matching_connection(delivery: bool = false) -> ConnectionContext:
	if not _current(delivery): return null
	var runtime: Node = _runtime.get_ref()
	var connection: ConnectionContext = runtime.net_session.connection_context if runtime.net_session != null else null
	if connection == null or not is_instance_valid(runtime.game) or connection.connection_key().is_empty() \
			or connection.connection_key() != runtime.game.current_connection_key() or connection.player_id != _identity \
			or not connection.game_session_id.begins_with("world:"):
		return null
	var owner: Node = _owner.get_ref()
	var entry: Node = owner._entry_observation_source() if owner.has_method("_entry_observation_source") else null
	if not entry is PlatformSessionEntry or entry._entry_observation_scope(runtime, connection).is_empty():
		return null
	return connection

func _connection_scope(connection: ConnectionContext) -> String:
	var owner: Node = _owner.get_ref()
	var entry: Node = owner._entry_observation_source() if owner.has_method("_entry_observation_source") else null
	return entry._entry_observation_scope(_runtime.get_ref(), connection) if entry is PlatformSessionEntry else ""

# Resolve only the existing authenticated control owner. No socket or request is
# created here; custom/controlled providers without this capability stay partial.
func _authenticated_realtime() -> RefCounted:
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	if not is_instance_valid(runtime) or not "online" in runtime or not runtime.online is PlatformOnlineRuntime \
			or not runtime.online.provider is MultiplayerOnlineProvider or not "realtime_session_id" in runtime.auth:
		return null
	var provider: MultiplayerOnlineProvider = runtime.online.provider
	var source: RefCounted = provider._protocol.realtime
	if not source is Realtime or not source.is_connected_to_service() or not is_instance_valid(runtime.client) \
			or source._client != runtime.client \
			or not provider.control_identity_matches(_identity, _client_instance, runtime.auth.realtime_session_id):
		return null
	return source

func _wire_current() -> bool:
	var source: RefCounted = _wire_source.get_ref() if _wire_source != null else null
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	return source != null and is_instance_valid(runtime) and _authenticated_realtime() == source \
		and _wire_provider.get_ref() == runtime.online.provider \
		and _wire_provider_generation == runtime.online._provider_generation and source.generation == _wire_generation

func _attach_realtime() -> void:
	if _context == null or _retired or _ready_sent or _failed_sent: return
	var source := _authenticated_realtime()
	if _wire_source != null:
		if not _wire_current():
			_retired = true
			_pending.clear()
			_detach_realtime()
		return
	if source == null: return
	var runtime: Node = _runtime.get_ref()
	_wire_source = weakref(source)
	_wire_provider = weakref(runtime.online.provider)
	_wire_generation = source.generation
	_wire_provider_generation = runtime.online._provider_generation
	_wire_callback = _on_realtime_message.bind(source.get_instance_id(), _wire_generation)
	source.message_received.connect(_wire_callback)

func _detach_realtime() -> void:
	var source: RefCounted = _wire_source.get_ref() if _wire_source != null else null
	if source != null and _wire_callback.is_valid() and source.message_received.is_connected(_wire_callback):
		source.message_received.disconnect(_wire_callback)
	_wire_source = null
	_wire_provider = null
	_wire_callback = Callable()
	_wire_evidence = null

func _retire_stream() -> void:
	_retired = true
	_pending.clear()
	_detach_realtime()

func _wire_scope(connection: ConnectionContext) -> String:
	var source: RefCounted = _wire_source.get_ref() if _wire_source != null else null
	return JSON.stringify([_connection_scope(connection), source.get_instance_id(), _wire_generation,
		_wire_provider_generation]) if source != null else ""

func _snapshot_matches(snapshot: WorldSnapshot, connection: ConnectionContext) -> bool:
	return snapshot != null and snapshot.game_id == _context.game and snapshot.accepts_client(_context.release) \
		and snapshot.world_shard_id == connection.game_session_id.trim_prefix("world:") \
		and snapshot.runtime_id == connection.runtime_id and snapshot.runtime_epoch == connection.runtime_epoch

func _snapshot_evidence(snapshot: WorldSnapshot, connection: ConnectionContext) -> Evidence:
	var evidence := Evidence.new()
	if not _snapshot_matches(snapshot, connection): return evidence
	var member: WorldMember = snapshot.members.get(_identity)
	if member == null or member.user_id != _identity or member.client_instance_id != _client_instance:
		return evidence
	evidence.session = connection.game_session_id
	evidence.world = snapshot.world_shard_id
	evidence.visit = member.visit_id
	evidence.runtime = connection.runtime_id
	evidence.epoch = str(connection.runtime_epoch) if connection.runtime_epoch > 0 else ""
	evidence.release = snapshot.release_id
	evidence.connection = connection.connection_attempt_id
	return evidence

func _candidate(snapshot: WorldSnapshot, connection: ConnectionContext) -> WireEvidence:
	var candidate := WireEvidence.new()
	candidate.revision = snapshot.revision
	candidate.scope = _wire_scope(connection)
	candidate.evidence = _snapshot_evidence(snapshot, connection)
	for value: String in [candidate.evidence.session, candidate.evidence.world, candidate.evidence.visit,
			candidate.evidence.runtime, candidate.evidence.epoch, candidate.evidence.release, candidate.evidence.connection]:
		if value.length() > 128:
			candidate.evidence = Evidence.new()
			break
	return candidate

func _merge_candidate(candidate: WireEvidence) -> void:
	if _wire_evidence != null:
		if candidate.scope != _wire_evidence.scope:
			_retired = true
		elif candidate.revision < _wire_evidence.revision:
			return
		elif candidate.revision == _wire_evidence.revision:
			if candidate.evidence.to_wire() == _wire_evidence.evidence.to_wire() \
					and candidate.evidence.connection == _wire_evidence.evidence.connection:
				return
			_retired = true
		if _retired:
			_pending.clear()
			_detach_realtime()
			return
	# Even an incomplete or missing-self candidate supersedes old observations.
	_wire_evidence = candidate

func _merge_business_floor(connection: ConnectionContext) -> void:
	var runtime: Node = _runtime.get_ref()
	# Internal read only: take fixed metadata and self directly from the owned
	# decoded record, without cloning or retaining the other-member roster.
	var snapshot: WorldSnapshot = runtime.world._snapshot if runtime.world is PlatformWorldService else null
	if not _snapshot_matches(snapshot, connection) or not Fields.unsigned(snapshot.revision, 1):
		_retire_stream()
		return
	_merge_candidate(_candidate(snapshot, connection))

func _on_realtime_message(message: Dictionary, source_id: int, generation: int) -> void:
	# Delivery mode also validates a newer frame before a queued ready drains.
	if not message.has("world_snapshot"): return
	if not _current(true):
		_detach_realtime()
		return
	var source: RefCounted = _wire_source.get_ref() if _wire_source != null else null
	if source == null or source.get_instance_id() != source_id or generation != _wire_generation or not _wire_current():
		_retired = true
		_pending.clear()
		_detach_realtime()
		return
	var connection := _matching_connection(true)
	if connection == null: return
	var raw: Variant = message.world_snapshot
	if not raw is Dictionary or not raw.get("world_shard_id") is String or raw.world_shard_id.is_empty():
		_retire_stream()
		return
	if raw.world_shard_id != connection.game_session_id.trim_prefix("world:"): return
	if not Fields.unsigned(raw.get("revision"), 1):
		_retire_stream()
		return
	_merge_business_floor(connection)
	if _retired: return
	if _wire_evidence != null and _wire_evidence.scope == _wire_scope(connection) \
			and raw.revision < _wire_evidence.revision:
		return
	# Project a fixed set plus one member before the existing decoders. Work is
	# independent of other-player count; no raw snapshot or account roster survives.
	var projection := {"members": {}}
	for field: String in WorldSnapshot.STRING_FIELDS:
		if raw.has(field): projection[field] = raw[field]
	for field: String in ["revision", "runtime_epoch", "client_compatibility"]:
		if raw.has(field): projection[field] = raw[field]
	var snapshot := WorldSnapshot.from_wire(projection)
	if not _snapshot_matches(snapshot, connection):
		# A newer malformed/current-World view cannot hide behind queued good
		# evidence. Unrelated Worlds were rejected before this decoder.
		_retire_stream()
		return
	if raw.get("members") is Dictionary:
		var member := WorldMember.from_wire(raw.members.get(_identity))
		if member != null: snapshot.members[_identity] = member
	_merge_candidate(_candidate(snapshot, connection))
	if not _retired and _ready_observed: _try_publish_ready()

func _read_evidence(delivery: bool = false) -> Evidence:
	var connection := _matching_connection(delivery)
	if connection == null: return Evidence.new()
	if _wire_source != null:
		if not _wire_current(): return Evidence.new()
		_merge_business_floor(connection)
		if _retired or _wire_evidence == null or _wire_scope(connection) != _wire_evidence.scope:
			return Evidence.new()
		return _wire_evidence.evidence
	var runtime: Node = _runtime.get_ref()
	var snapshot: WorldSnapshot = runtime.world.current_snapshot if runtime.world != null else null
	return _snapshot_evidence(snapshot, connection)

func _emit(stage: String, reason: String = "none", ready: bool = false, outcome: String = "") -> bool:
	if not _current(): return false
	_attach_realtime()
	if _retired: return false
	var runtime: Node = _runtime.get_ref()
	var evidence := _read_evidence()
	if _retired: return false
	if runtime.client != null and runtime.client.pre_entry_diagnostics != null:
		_sdk_attempt = runtime.client.pre_entry_diagnostics.observation_attempt_id(_started_us)
	_sequence += 1
	var packet := {"protocol": PROTOCOL, "version": 1, "operation": "entry.observation.signal",
		"launch_attempt_id": _context.attempt, "client_generation": _context.generation,
		"sequence": _sequence, "stage": stage, "reason": reason,
		"sdk_entry_attempt_id": _sdk_attempt, "request_id": "", "connection_attempt_id": evidence.connection}
	if evidence.complete(): packet["evidence"] = evidence.to_wire()
	if ready and evidence.complete(): packet["ready_basis"] = "world_admitted_initial_state"
	if not ready and _context.supports_failure_outcome and outcome in ["technical_failed", "observed_timeout", "expected_rejected"]:
		packet["outcome"] = outcome
	if _pending.size() >= MAX_PENDING or JSON.stringify(packet).to_utf8_buffer().size() > MAX_PACKET_BYTES:
		_retired = true
		_pending.clear()
		return false
	_pending.append(packet)
	if not _drain_scheduled:
		_drain_scheduled = true
		_drain.call_deferred()
	return true

func _drain() -> void:
	_drain_scheduled = false
	var pending := _pending
	_pending = []
	for packet: Dictionary in pending:
		if not _current(true): return
		var owner: Node = _owner.get_ref()
		if packet.has("ready_basis"):
			var runtime: Node = _runtime.get_ref()
			var connection: ConnectionContext = runtime.net_session.connection_context
			if not owner.is_ready() or connection == null or _connection_scope(connection) != _ready_source_key:
				_detach_realtime()
				continue
			var current_evidence := _read_evidence(true)
			if not current_evidence.complete() or current_evidence.to_wire() != packet.get("evidence"):
				_detach_realtime()
				continue
		# Transport results never enter GameSession's synchronous signal stack.
		_sink.call(packet.duplicate(true))
		if packet.has("ready_basis"): _detach_realtime()

func _on_connected(_value: Dictionary) -> void:
	_connected = true
	_emit("transport")

func _on_authenticated(_value: RefCounted) -> void:
	_authenticated = true
	_emit("admission")

func _on_ready(_value: RefCounted) -> void:
	var owner: Node = _owner.get_ref() if _owner != null else null
	if not _current() or not owner.has_method("is_ready") or not owner.is_ready(): return
	if _ready_observed:
		_try_publish_ready()
		return
	_ready_observed = true
	var connection := _matching_connection()
	if connection != null: _ready_source_key = _connection_scope(connection)
	if not _try_publish_ready(): _emit("playable")

func _on_world_snapshot(_snapshot: Variant) -> void:
	if not _current(true): return
	var connection := _matching_connection(true)
	if connection != null and _wire_source != null:
		if not _wire_current():
			_retire_stream()
			return
		_merge_business_floor(connection)
	if not _retired and _ready_observed: _try_publish_ready()

func _try_publish_ready() -> bool:
	var owner: Node = _owner.get_ref() if _owner != null else null
	if not _current() or not owner.is_ready() or _ready_source_key.is_empty(): return false
	var connection := _matching_connection()
	if connection == null or _connection_scope(connection) != _ready_source_key:
		_retired = true
		_pending.clear()
		return false
	if not _read_evidence().complete(): return false
	if not _emit("playable", "none", true): return false
	_ready_sent = true
	return true

func _on_failed(value: RefCounted) -> void:
	if not _current(): return
	if _ready_observed:
		# Gameplay failure after an already-observed playable boundary does not
		# retroactively become an entry failure just because metadata was absent.
		_failed_sent = true
		_pending.clear()
		_detach_realtime()
		return
	var code: String = value.code if value != null else ""
	var reason := "unknown"
	if code in ["TIMEOUT", "AUTH_TIMEOUT", "TRANSPORT_TIMEOUT", "MULTIPLAYER_REQUEST_TIMEOUT", "RTC_ATTACH_TIMEOUT", "WEBRTC_CONNECT_TIMEOUT", "PEER_NEGOTIATION_TIMEOUT"]: reason = "deadline"
	elif code in ["AUTH_REQUIRED", "AUTH_EXPIRED", "AUTH_REJECTED", "AUTH_TOKEN_REQUIRED"]: reason = "authentication"
	elif code in ["PERMISSION_DENIED", "WORLD_ACCESS_DENIED", "ACCESS_DENIED"]: reason = "permission_denied"
	elif code in ["WORLD_FULL", "CAPACITY_FULL", "WORLD_CAPACITY_FULL"]: reason = "capacity_full"
	elif code in ["RELEASE_NOT_FOUND", "RELEASE_UNAVAILABLE"]: reason = "release_unavailable"
	elif _authenticated: reason = "initial_state"
	elif _connected: reason = "admission"
	var outcome := "technical_failed"
	if reason == "deadline": outcome = "observed_timeout"
	elif reason in ["capacity_full", "permission_denied", "release_unavailable"]: outcome = "expected_rejected"
	_emit("initial_state" if _authenticated else "admission" if _connected else "authentication", reason, false, outcome)
	_failed_sent = true
	_detach_realtime()

func close() -> void:
	_detach_realtime()
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	if is_instance_valid(runtime) and "events" in runtime and runtime.events != null and runtime.events.event_published.is_connected(_on_runtime_event):
		runtime.events.event_published.disconnect(_on_runtime_event)
	if is_instance_valid(runtime) and runtime.world != null and runtime.world.has_signal("snapshot_changed") and runtime.world.snapshot_changed.is_connected(_on_world_snapshot):
		runtime.world.snapshot_changed.disconnect(_on_world_snapshot)
	var owner: Node = _owner.get_ref() if _owner != null else null
	if is_instance_valid(owner):
		for pair: Array in [["on_connected", _on_connected], ["on_authenticated", _on_authenticated], ["on_ready", _on_ready], ["on_failed", _on_failed]]:
			if owner.is_connected(pair[0], pair[1]): owner.disconnect(pair[0], pair[1])
	_pending.clear()
	_retired = true
	_context = null
	_owner = null
	_runtime = null
	_sink = Callable()
	_identity = ""
	_client_instance = ""
	_sdk_attempt = ""

func _exit_tree() -> void: close()
