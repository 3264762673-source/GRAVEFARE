class_name PlatformTelemetry
extends RefCounted

const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const Requests := preload("res://addons/gamewave_sdk/platform/services/common/provider_requests.gd")
const ClientErrorCapture := preload("res://addons/gamewave_sdk/platform/diagnostics/client_error_capture.gd")
const ClientErrorReporter := preload("res://addons/gamewave_sdk/platform/diagnostics/client_error_reporter.gd")
const EnvelopeCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/telemetry_envelope_codec.gd")
const Pending := preload("res://addons/gamewave_sdk/platform/contracts/common/pending_request.gd")
signal event_recorded(event: Dictionary)
## Raised when a batch could not be sent because the credential is missing or
## expired. This observation must not initiate gameplay credential recovery.
signal auth_required

## Internal admission receipt owns its newly constructed scalar payload. No caller
## payload needs to be detached, and every invocation retains a fresh result.
class AdmissionReceipt extends SdkDataResult:
	const COUNTS := {"accepted": 0, "rejected": 1, "filtered": 0, "queued": 0}
	func _init(queued: int) -> void:
		# Native bulk assignment copies scalar counts into this result's map.
		# No result or caller-mutable payload is shared between submissions.
		data.assign(COUNTS)
		data["queued"] = queued

## Internal immutable key facts; input values and delivery eligibility are not cached.
class KeyInfo extends RefCounted:
	var sensitive: bool
	var encoded_bytes: int
	func _init(blocked: bool, size: int) -> void:
		sensitive = blocked
		encoded_bytes = size

const MAX_CACHED_KEYS := 128
var _key_info: Dictionary[String, KeyInfo] = {}

const EMPTY_EVENT_INPUT: Array = []
const OPTIONAL_NUMBER_FIELDS := ["schema_version", "timestamp_ms", "monotonic_ms"]
const PAYLOAD_LOG_LEVELS := ["ERROR", "WARN", "INFO", "DEBUG", "TRACE"]
const DEFAULT_SCHEMA_VERSION := 1
const DEFAULT_SOURCE_ROLE := "client"
const DEFAULT_MAX_QUEUE_EVENTS := 256
const DEFAULT_MAX_BATCH_EVENTS := 50
## Server contract: the ingest endpoint rejects a batch above 50 events outright,
## so the client clamps instead of sending batches the backend cannot accept.
const MAX_BATCH_EVENTS_LIMIT := 50
const DEFAULT_MAX_RETRIES := 3
const DEFAULT_FLUSH_TIMEOUT_SECONDS := 2.0
## Per-destination auth failures share a capped, randomized cooldown. Keeping
## this separate from event retry counts preserves reports during renewal.
const AUTH_BACKOFF_BASE_MS := 1000
const AUTH_BACKOFF_CAP_MS := 30000
const AUTH_BACKOFF_MAX_STEP := 6
## Independent collector limit for one normalized payload, excluding its envelope.
const MAX_EVENT_PAYLOAD_BYTES := 32768
## Routine HTTP batches prefer a small body; a legal larger first event sends alone.
const PREFERRED_BATCH_BYTES := 1024
## Sparse session observations share one small body without bypassing upload credit.
const SESSION_BATCH_BYTES := 4096
## Internal names eligible for the bounded session reserve.
const SESSION_EVENT_NAMES := ["gamewave.playtime", "gamewave.client_lifecycle"]
## Internal records protected from bulk-log admission shortcuts.
const PRIORITY_EVENT_NAMES := ["gamewave.playtime", "gamewave.client_lifecycle", "gamewave.monitoring_snapshot"]
const HEALTH_QUEUE_RESERVE_BYTES := 4096
const MAX_STRING_LENGTH := 512
const MAX_PAYLOAD_DEPTH := 6
const MAX_PAYLOAD_FIELDS := 128
const RESERVED_KEYS := {
	"entry_context": true,
	"event_id": true,
	"schema_version": true,
	"source_role": true,
	"event_name": true,
	"timestamp_ms": true,
	"monotonic_ms": true,
	"game_id": true,
	"session_id": true,
	"release_id": true,
	"tags": true,
	"payload": true,
}
const SENSITIVE_KEY_PARTS := [
	"authorization",
	"cookie",
	"secret",
	"ticket",
	"token",
	"password",
	"credential",
	"key",
]

## Shared event capacity, clamped to 1..256 even for direct adapter assignment.
var max_queue_events := DEFAULT_MAX_QUEUE_EVENTS:
	set(value): max_queue_events = clampi(value, 1, DEFAULT_MAX_QUEUE_EVENTS)
var max_batch_events := DEFAULT_MAX_BATCH_EVENTS
var max_retries := DEFAULT_MAX_RETRIES
var default_flush_timeout_seconds := DEFAULT_FLUSH_TIMEOUT_SECONDS
## Event names the sink accepts. Empty means "no local filtering" (the SDK keeps
## forwarding everything and lets the server decide), which stays the default so
## existing hosts are unaffected.
var allowed_event_names: Array = []
## Event names that upload to the separate telemetry host when one is configured.
## Everything else stays on the control plane, which resolves game/session
## attribution against its own session store; a standalone telemetry host only
## knows client-reported attribution, so session and lifecycle facts belong there.
## An empty list keeps every event on the control plane: a separate host only
## accepts the names it declares, so nothing is misrouted to it while the list is
## still empty (the monitoring module fills it in when a session starts).
var separate_host_event_names: Array = []
var max_buffered_events := 128
var buffered_events: Array = []
var _buffered_sizes: Array[int] = []
var _buffered_bytes := 0

var _in_flight_events := 0
var _separate_in_flight_events := 0
var _auth_random := RandomNumberGenerator.new()
var _auth_failures := 0
var _separate_auth_failures := 0
var _provider_generation := 0
var _separate_provider_generation := 0
var _provider: Variant
var _separate_provider: Variant
var _requests := Requests.new()
var _client: PlatformClient
var _lifecycle_route_supported: Callable
var _events: RefCounted
var _flush_operation: RefCounted
## Internal immutable event, one current-format encoding and original admission accounting.
class QueueEntry extends RefCounted:
	var event: Dictionary
	var encoded_json: String
	var encoded_bytes: int
	var mobile_log: bool
	var runtime_metadata: bool
	var session_event: bool
	var health_event: bool
	var incidents_checked: bool
	var has_incidents: bool
	var size: int
	var admitted_ms: int
	var attempts: int
	var incident_pause_ms: int
	var playtime_owner: String
	func _init(value: Dictionary, encoded_size: int, now: int, encoded := "", mobile := false, metadata := false) -> void:
		event = value
		encoded_json = encoded if not encoded.is_empty() else EnvelopeCodec.encode_event(value, mobile, metadata)
		encoded_bytes = encoded_size
		mobile_log = mobile
		runtime_metadata = metadata
		var name: Variant = value.get("event_name", "")
		session_event = name in ["gamewave.playtime", "gamewave.client_lifecycle"]
		health_event = name == "gamewave.monitoring_snapshot"
		size = encoded_size
		admitted_ms = now

## Internal immutable replacement plan; inspection never removes queued reports.
class QueueReplacement extends RefCounted:
	var entries: Array[QueueEntry] = []
	var bytes: int
	var stale: bool
	var eviction: bool

## Internal shared traversal allowance for one payload, not per nested container.
class SanitizeBudget extends RefCounted:
	var remaining := 2048
	var truncated: bool
	var deadline_usec: int
	var exhausted: bool
	var size_exhausted: bool
	var json_bytes: int
	var byte_limit := 65536

	# Keep traversal state local to its owner; no shared payload or identity cache.
	func sanitize(value: Variant, depth: int, owner: PlatformTelemetry) -> Variant:
		if deadline_usec > 0 and Time.get_ticks_usec() >= deadline_usec:
			exhausted = true
			return null
		if json_bytes > byte_limit:
			exhausted = true
			size_exhausted = true
			return null
		if depth > MAX_PAYLOAD_DEPTH or remaining <= 0:
			truncated = true
			return null
		remaining -= 1
		if value is Dictionary:
			json_bytes += 2
			var result := {}
			var count := 0
			for key in value:
				if deadline_usec > 0 and Time.get_ticks_usec() >= deadline_usec:
					exhausted = true
					break
				if count >= MAX_PAYLOAD_FIELDS or remaining <= 0 or exhausted:
					truncated = true
					break
				count += 1
				if not (key is String or key is StringName): continue
				var name: String = key if key is String else str(key)
				if name.length() > 128: name = name.substr(0, 128)
				var key_info: KeyInfo = owner._key_info.get(name)
				if key_info == null: key_info = owner._key_info_for(name)
				if key_info.sensitive:
					continue
				json_bytes += key_info.encoded_bytes + 2
				result[name] = sanitize(value[key], depth + 1, owner)
			return result
		if value is Array:
			json_bytes += 2
			var result: Array = []
			for index in range(mini(value.size(), 64)):
				if remaining <= 0 or exhausted:
					truncated = true
					break
				result.append(sanitize(value[index], depth + 1, owner))
				json_bytes += 1
			return result
		if value is String or value is StringName:
			var text: String = value if value is String else str(value)
			if text.length() > MAX_STRING_LENGTH: text = text.substr(0, MAX_STRING_LENGTH)
			json_bytes += EnvelopeCodec.value_bytes(text)
			if json_bytes > byte_limit:
				exhausted = true
				size_exhausted = true
			return text
		var scalar: Variant = value if value == null or value is bool or value is int or value is float else null
		json_bytes += EnvelopeCodec.value_bytes(scalar)
		if json_bytes > byte_limit:
			exhausted = true
			size_exhausted = true
		return scalar

var _budget := preload("delivery_budget.gd").new()
var _work := preload("work_budget.gd").new()
var _admission_deadline_usec := 0
var _last_prune_frame := -1
var _last_prune_owner := ""
var _last_prune_age_ms := -1
var _next_prune_ms := 0
var _primary_wake: Timer
var _separate_wake: Timer
var _primary_wake_revision := 0
var _separate_wake_revision := 0
var _closed_generation := 0
var _queue: Array[QueueEntry] = []
var _legacy_queue: Array[Dictionary] = []
## Second upload destination for `separate_host_event_names`. Retries and
## authentication remain route-local; live requests share one bounded upload lease.
var _separate_queue: Array[QueueEntry] = []
var _separate_draining := false
var _separate_scheduled := false
var _separate_next_drain_ms := 0
var _separate_auth_required_signalled := false
var _client_errors: Node
var _closed := false
var _auth_required_signalled := false
var _draining := false
var _drain_scheduled := false
var _next_drain_ms := 0
var _event_sequence := 0
# Object identity is immutable; authorization/observation identity stays live.
var _event_id_middle := "-%d-" % get_instance_id()
var _prefer_separate := false
var _session_batches := 0
var _primary_blocked_ms := 0
var _separate_blocked_ms := 0
var _context: Dictionary = {}
var _context_provider: Callable
const EntryContextSnapshot := preload("res://addons/gamewave_sdk/platform/protocol/codec/entry_context_codec.gd")
var _entry_context: EntryContextSnapshot.Snapshot
var _entry_context_subject := ""
var _entry_context_game := ""
var _entry_context_release := ""
var _entry_context_retired := false
# Admission observations have one owner: the service that increments them.
var _cpu_preparation_rejected_events := 0
var _ordinary_cpu_refused_events := 0
var _cpu_rejected_events: int:
	get: return _cpu_preparation_rejected_events + _ordinary_cpu_refused_events
# Distinct ordinary-capacity refusals; delivery keeps its own overflow category.
var _capacity_refused_events := 0
# Other drops exclude the two ordinary refusal categories summed by stats().
var _stat_dropped := 0
var _stats := {
	"accepted": 0,
	"rejected": 0,
	"duplicates": 0,
	"enqueued": 0,
	"filtered": 0,
	"sent": 0,
	"failed": 0,
}

# Keep the proof outside public event/run-state contexts. Host refreshes without
# this optional metadata preserve the original launch snapshot.
func _receive_entry_context(context: Dictionary) -> void:
	if _entry_context_retired or _entry_context != null:
		return
	var raw: Variant = context.get("entry_context")
	if raw == null:
		return
	var next := EntryContextSnapshot.parse(raw)
	if next == null:
		return
	_entry_context = next
	_entry_context_subject = str(_current_context().get("player_id", ""))
	_entry_context_game = str(context.get("game_id", ""))
	_entry_context_release = str(context.get("release_id", ""))

# Observe the live owner independently of event production. Captured error
# scopes may arrive late and must not select or retire the current owner.
func _update_entry_context_subject() -> void:
	if _entry_context == null:
		return
	var subject := str(_current_context().get("player_id", ""))
	if subject.is_empty():
		return
	if _entry_context_subject.is_empty():
		_entry_context_subject = subject
	elif subject != _entry_context_subject:
		_entry_context = null
		_entry_context_retired = true

# Before a first successful authentication, a replacement credential cannot
# establish that an older source belongs to the same account.
func _retire_unbound_entry_context() -> void:
	if _entry_context != null and _entry_context_subject.is_empty():
		_entry_context = null
		_entry_context_retired = true


# Only a new lifecycle identity delivery may install a replacement source.
# Ordinary host refreshes still cannot overwrite the frozen snapshot.
# Initial delivery and recovery after credential loss preserve an unchanged
# source, but must still accept a different valid snapshot.
func _replace_entry_context_identity(context: Dictionary, retire_unbound := true) -> void:
	var next := EntryContextSnapshot.parse(context.get("entry_context"))
	if next == null or (_entry_context != null and next.to_wire() == _entry_context.to_wire()):
		if retire_unbound:
			_retire_unbound_entry_context()
		return
	_entry_context = null
	_entry_context_subject = ""
	_entry_context_retired = false
	_receive_entry_context(context)


func _has_retired_entry_context(event: Dictionary) -> bool:
	return event.has("entry_context") and (_entry_context == null or event.entry_context != _entry_context.to_wire())


func _entry_context_waits_for_identity(event: Dictionary) -> bool:
	return event.has("entry_context") and str(_current_context().get("player_id", "")) != _entry_context_subject


func _init(client: PlatformClient = null) -> void:
	_client = client
	_auth_random.randomize()


## Internal Platform lifecycle wiring. Games need no error-reporting setup.
func start_client_error_capture(host: Node) -> void:
	if _closed or is_instance_valid(_client_errors): return
	if separate_host_event_names.is_empty():
		separate_host_event_names = ["gamewave.monitoring_snapshot", "gamewave.client_error", "gamewave.playtime", "gamewave.client_lifecycle"]
	_client_errors = ClientErrorReporter.new()
	_client_errors.name = "ClientErrorReporter"
	host.add_child(_client_errors)
	_client_errors.start(self, _client_error_scope())


func configure_provider(provider: Variant) -> void:
	if _closed: return
	# Retire the old slot before any cancellation observer can start a new flush.
	var operation := _flush_operation
	_flush_operation = null
	var changed: bool = _provider != provider
	if changed: _provider_generation += 1
	_provider = provider
	var generation := _provider_generation
	_invalidate_drain(false)
	if changed: _requests.cancel()
	_cancel_flush(operation)
	if _closed or generation != _provider_generation or provider != _provider: return
	if _auth_failures == 0:
		_next_drain_ms = 0
		_primary_blocked_ms = 0
	_schedule_drain()


## Configures the destination that carries `separate_host_event_names`.
func configure_separate_provider(provider: Variant) -> void:
	if _closed: return
	var operation := _flush_operation
	_flush_operation = null
	if _separate_provider != provider:
		_separate_provider_generation += 1
	_separate_provider = provider
	var generation := _separate_provider_generation
	_invalidate_drain(true)
	_cancel_flush(operation)
	if _closed or generation != _separate_provider_generation or provider != _separate_provider: return
	if _separate_auth_failures == 0:
		_separate_next_drain_ms = 0
		_separate_blocked_ms = 0
	_schedule_separate_drain()


func configure(options: Dictionary = {}) -> void:
	_budget.configure(options, Time.get_ticks_msec())
	if options.has("max_queue_events"):
		max_queue_events = clampi(int(options["max_queue_events"]), 1, DEFAULT_MAX_QUEUE_EVENTS)
	if options.has("max_batch_events"):
		# The ingest endpoint rejects a whole batch above its own limit (currently
		# 50 events), so a larger host configuration would silently lose telemetry.
		max_batch_events = clampi(int(options["max_batch_events"]), 1, MAX_BATCH_EVENTS_LIMIT)
	if options.has("max_retries"):
		max_retries = maxi(0, int(options["max_retries"]))
	if options.has("flush_timeout_seconds"):
		default_flush_timeout_seconds = maxf(0.05, float(options["flush_timeout_seconds"]))
	if options.has("allowed_event_names") and options["allowed_event_names"] is Array:
		allowed_event_names = _normalize_event_names(options["allowed_event_names"])
	if options.has("separate_host_event_names") and options["separate_host_event_names"] is Array:
		separate_host_event_names = _normalize_event_names(options["separate_host_event_names"])
	_enforce_queue_bounds()
	if options.has("context") and options["context"] is Dictionary:
		set_context(options["context"])
	if options.has("context_provider") and options["context_provider"] is Callable:
		configure_context_provider(options["context_provider"])


func set_context(context: Dictionary) -> void:
	_context = context.duplicate(true)
	_update_entry_context_subject()
	_refresh_client_error_scope()


func configure_context_provider(provider: Callable) -> void:
	_context_provider = provider
	_update_entry_context_subject()
	_refresh_client_error_scope()


## The stored telemetry context, optionally with the dynamic provider values
## layered on top (that is what the next event will carry). Lifecycle merges with
## `include_provider = false` so transient provider fields are never written back
## into the static context; `_current_context()` is the effective view.
func context(include_provider: bool = true) -> Dictionary:
	if include_provider:
		return _current_context().duplicate(true)
	return _context.duplicate(true)


func configure_http(options: Dictionary = {}) -> SdkDataResult:
	if not is_instance_valid(_client):
		return Result.failure("TELEMETRY_CLIENT_UNAVAILABLE", "Telemetry HTTP client is unavailable", 503)
	var provider := preload("res://addons/gamewave_sdk/platform/protocol/clients/playwave_telemetry_client.gd").new(_client)
	provider.configure(options)
	configure_provider(provider)
	return Result.success({"status": "configured"})


## Configures the HTTP batch provider for `separate_host_event_names`.
func configure_separate_http(options: Dictionary = {}) -> SdkDataResult:
	if not is_instance_valid(_client):
		return Result.failure("TELEMETRY_CLIENT_UNAVAILABLE", "Telemetry HTTP client is unavailable", 503)
	var provider := preload("res://addons/gamewave_sdk/platform/protocol/clients/playwave_telemetry_client.gd").new(_client)
	# Keep old Collector and Host parsers working without a coordinated release.
	var collector_options := {"mobile_log": false, "include_runtime_versions": true}
	collector_options.merge(options, true)
	provider.configure(collector_options)
	configure_separate_provider(provider)
	return Result.success({"status": "configured"})


func attach_events(events: RefCounted) -> void:
	detach_events()
	if _closed:
		return
	_events = events
	_events.event_published.connect(_on_event)


func detach_events() -> void:
	if is_instance_valid(_events) and _events.event_published.is_connected(_on_event):
		_events.event_published.disconnect(_on_event)
	_events = null


func emit(event_name: String, properties: Dictionary = {}) -> SdkDataResult:
	if _closed:
		return Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409)
	# Count once before notifying observers, which may synchronously emit again.
	var event := _record_event(event_name, properties)
	if event.is_empty():
		return Result.success({"accepted": 0, "rejected": 1})
	if not is_instance_valid(_provider):
		return Result.failure("TELEMETRY_UNSUPPORTED", "This multiplayer-service does not provide the client Telemetry endpoint", 501, event)
	if _supports_batch_provider():
		return _submit([{"event_name": event_name, "payload": properties}], null, true)
	# Legacy callbacks still own their execution contract, but the SDK never
	# copies their unbounded original input after admitting its bounded view.
	if _work.time_remaining() == 0: return Result.success({"accepted": 0, "rejected": 1})
	var copy_started := Time.get_ticks_usec()
	var work := SanitizeBudget.new()
	work.deadline_usec = copy_started + _work.time_remaining()
	_check_adapter_properties(properties, 0, work)
	var bounded := {}
	if not work.exhausted and work.json_bytes <= work.byte_limit and Time.get_ticks_usec() < work.deadline_usec:
		bounded = properties.duplicate(true)
	_work.charge(Time.get_ticks_usec() - copy_started)
	if work.exhausted or work.json_bytes > work.byte_limit or Time.get_ticks_usec() >= work.deadline_usec:
		return Result.failure("TELEMETRY_ADMISSION_REJECTED", "Telemetry properties exceed the bounded adapter work or payload limit", 429)
	return await _requests.invoke_from(_provider, "emit", [event_name, bounded])


func record_event(event_name: String, properties: Dictionary = {}) -> bool:
	if _closed:
		return false
	var result := submit({
		"event_name": event_name,
		"payload": properties,
	})
	return bool(result.ok) and int(result.data.get("accepted", 0)) > 0


func drain_events(clear: bool = true) -> Array:
	var output := buffered_events.duplicate(true)
	if clear:
		buffered_events.clear()
		_buffered_sizes.clear()
		_buffered_bytes = 0
	return output


## Capture records already own their scope, including meaningful empty IDs.
## This internal path shares all queue, filter, routing and retry behavior.
func _submit_client_errors(records: Array[ClientErrorCapture.Record]) -> void:
	for index in records.size():
		if _work.remaining() == 0:
			_cpu_preparation_rejected_events += records.size() - index
			_stat_dropped += records.size() - index
			break
		var record: ClientErrorCapture.Record = records[index]
		_submit(record.to_wire(), record.scope)


func _client_error_scope() -> ClientErrorCapture.Scope:
	var context := _current_context()
	return ClientErrorCapture.Scope.new({
		"game_id": _first_string([context], "game_id"),
		"session_id": _session_id({}, context),
		"release_id": _first_string([context], "release_id"),
		"tags": _sanitize_tags(_merge_tags({}, context)),
	})


func _refresh_client_error_scope() -> void:
	if is_instance_valid(_client_errors):
		_client_errors.update_scope(_client_error_scope())


func submit(events: Variant) -> SdkDataResult:
	# Only a current-frame refusal may skip the generic admission path.
	# Recheck capacity, priority, closure and provider validity on every call.
	if events is Dictionary:
		var raw: Dictionary = events
		var raw_name: Variant = raw.get("event_name", "")
		if raw_name in PRIORITY_EVENT_NAMES or _is_health_event_name(raw_name): return _submit(events)
		# Legacy name/type aliases must reach event classification before any
		# ordinary forecast refusal; canonical single logs retain the fast path.
		if raw_name == "" and not raw.has("event_name"): return _submit(events)
		var frame := Engine.get_process_frames()
		var pending := _budget.pending_events + _legacy_queue.size()
		var full := pending >= max_queue_events
		if ((full and _last_prune_frame == frame) or _work._ordinary_exhausted_frame == frame) \
				and not _closed and (is_instance_valid(_provider) or _supports_separate_batch_provider()):
			if full: _capacity_refused_events += 1
			else: _ordinary_cpu_refused_events += 1
			# Pending owns queued and physically live batch occupancy. Excluding
			# live batches gives the same snapshot without separate route-size calls.
			return AdmissionReceipt.new(pending - _in_flight_events - _separate_in_flight_events)
	return _submit(events)


func _submit(events: Variant, captured_scope: ClientErrorCapture.Scope = null, single_emit_counted := false) -> SdkDataResult:
	var admission_started := Time.get_ticks_usec()
	if _closed:
		return Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409)
	if not is_instance_valid(_provider) and not _supports_separate_batch_provider():
		var count: int = events.size() if events is Array else 1
		return Result.failure("TELEMETRY_UNSUPPORTED", "This multiplayer-service does not provide the client Telemetry endpoint", 501, {"events": count})
	_work.time_remaining()
	var spent_before := _work.used_usec()
	var single_health: bool = events is Dictionary and _is_health_event_name(events.get("event_name", events.get("type", events.get("name", ""))))
	# Passive log storms commonly arrive one event at a time. Refuse those
	# without allocating a batch plan, scanning queues or normalizing payloads.
	if events is Dictionary and not single_health and not PRIORITY_EVENT_NAMES.has(events.get("event_name", "")):
		var pending := _budget.pending_events + _legacy_queue.size()
		var full := pending >= max_queue_events
		# A refused ordinary record cannot use freed priority capacity. Revisit
		# expiry at most once this frame; upload still fences every candidate.
		if full and _last_prune_frame != Engine.get_process_frames() and _work.time_remaining() > 0:
			var prune_started := Time.get_ticks_usec()
			_prune_for_work(Time.get_ticks_msec(), prune_started + _work.time_remaining())
			_work.charge(Time.get_ticks_usec() - prune_started)
			pending = _budget.pending_events + _legacy_queue.size()
			full = pending >= max_queue_events
		if full or _work.remaining() == 0:
			if full: _capacity_refused_events += 1
			else: _ordinary_cpu_refused_events += 1
			var receipt := AdmissionReceipt.new(pending - _in_flight_events - _separate_in_flight_events)
			_work.charge_scope(admission_started, spent_before)
			return receipt
	var batch_input := events is Array
	var input_count: int = events.size() if batch_input else 1
	# Arrays retain their bounded snapshot before callbacks; a single record
	# needs neither a one-element wrapper nor a second slice allocation.
	var input_events: Array = events.slice(0, MAX_BATCH_EVENTS_LIMIT) if batch_input else EMPTY_EVENT_INPUT
	var accepted := 0
	var rejected := maxi(0, input_count - MAX_BATCH_EVENTS_LIMIT)
	var filtered := 0
	for index in mini(input_count, MAX_BATCH_EVENTS_LIMIT):
		var event: Variant = input_events[index] if batch_input else events
		_work.charge_scope(admission_started, spent_before)
		if not (event is Dictionary):
			rejected += 1
			continue
		var raw_name: Variant = event.get("event_name", event.get("type", event.get("name", "")))
		if not (raw_name is String or raw_name is StringName) or str(raw_name).length() > 256:
			rejected += 1
			continue
		# The server rejects batches carrying event names outside its allow-list
		# (400 event_name_not_allowed). Dropping them here keeps the rest of the
		# pipeline clean instead of burning retries on a permanent rejection.
		if not is_event_name_allowed(str(raw_name)):
			filtered += 1
			continue
		var session_event: bool = SESSION_EVENT_NAMES.has(event.get("event_name", ""))
		var health_event: bool = _is_health_event_name(raw_name)
		if not session_event and not health_event and _budget.pending_events + _legacy_queue.size() >= max_queue_events:
			_budget.counters.overflow_events += 1
			_stat_dropped += 1
			rejected += 1
			continue
		var available_usec := _work.time_remaining() if single_emit_counted else (_work.health_remaining() if health_event else _work.remaining(session_event))
		if available_usec == 0:
			_cpu_preparation_rejected_events += 1
			rejected += 1
			continue
		var event_started := Time.get_ticks_usec()
		var preparation_usec := available_usec
		if not session_event and not health_event:
			preparation_usec = _work.preparation_limit(available_usec)
		_admission_deadline_usec = event_started + preparation_usec
		var normalized := _normalize_event(event, captured_scope)
		if single_emit_counted: _work.charge(Time.get_ticks_usec() - event_started)
		else: _work.finish(event_started, session_event)
		if normalized.is_empty():
			rejected += 1
			continue
		if _admission_expired():
			_cpu_preparation_rejected_events += 1
			rejected += 1
			continue
		if normalized.event_name in ["gamewave.playtime", "gamewave.client_lifecycle"] and _playtime_owner().is_empty():
			rejected += 1
			continue
		var routed_separately := _routes_separately(str(normalized.get("event_name", "")))
		if not routed_separately and not is_instance_valid(_provider):
			rejected += 1
			continue
		if not routed_separately and not _supports_batch_provider():
			# Explicit legacy adapters retain their own emit/flush contract. The
			# SDK HTTP providers always use the bounded batch path below.
			if _budget.pending_events + _legacy_queue.size() >= max_queue_events:
				rejected += 1
				_stat_dropped += 1
			else:
				_legacy_queue.append(normalized)
				accepted += 1
			continue
		var encoding_started := Time.get_ticks_usec()
		var mobile_log := _uses_mobile_log(routed_separately)
		var runtime_metadata := _uses_runtime_versions(routed_separately)
		var encoded_json := EnvelopeCodec.encode_event(normalized, mobile_log, runtime_metadata)
		var size := encoded_json.to_utf8_buffer().size()
		# A collector escape expands one input byte to at most six. When even
		# that bound fits for the entire envelope, skip encoding the payload
		# a second time. Larger envelopes retain the exact collector check.
		var fits := size + EnvelopeCodec.BATCH_ENVELOPE_BYTES <= _budget.max_batch_bytes and (
				size * 6 <= MAX_EVENT_PAYLOAD_BYTES or EnvelopeCodec.collector_payload_bytes(normalized.payload) <= MAX_EVENT_PAYLOAD_BYTES)
		if not fits and normalized.event_name == "gamewave.monitoring_snapshot" and not _admission_expired():
			_compact_snapshot(normalized)
			encoded_json = EnvelopeCodec.encode_event(normalized, mobile_log, runtime_metadata)
			size = encoded_json.to_utf8_buffer().size()
			fits = _snapshot_fits(normalized)
		# Charge encoding too, without consuming another event slot.
		_work.charge(Time.get_ticks_usec() - encoding_started, session_event)
		if _admission_expired():
			_cpu_preparation_rejected_events += 1
			rejected += 1
			continue
		var now := Time.get_ticks_msec()
		_prune_for_work(now, _admission_deadline_usec)
		if _admission_expired():
			_cpu_preparation_rejected_events += 1
			rejected += 1
			continue
		if not fits or size > 65536:
			_budget.counters.oversize_events += 1
			_stat_dropped += 1
			rejected += 1
			continue
		# A session error storm must leave room for the retained health/incident
		# report on recovery. No occupancy is reserved or borrowed from gameplay.
		if normalized.event_name == "gamewave.client_error" and (_budget.gameplay_observed or _budget.gameplay_paused(now)) and (
				_budget.pending_bytes + size > maxi(0, _budget.configured_queue_bytes * 3 / 4 - HEALTH_QUEUE_RESERVE_BYTES) or
				_budget.pending_events + _legacy_queue.size() >= max_queue_events - 1):
			_budget.counters.overflow_events += 1
			_stat_dropped += 1
			rejected += 1
			continue
		var replacement: QueueReplacement
		if normalized.event_name == "gamewave.monitoring_snapshot": replacement = _snapshot_replacement(normalized)
		elif normalized.event_name in SESSION_EVENT_NAMES: replacement = _session_replacement(size)
		if replacement != null and replacement.stale:
			_budget.counters.coalesced_events += 1
			_stat_dropped += 1
			rejected += 1
			continue
		var replacement_count := replacement.entries.size() if replacement != null else 0
		var replacement_bytes := replacement.bytes if replacement != null else 0
		if _budget.pending_events - replacement_count + _legacy_queue.size() >= max_queue_events:
			_budget.counters.overflow_events += 1
			_stat_dropped += 1
			rejected += 1
			continue
		if not _budget.admit(size, replacement_bytes, replacement_count):
			_stat_dropped += 1
			rejected += 1
			continue
		# No await or external callback separates budget admission from queue
		# commit. A refusal above leaves both routes and their old report intact.
		if replacement != null: _commit_queue_replacement(replacement, false)
		var queued := QueueEntry.new(normalized, size, now, encoded_json, mobile_log, runtime_metadata)
		if normalized.event_name in ["gamewave.playtime", "gamewave.client_lifecycle"]: queued.playtime_owner = _playtime_owner()
		queued.incident_pause_ms = _budget.paused_ms(now)
		if routed_separately: _separate_queue.append(queued)
		else: _queue.append(queued)
		if normalized.event_name == "gamewave.monitoring_snapshot": _budget.monitor_admitted(now)
		accepted += 1
	# Count rejected/dropped normalization too: overload must remain visible.
	_work.charge_scope(admission_started, spent_before)
	_admission_deadline_usec = 0
	_stats["enqueued"] = int(_stats["enqueued"]) + accepted
	if filtered > 0:
		_stats["filtered"] = int(_stats.get("filtered", 0)) + filtered
	if accepted > 0 and (_supports_batch_provider() or _supports_separate_batch_provider()):
		# Appending records changes neither source generation nor cooldown. Keep
		# an existing wake; replacement and close still invalidate its revision.
		_schedule_drain()
		_schedule_separate_drain()
	elif accepted > 0:
		_drain_legacy_deferred.call_deferred()
	# These counts are newly computed scalars, not caller-owned data requiring
	# a second map and deep copy through the general result factory.
	var result := AdmissionReceipt.new(_queue.size() + _legacy_queue.size() + _separate_queue.size())
	result.data["accepted"] = accepted
	result.data["rejected"] = rejected
	result.data["filtered"] = filtered
	# Queue scheduling and the caller's detached receipt are admission work too.
	# Charge them before another same-frame call can consume the allowance.
	var elapsed := Time.get_ticks_usec() - admission_started
	_budget.counters.admission_usec += elapsed
	_budget.counters.max_admission_usec = maxi(_budget.counters.max_admission_usec, elapsed)
	# A completed ordinary attempt predicts whether another is useful in this
	# allowance. Priority/batch records and fast refusals never train the hint.
	if events is Dictionary and not single_health and events.get("event_name", "") not in PRIORITY_EVENT_NAMES:
		_work.observe_admission(elapsed)
	_work.charge_scope(admission_started, spent_before)
	return result


## True when this event name uploads to the separate telemetry host instead of
## the control plane. A separate destination has to exist and declare the name.
func _routes_separately(event_name: String) -> bool:
	if not _supports_separate_batch_provider():
		return false
	return separate_host_event_names.has(event_name.strip_edges())


## True when the configured allow-list lets this event name through. An empty
## list means the sink did not declare one, so nothing is dropped locally.
func is_event_name_allowed(event_name: String) -> bool:
	if allowed_event_names.is_empty():
		return true
	return allowed_event_names.has(event_name.strip_edges())


func _normalize_event_names(values: Array) -> Array:
	var names: Array = []
	for value in values:
		var name := str(value).strip_edges()
		if name.is_empty() or names.has(name):
			continue
		names.append(name)
	return names


func flush(timeout_seconds: float = -1.0) -> SdkDataResult:
	if is_instance_valid(_client_errors): _client_errors.drain()
	if _closed:
		return Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409)
	if not is_instance_valid(_provider) and not _supports_separate_batch_provider():
		return Result.failure("TELEMETRY_UNSUPPORTED", "This multiplayer-service does not provide the client Telemetry endpoint", 501)
	if not _supports_batch_provider() and not _supports_separate_batch_provider():
		return await _flush_legacy_provider()
	var operation := _flush_operation
	if operation == null:
		operation = Pending.new()
		_flush_operation = operation
		_drain_until_empty(operation, timeout_seconds if timeout_seconds >= 0.0 else default_flush_timeout_seconds)
	if (operation.result == null):
		await operation.finished
	if _flush_operation == operation:
		_flush_operation = null
	return operation.result


func stats() -> Dictionary:
	var result := _stats.duplicate(true)
	result["dropped"] = _stat_dropped + _capacity_refused_events + _ordinary_cpu_refused_events
	result["queued"] = _queue.size() + _legacy_queue.size() + _separate_queue.size()
	result["separate_queued"] = _separate_queue.size()
	result["separate_destination"] = _supports_separate_batch_provider()
	result["batch_provider"] = _supports_batch_provider()
	result["delivery"] = _monitoring_delivery_snapshot()
	result.delivery["cpu_budget_usec"] = _work.FRAME_USEC
	result["in_flight"] = _in_flight_events + _separate_in_flight_events
	result["auth_failures"] = _auth_failures
	result["separate_auth_failures"] = _separate_auth_failures
	result["retry_after_ms"] = maxi(0, _next_drain_ms - Time.get_ticks_msec())
	result["separate_retry_after_ms"] = maxi(0, _separate_next_drain_ms - Time.get_ticks_msec())
	return result


## True when the current batch provider authenticates with a host-supplied
## credential (an explicit override) rather than the session credentials the SDK
## issues and rotates. A session exchange cannot refresh the former, so a 401
## from it must not be treated as "the session token expired".
func uses_host_supplied_credential() -> bool:
	var provider: Variant = _provider
	if not is_instance_valid(provider) or not provider.has_method("uses_host_supplied_credential"):
		return false
	return bool(provider.call("uses_host_supplied_credential"))


func close() -> void:
	if is_instance_valid(_client_errors):
		_client_errors.stop()
		_client_errors.queue_free()
		_client_errors = null
	_closed = true
	_invalidate_drain(false)
	_invalidate_drain(true)
	for timer: Timer in [_primary_wake, _separate_wake]:
		if is_instance_valid(timer): timer.queue_free()
	_primary_wake = null
	_separate_wake = null
	_closed_generation += 1
	detach_events()
	var operation := _flush_operation
	_flush_operation = null
	_cancel_flush(operation)
	_requests.cancel()
	_provider = null
	_separate_provider = null
	_queue.clear()
	_in_flight_events = 0
	_separate_in_flight_events = 0
	_legacy_queue.clear()
	_separate_queue.clear()
	_budget.pending_bytes = 0
	_budget.pending_events = 0
	_budget.max_queue_bytes = _budget.configured_queue_bytes
	_budget.busy = false
	_draining = false
	_separate_draining = false
	buffered_events.clear()
	_buffered_sizes.clear()
	_buffered_bytes = 0
	_key_info.clear()


func _flush_legacy_provider() -> SdkDataResult:
	_start_legacy_queue()
	if not _legacy_queue.is_empty():
		return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry is waiting for its source identity", 408, {"queued": _legacy_queue.size()})
	var operation := _flush_operation
	if operation == null:
		operation = Pending.new()
		_flush_operation = operation
		_run_legacy_flush(operation)
	if (operation.result == null):
		await operation.finished
	if _flush_operation == operation:
		_flush_operation = null
	return operation.result


func _drain_legacy_deferred() -> void:
	if _closed or _supports_batch_provider():
		return
	_start_legacy_queue()


func _start_legacy_queue() -> void:
	_update_entry_context_subject()
	for _index in _legacy_queue.size():
		if _closed or _legacy_queue.is_empty(): break
		var event: Dictionary = _legacy_queue.pop_front()
		if _has_retired_entry_context(event):
			_stat_dropped += 1
		elif _entry_context_waits_for_identity(event):
			_legacy_queue.append(event)
		else:
			_send_legacy_event(event)


func _send_legacy_event(event: Dictionary) -> void:
	_requests.invoke_from(_provider, "emit", [str(event.get("event_name", "")), event.duplicate(true)])


func _run_legacy_flush(operation: RefCounted) -> void:
	if not await _requests.wait_pending() or _closed or operation.result != null:
		operation.complete(Result.failure("CONNECTION_CANCELLED", "Telemetry flush was cancelled", 409))
		return
	if not _provider.has_method("flush"):
		operation.complete(Result.success({"status": "completed"}))
		return
	operation.complete(await _requests.invoke_from(_provider, "flush"))


func _drain_until_empty(operation: RefCounted, timeout_seconds: float) -> void:
	operation.complete(await _drain_routes_until_empty(operation, timeout_seconds if timeout_seconds >= 0.0 else default_flush_timeout_seconds))


## Drains every configured destination within the deadline. Returns the first
## blocking failure, or ok when both queues are empty.
func _drain_routes_until_empty(operation: RefCounted, timeout_seconds: float) -> SdkDataResult:
	var deadline_ms := Time.get_ticks_msec() + int(maxf(timeout_seconds, 0.0) * 1000.0)
	var first_failure: SdkDataResult
	var failed_routes: Array[bool] = []
	# Request cancellation may resume this coroutine synchronously, before
	# configure installs its new provider or close clears the remaining queue.
	while operation.result == null and not _closed and (not _queue.is_empty() or not _separate_queue.is_empty() or _budget.busy) and Time.get_ticks_msec() <= deadline_ms:
		if not _budget.busy and (failed_routes.has(false) or _queue.is_empty()) and (failed_routes.has(true) or _separate_queue.is_empty()):
			break
		# A shared wait cannot be resolved by choosing a different destination.
		# Yield before route selection, which can inspect the whole backlog.
		if _budget.busy or _budget.minimum_pacing_wait_ms(Time.get_ticks_msec()) > 0:
			var draining_loop := Engine.get_main_loop()
			if draining_loop is SceneTree:
				await draining_loop.process_frame
				continue
			break
		var separate := _select_route(Time.get_ticks_msec())
		if failed_routes.has(separate): separate = not separate
		var wake_now := Time.get_ticks_msec()
		if wake_now < _route_wake_ms(separate, wake_now):
			var main_loop := Engine.get_main_loop()
			if main_loop is SceneTree:
				await main_loop.process_frame
				continue
			break
		var result: SdkDataResult = await _drain_batch(separate, false)
		if not result.ok:
			if not _is_retryable(result) or result.error.code == "TELEMETRY_UNSUPPORTED":
				if first_failure == null: first_failure = result
				failed_routes.append(separate)
	if operation.result != null:
		return operation.result
	if _closed:
		return Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409)
	if first_failure != null: return first_failure
	if _queue.is_empty() and _separate_queue.is_empty() and not _budget.busy:
		return Result.success(_flush_result("completed"))
	return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout"))


func _route_queue(separate: bool) -> Array:
	return _separate_queue if separate else _queue


func _route_draining(separate: bool) -> bool:
	return _separate_draining if separate else _draining


func _route_next_drain_ms(separate: bool) -> int:
	return _separate_next_drain_ms if separate else _next_drain_ms


func _route_wake_ms(separate: bool, now: int) -> int:
	# Derive an effective wake without rewriting the destination's auth or
	# retry deadline. The upload policy remains the sole shared pacing owner.
	return maxi(_route_next_drain_ms(separate), now + _budget.minimum_pacing_wait_ms(now))


func _schedule_drain() -> void:
	if _closed or _drain_scheduled or _draining or _budget.busy or not _supports_batch_provider() or _queue.is_empty():
		return
	_arm_drain(false, _route_wake_ms(false, Time.get_ticks_msec()))


func _on_retry_timer() -> void:
	_drain_scheduled = false
	_schedule_drain()


func _invalidate_drain(separate: bool) -> void:
	var timer := _separate_wake if separate else _primary_wake
	if is_instance_valid(timer): timer.stop()
	if separate:
		_separate_wake_revision += 1
		_separate_scheduled = false
	else:
		_primary_wake_revision += 1
		_drain_scheduled = false


func _arm_drain(separate: bool, deadline_ms: int) -> void:
	if _closed: return
	var main_loop := Engine.get_main_loop()
	if not main_loop is SceneTree: return
	if separate: _separate_scheduled = true
	else: _drain_scheduled = true
	var revision := _separate_wake_revision if separate else _primary_wake_revision
	if deadline_ms > Time.get_ticks_msec():
		# HTTP cancellation can complete inside a SceneTree enter/exit walk.
		# Defer both attachment and start until child mutation is safe.
		_start_retry_timer.bind(separate, deadline_ms, revision).call_deferred()
	else:
		_dispatch_drain.bind(separate, revision).call_deferred()


func _start_retry_timer(separate: bool, deadline_ms: int, revision: int) -> void:
	if _closed or revision != (_separate_wake_revision if separate else _primary_wake_revision): return
	var main_loop := Engine.get_main_loop()
	if not main_loop is SceneTree or not main_loop.root.is_inside_tree() or main_loop.root.is_queued_for_deletion(): return
	var timer := _separate_wake if separate else _primary_wake
	if not is_instance_valid(timer):
		timer = Timer.new()
		timer.one_shot = true
		timer.ignore_time_scale = true
		timer.process_mode = Node.PROCESS_MODE_ALWAYS
		main_loop.root.add_child(timer)
		timer.timeout.connect(_on_separate_retry_timer if separate else _on_retry_timer)
		if separate: _separate_wake = timer
		else: _primary_wake = timer
	timer.start(maxf(0.001, float(deadline_ms - Time.get_ticks_msec()) / 1000.0))


func _dispatch_drain(separate: bool, revision: int) -> void:
	if _closed or revision != (_separate_wake_revision if separate else _primary_wake_revision): return
	if separate: await _drain_separate_deferred()
	else: await _drain_deferred()


func _drain_deferred() -> void:
	_drain_scheduled = false
	if _closed or _draining or _queue.is_empty() or not _supports_batch_provider():
		return
	var result: SdkDataResult = await _drain_batch()
	if not _queue.is_empty():
		if not result.ok and result.error.code == "TELEMETRY_RETRY_PENDING":
			_arm_drain(false, maxi(Time.get_ticks_msec() + 1, int(result.error.details.get("retry_at_ms", Time.get_ticks_msec() + 10))))
		else: _schedule_drain()


func _drain_batch(separate := false, choose_route := true, force_session := false) -> SdkDataResult:
	if _closed: return Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409)
	if _budget.busy or _route_draining(separate): return Result.success(_flush_result("draining"))
	var gate_started := Time.get_ticks_usec()
	var now := Time.get_ticks_msec()
	var remaining := _work.time_remaining()
	var minimum_wait := _budget.minimum_pacing_wait_ms(now)
	if minimum_wait > 0:
		# The scheduler/flush combine this floor with the route's deadline.
		# An earlier auth deadline still retains its exact original value.
		var waiting := Result.success(_flush_result("paced"))
		_work.charge(Time.get_ticks_usec() - gate_started)
		return waiting
	var session_only := force_session or remaining == 0
	if session_only and _work.time_remaining(true) == 0:
		_set_next_drain(separate, maxi(_route_next_drain_ms(separate), now + 50))
		return Result.success(_flush_result("cpu_budget"))
	var preparation_started := Time.get_ticks_usec()
	var preparation_deadline := preparation_started + _work.time_remaining(session_only)
	_prune_for_work(now, preparation_deadline)
	if choose_route: separate = _select_route(now, separate, session_only)
	if now < _route_next_drain_ms(separate): return Result.failure("TELEMETRY_RETRY_PENDING", "Telemetry retry is cooling down", 429, {"retry_at_ms": _route_next_drain_ms(separate)})
	if _budget.gameplay_paused(now):
		_budget.counters.paused_upload_attempts += 1
		_set_next_drain(separate, maxi(_route_next_drain_ms(separate), now + _budget.GAMEPLAY_POLL_MS))
		return Result.success(_flush_result("paused"))
	# If even the framing and request allowance are unfunded, no record can
	# send. Recheck at most one second later so changed queues/policy can
	# still expose a smaller eligible batch. No authorization is cached.
	var minimum_body_wait := _budget.wait_ms(EnvelopeCodec.BATCH_ENVELOPE_BYTES, now)
	if minimum_body_wait > 0:
		var deadline := now + mini(minimum_body_wait, 1000)
		if separate: _separate_next_drain_ms = maxi(_separate_next_drain_ms, deadline)
		else: _next_drain_ms = maxi(_next_drain_ms, deadline)
		_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
		return Result.success(_flush_result("paced"))
	_update_entry_context_subject()
	var queue := _route_queue(separate)
	if queue.is_empty(): return Result.success(_flush_result("empty"))
	if not (_supports_separate_batch_provider() if separate else _supports_batch_provider()):
		return Result.failure("TELEMETRY_UNSUPPORTED", "Telemetry destination is unavailable", 501)
	var batch_entries: Array[QueueEntry] = []
	var encoded_parts := PackedStringArray()
	var body_bytes := EnvelopeCodec.BATCH_ENVELOPE_BYTES
	var mobile_log := _uses_mobile_log(separate)
	var runtime_metadata := _uses_runtime_versions(separate)
	var retry := false
	var waiting_for_credit := false
	var waiting_for_identity := false
	# Give sparse session observations an opportunity before startup backlog.
	# After two session batches, serve background work; route preference also
	# rotates under the same physical lease and credit policy.
	var candidates: Array[QueueEntry] = []
	var session_first := session_only or _session_batches < 2 or not _has_background(queue)
	if session_first:
		for entry: QueueEntry in queue:
			if entry.session_event: candidates.append(entry)
	for entry: QueueEntry in queue:
		if session_only: break
		if entry.health_event: candidates.append(entry)
	for entry: QueueEntry in queue:
		if session_only: break
		if not entry.health_event and not entry.session_event: candidates.append(entry)
	if not session_first:
		for entry: QueueEntry in queue:
			if entry.session_event: candidates.append(entry)
	if session_only and candidates.is_empty():
		_work.charge(Time.get_ticks_usec() - preparation_started, true)
		_set_next_drain(separate, maxi(_route_next_drain_ms(separate), now + 50))
		return Result.success(_flush_result("cpu_budget"))
	var current_playtime_owner := _playtime_owner()
	var check_lifecycle := separate and not _lifecycle_route_supported.is_null()
	var allow_lifecycle := true
	for entry: QueueEntry in candidates:
		if Time.get_ticks_usec() >= preparation_deadline:
			_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
			return await _retry_session_preparation(separate, choose_route, session_only, now)
		# A new arrival may share a frame with an earlier sweep. Recheck the
		# selected record's lifetime/identity before it can enter a live batch.
		if (not entry.playtime_owner.is_empty() and entry.playtime_owner != current_playtime_owner) or _entry_age_ms(entry, now) >= _budget.max_age_ms:
			queue.erase(entry)
			_drop_entry(entry, "expired_events")
			continue
		# An incompatible pending event would reject the entire host batch.
		# Consult the observer at most once per batch, only for lifecycle work.
		if entry.session_event and entry.event.event_name == "gamewave.client_lifecycle":
			if check_lifecycle:
				check_lifecycle = false
				var checked_generation := _separate_provider_generation
				allow_lifecycle = _lifecycle_route_supported.is_valid() and _lifecycle_route_supported.call()
				if _closed or checked_generation != _separate_provider_generation:
					_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
					return Result.failure("CONNECTION_CANCELLED", "Telemetry provider changed", 409)
			if not allow_lifecycle:
				queue.erase(entry)
				_budget.release(entry.size)
				_stats.filtered += 1
				continue
		if _has_retired_entry_context(entry.event):
			queue.erase(entry)
			_budget.release(entry.size)
			_stat_dropped += 1
			continue
		if _entry_context_waits_for_identity(entry.event):
			waiting_for_identity = true
			continue
		# Provider replacement can change the wire size through JSON string escaping.
		var encoding_changed := entry.mobile_log != mobile_log or entry.runtime_metadata != runtime_metadata
		if encoding_changed:
			_prepare_entry_encoding(entry, mobile_log, runtime_metadata)
		var encoded := entry.encoded_json
		var wire_size := entry.encoded_bytes
		# Admission already checked the immutable game payload independently.
		if wire_size + EnvelopeCodec.BATCH_ENVELOPE_BYTES > _budget.max_batch_bytes:
			queue.erase(entry)
			_drop_entry(entry, "oversize_events")
			continue
		var addition := wire_size + (EnvelopeCodec.EVENT_SEPARATOR_BYTES if not batch_entries.is_empty() else 0)
		if batch_entries.size() >= max_batch_events or body_bytes + addition > _budget.max_batch_bytes: break
		# Aggregate small records only up to the soft target. One legitimate
		# health/incident event may use the existing hard cap without being lost.
		var session_batch := _is_session_entry(entry) if batch_entries.is_empty() else _is_session_entry(batch_entries[0])
		var target := maxi(_budget.target_batch_bytes, SESSION_BATCH_BYTES) if session_batch else _budget.target_batch_bytes
		if not batch_entries.is_empty() and (_is_session_entry(entry) != session_batch or body_bytes + addition > mini(target, _budget.max_batch_bytes)): break
		if _budget.wait_ms(body_bytes + addition, now) > 0:
			waiting_for_credit = true
			continue
		batch_entries.append(entry)
		encoded_parts.append(encoded)
		body_bytes += addition
		retry = retry or entry.attempts > 0
	if batch_entries.is_empty():
		if not allow_lifecycle:
			_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
			if queue.is_empty(): return Result.success(_flush_result("filtered"))
		if waiting_for_identity:
			_set_next_drain(separate, now + 1000, true)
			return Result.success(_flush_result("identity_pending"))
		if waiting_for_credit:
			# Re-evaluate bounded credit waits when the queue changes. An unfunded
			# large event must not pin small reports behind a multi-minute timer.
			_set_next_drain(separate, now + 1000, _budget.pacing_wait_ms(now) == 0)
		return Result.success(_flush_result("paced" if waiting_for_credit else "oversize"))
	var wait := _budget.wait_ms(body_bytes, now)
	if wait > 0:
		_set_next_drain(separate, maxi(_route_next_drain_ms(separate), now + mini(wait, 1000)))
		return Result.success(_flush_result("paced"))
	var batch: Array[Dictionary] = []
	for entry: QueueEntry in batch_entries:
		batch.append(entry.event.duplicate(true))
	var encoded_batch := EnvelopeCodec.encode_batch(encoded_parts)
	_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
	if _work.time_remaining(session_only) == 0:
		return await _retry_session_preparation(separate, choose_route, session_only, now)
	if not _budget.begin(body_bytes, retry, now): return Result.success(_flush_result("draining"))
	_prefer_separate = not separate
	_session_batches = mini(2, _session_batches + 1) if _is_session_entry(batch_entries[0]) else 0
	_set_route_draining(separate, true)
	for entry: QueueEntry in batch_entries:
		queue.erase(entry)
	var generation := _closed_generation
	var provider_generation := _separate_provider_generation if separate else _provider_generation
	# Provider replacement cancels logical service operations, not an HTTP body
	# already being sent. Keep the shared lease until the actual call returns.
	var provider: Variant = _separate_provider if separate else _provider
	if separate: _separate_in_flight_events = batch_entries.size()
	else: _in_flight_events = batch_entries.size()
	var result: SdkDataResult = Result.normalize(await provider.call("submit_encoded_batch", batch, encoded_batch) if provider.has_method("submit_encoded_batch") else await provider.call("submit_batch", batch))
	if _closed or generation != _closed_generation: return result
	if separate: _separate_in_flight_events = 0
	else: _in_flight_events = 0
	_budget.busy = false
	if provider_generation != (_separate_provider_generation if separate else _provider_generation):
		# Retain the actual HTTP lease until completion, but do not let an old
		# receipt spend retries or reset the replacement's authentication streak.
		_requeue(batch_entries, separate)
		result = Result.failure("CONNECTION_CANCELLED", "Telemetry provider changed", 409)
	elif result.ok:
		_stats.accepted += int(result.data.get("accepted", batch.size()))
		_stats.rejected += int(result.data.get("rejected", 0))
		_stats.duplicates += int(result.data.get("duplicates", 0))
		_stats.sent += batch.size()
		for entry: QueueEntry in batch_entries: _budget.release(entry.size)
		if separate:
			_separate_auth_required_signalled = false
			_separate_auth_failures = 0
		else:
			_auth_required_signalled = false
			_auth_failures = 0
		_set_next_drain(separate, 0)
	elif _is_auth_pending(result):
		_requeue(batch_entries, separate)
		_set_next_drain(separate, _auth_retry_deadline(separate), true)
		if separate:
			if provider == _separate_provider and not _provider_is_host_owned(provider): _notify_separate_auth_required()
		elif provider == _provider: _notify_auth_required()
	else:
		_requeue_or_drop(batch_entries, result, separate)
	_set_route_draining(separate, false)
	# Alternate destination preference after completion; both share one budget
	# and one in-flight upload, rather than doubling bursts across hosts.
	if separate:
		_schedule_drain()
		_schedule_separate_drain()
	else:
		_schedule_separate_drain()
		_schedule_drain()
	return result


func _retry_session_preparation(separate: bool, choose_route: bool, session_only: bool, now: int) -> SdkDataResult:
	# Normal preparation may start with a small positive remainder. If it runs
	# out, make exactly one session-only attempt before deferring the route.
	if not session_only and _work.time_remaining(true) > 0:
		var started := Time.get_ticks_usec()
		var pending := false
		for route: bool in [separate, not separate] if choose_route else [separate]:
			if _route_queue(route).any(func(entry: QueueEntry) -> bool: return _is_session_entry(entry)):
				pending = true
				break
		_work.charge(Time.get_ticks_usec() - started, true)
		if pending: return await _drain_batch(separate, choose_route, true)
	_set_next_drain(separate, maxi(_route_next_drain_ms(separate), now + 50))
	return Result.success(_flush_result("cpu_budget"))


func _is_session_entry(entry: QueueEntry) -> bool:
	return entry.session_event


func _has_background(queue: Array) -> bool:
	for entry: QueueEntry in queue:
		if not entry.session_event: return true
	return false


func _prepare_entry_encoding(entry: QueueEntry, mobile: bool, metadata: bool) -> void:
	# Retain completed pure conversion even if this attempt later exhausts CPU.
	# One encoding replaces the old one; admission occupancy never changes.
	entry.encoded_json = EnvelopeCodec.encode_event(entry.event, mobile, metadata)
	entry.encoded_bytes = entry.encoded_json.to_utf8_buffer().size()
	entry.mobile_log = mobile
	entry.runtime_metadata = metadata


# Selection is global, so a primary-route flush cannot starve the independent
# collector. Cooling destinations never block a currently eligible one.
func _select_route(now: int, fallback := false, session_only := false) -> bool:
	var routes: Array[bool] = []
	var configured_routes: Array[bool] = []
	for separate: bool in [_prefer_separate, not _prefer_separate]:
		if _route_queue(separate).is_empty() or not (_supports_separate_batch_provider() if separate else _supports_batch_provider()):
			continue
		if session_only and not _route_queue(separate).any(func(entry: QueueEntry) -> bool: return _is_session_entry(entry)): continue
		configured_routes.append(separate)
		var blocked := _separate_blocked_ms if separate else _primary_blocked_ms
		if now >= blocked:
			routes.append(separate)
	if routes.is_empty():
		if configured_routes.size() == 1: return configured_routes[0]
		if configured_routes.size() == 2: return _separate_next_drain_ms < _next_drain_ms
		if _queue.is_empty(): return true
		if _separate_queue.is_empty(): return false
		return _separate_next_drain_ms < _next_drain_ms
	for separate: bool in routes:
		for entry: QueueEntry in _route_queue(separate):
			if session_only and _is_session_entry(entry): return separate
			if (_session_batches < 2 and _is_session_entry(entry)) or (_session_batches >= 2 and not _is_session_entry(entry)):
				return separate
	return routes[0] if not routes.is_empty() else fallback


func _requeue(entries: Array[QueueEntry], separate: bool) -> void:
	# An older in-flight record can precede the queued expiry deadline.
	if not entries.is_empty(): _next_prune_ms = 0
	var queue := _route_queue(separate)
	var now := Time.get_ticks_msec()
	for index in range(entries.size() - 1, -1, -1):
		var entry := entries[index]
		if _entry_age_ms(entry, now) >= _budget.max_age_ms:
			_drop_entry(entry, "expired_events")
		elif _coalesce_snapshot(entry.event, true): queue.push_front(entry)
		else: _budget.release(entry.size)


func _requeue_or_drop(entries: Array[QueueEntry], result: SdkDataResult, separate := false) -> void:
	var retryable := _is_retryable(result) and str(result.error.code) != "CONNECTION_CANCELLED"
	var retry_attempt := 0
	var retry_entries: Array[QueueEntry] = []
	for entry: QueueEntry in entries:
		entry.attempts += 1
		retry_attempt = maxi(retry_attempt, entry.attempts)
		if retryable and entry.attempts <= max_retries: retry_entries.append(entry)
		else:
			_budget.release(entry.size)
			_stats.failed += 1
	_requeue(retry_entries, separate)
	if retryable and retry_attempt > 0 and not _route_queue(separate).is_empty():
		var jitter := float((Time.get_ticks_msec() + retry_attempt * 17) % 250) / 1000.0
		_set_next_drain(separate, Time.get_ticks_msec() + int(minf(30.0, pow(2.0, float(retry_attempt - 1))) * 1000.0 + jitter * 1000.0), true)
	else: _set_next_drain(separate, 0)


func _set_route_draining(separate: bool, value: bool) -> void:
	if separate: _separate_draining = value
	else: _draining = value


func _set_next_drain(separate: bool, value: int, blocked := false) -> void:
	if separate:
		_separate_next_drain_ms = value
		_separate_blocked_ms = value if blocked else 0
	else:
		_next_drain_ms = value
		_primary_blocked_ms = value if blocked else 0


func _drop_entry(entry: QueueEntry, reason: String) -> void:
	_budget.release(entry.size)
	_budget.counters[reason] += 1
	_stat_dropped += 1


func _enforce_queue_bounds() -> void:
	while _budget.pending_bytes > _budget.configured_queue_bytes or _budget.pending_events + _legacy_queue.size() > max_queue_events:
		if not _legacy_queue.is_empty():
			_legacy_queue.pop_front()
			_stat_dropped += 1
			_budget.counters.overflow_events += 1
			continue
		if _queue.is_empty() and _separate_queue.is_empty(): break
		var queue: Array = _queue
		if _queue.is_empty() or (not _separate_queue.is_empty() and _separate_queue[0].admitted_ms < _queue[0].admitted_ms): queue = _separate_queue
		_drop_entry(queue.pop_front(), "overflow_events")
	# A previously admitted live request cannot be unsent by lowering a setting.
	# Retain only its occupancy; completion restores the requested queue cap.
	_budget.max_queue_bytes = maxi(_budget.configured_queue_bytes, _budget.pending_bytes)


func _entry_age_ms(entry: QueueEntry, now: int) -> int:
	# The admitted payload is detached and immutable. Cache only its shape,
	# never the live pause clock, identity, expiry or provider eligibility.
	if not entry.incidents_checked:
		entry.has_incidents = _has_performance_incidents(entry.event)
		entry.incidents_checked = true
	var suspended := maxi(0, _budget.paused_ms(now) - entry.incident_pause_ms) if entry.has_incidents else 0
	return maxi(0, now - entry.admitted_ms - suspended)


func _prune_for_work(now: int, deadline_usec: int) -> void:
	var frame := Engine.get_process_frames()
	var owner := _playtime_owner()
	var same_scope := owner == _last_prune_owner and _last_prune_age_ms == _budget.max_age_ms
	if same_scope and frame == _last_prune_frame: return
	_last_prune_frame = frame
	if same_scope and now < _next_prune_ms: return
	_last_prune_owner = owner
	_last_prune_age_ms = _budget.max_age_ms
	_prune_expired(now, deadline_usec)


func _prune_expired(now: int, deadline_usec := 0) -> void:
	if deadline_usec == 0: deadline_usec = _admission_deadline_usec
	_next_prune_ms = 0
	var next_expiry := now + _budget.max_age_ms
	var owner := _playtime_owner()
	for queue in [_queue, _separate_queue]:
		for index in range(queue.size() - 1, -1, -1):
			if deadline_usec > 0 and Time.get_ticks_usec() >= deadline_usec: return
			var entry: QueueEntry = queue[index]
			var age := _entry_age_ms(entry, now)
			if (not entry.playtime_owner.is_empty() and entry.playtime_owner != owner) or age >= _budget.max_age_ms:
				_drop_entry(queue.pop_at(index), "expired_events")
			else: next_expiry = mini(next_expiry, now + _budget.max_age_ms - age)
	_next_prune_ms = next_expiry

func _playtime_owner() -> String:
	if not is_instance_valid(_client) or not _client.telemetry_identity_generation.is_valid():
		return ""
	return str(_client.telemetry_identity_generation.call())


func _has_performance_incidents(event: Dictionary) -> bool:
	var incidents := _payload_dictionary(_payload_dictionary(event.get("payload")).get("performance_incidents"))
	var records: Variant = incidents.get("records")
	return records is Array and not records.is_empty()


func _same_snapshot_scope(previous: Dictionary, event: Dictionary) -> bool:
	# A sparse incident report is evidence, not replaceable latest-state health.
	# It still owns the same bounded queue occupancy, retries and expiration.
	if _has_performance_incidents(previous) or _has_performance_incidents(event): return false
	# A newer summary cannot replace unsent full detail, even when both carry
	# the diagnostic tier. Keep one latest snapshot per actual detail level.
	var previous_report := _payload_dictionary(_payload_dictionary(previous.get("payload")).get("reporting"))
	var event_report := _payload_dictionary(_payload_dictionary(event.get("payload")).get("reporting"))
	if str(previous_report.get("tier", "full")) != str(event_report.get("tier", "full")) or \
			str(previous_report.get("detail_level", "full")) != str(event_report.get("detail_level", "full")): return false
	return previous.event_name == event.event_name and previous.game_id == event.game_id and previous.session_id == event.session_id and previous.release_id == event.release_id and previous.tags.get("client_instance_id", "") == event.tags.get("client_instance_id", "")


func _snapshot_replacement(event: Dictionary, requeued := false) -> QueueReplacement:
	var replacement := QueueReplacement.new()
	if event.event_name != "gamewave.monitoring_snapshot": return replacement
	for queue in [_queue, _separate_queue]:
		for entry: QueueEntry in queue:
			if not _same_snapshot_scope(entry.event, event): continue
			if int(entry.event.monotonic_ms) > int(event.monotonic_ms) or requeued and int(entry.event.monotonic_ms) == int(event.monotonic_ms):
				replacement.stale = true
				replacement.entries.clear()
				replacement.bytes = 0
				return replacement
			replacement.entries.append(entry)
			replacement.bytes += entry.size
	return replacement


func _session_replacement(size: int) -> QueueReplacement:
	var replacement := QueueReplacement.new()
	replacement.eviction = true
	# At most the admitted queue is inspected. Only queued lower-priority
	# observations are replaceable; live leases, health and incident evidence
	# retain their original accounting. Refusal commits no part of this plan.
	for queue in [_queue, _separate_queue]:
		for entry: QueueEntry in queue:
			if _budget.pending_events - replacement.entries.size() + _legacy_queue.size() < max_queue_events \
					and _budget.pending_bytes - replacement.bytes + size <= _budget.configured_queue_bytes:
				return replacement
			if _is_session_entry(entry) or entry.event.event_name == "gamewave.monitoring_snapshot" or _has_performance_incidents(entry.event):
				continue
			replacement.entries.append(entry)
			replacement.bytes += entry.size
	return replacement


func _commit_queue_replacement(replacement: QueueReplacement, release_occupancy: bool) -> void:
	for entry: QueueEntry in replacement.entries:
		_queue.erase(entry)
		_separate_queue.erase(entry)
		if release_occupancy: _budget.release(entry.size)
		_budget.counters["overflow_events" if replacement.eviction else "coalesced_events"] += 1
		_stat_dropped += 1


func _coalesce_snapshot(event: Dictionary, requeued := false) -> bool:
	var replacement := _snapshot_replacement(event, requeued)
	if replacement.stale:
		_budget.counters.coalesced_events += 1
		_stat_dropped += 1
		return false
	# Retried batches already own their admission; retiring older queued entries
	# only releases those entries, never admits or charges the retry a second time.
	_commit_queue_replacement(replacement, true)
	return true


func _payload_dictionary(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


func _compact_summary(source: Dictionary) -> Dictionary:
	var result := {}
	for key: String in ["last", "p95", "max", "count", "window_size"]:
		if source.has(key): result[key] = source[key]
	return result


# Internal observer bridge; games do not supply or interpret these observations.
# Oversized built-in snapshots retain the existing queried summaries. Detailed
# records are optional observations, never authoritative gameplay data.
func _compact_fields(source: Dictionary, fields: Array) -> Dictionary:
	var result := {}
	for key: String in fields:
		if source.has(key): result[key] = source[key]
	return result


func _compact_snapshot(event: Dictionary) -> void:
	if _admission_expired(): return
	var original: Dictionary = event.payload
	var presentation := _payload_dictionary(original.get("presentation"))
	var frame := _compact_fields(presentation, ["interval_start_ms", "interval_end_ms", "interval_seconds", "frames", "hitches", "max_frame_gap_ms"])
	frame["frame_time_ms"] = _compact_summary(_payload_dictionary(presentation.get("frame_time_ms")))
	var frame_mean: Dictionary = _payload_dictionary(presentation.get("frame_time_ms"))
	if frame_mean.has("mean"): frame.frame_time_ms["mean"] = frame_mean.mean
	var delivery := _compact_fields(_monitoring_delivery_snapshot(), ["schema_version", "mode", "reason", "pending_bytes", "pending_events",
		"retry_batches", "overflow_events", "oversize_events", "expired_events", "coalesced_events", "suppressed_reports", "gameplay_paused_ms"])
	var compact := {"presentation": frame, "connections": {}, "sync_clock": {}, "telemetry_delivery": delivery}
	var credit := _payload_dictionary(original.get("delivery_credit"))
	if not credit.is_empty():
		var summary := _compact_fields(credit, ["inflight_bytes", "measured_peers", "unavailable_peers", "omitted_peers"])
		summary["omitted_peer_details"] = int(credit.get("measured_peers", 0)) + int(credit.get("unavailable_peers", 0))
		compact["delivery_credit"] = summary
	for id: String in ["default", "server"]:
		var source := _payload_dictionary(_payload_dictionary(original.get("connections")).get(id))
		if source.is_empty(): continue
		var network := _payload_dictionary(source.get("network"))
		var sync := _payload_dictionary(source.get("sync"))
		var net := _compact_fields(network, ["packet_loss_rate"])
		net["rtt_ms"] = _compact_summary(_payload_dictionary(network.get("rtt_ms")))
		var state := _compact_fields(sync, ["snapshots_received", "progress_age_ms", "stale_snapshots", "corrections", "visible_corrections", "authoritative_mismatches"])
		state["tick_lag"] = _compact_summary(_payload_dictionary(sync.get("tick_lag")))
		compact.connections[id] = {"network": net, "sync": state}
	var clock := _payload_dictionary(original.get("sync_clock"))
	compact.sync_clock = _compact_fields(clock, ["schema_version", "mode", "local_tick", "authority_tick", "predicted_tick", "tick_rate", "tick_status", "prediction_status", "prediction_enabled"])
	if clock.has("prediction_health"):
		var prediction_health := _compact_fields(_payload_dictionary(clock.prediction_health), ["reason", "history_expirations", "history_remaining_ms", "history_stopped_ms", "history_last_recovery_ms"])
		if not prediction_health.is_empty(): compact.sync_clock["prediction_health"] = prediction_health
	if original.has("link_health"): compact["link_health"] = original.link_health
	if original.has("reporting"):
		compact["reporting"] = _compact_fields(_payload_dictionary(original.reporting), ["schema_version", "tier"])
		compact.reporting.merge({"detail_level": "budget_summary", "omitted_sections": ["owner_motion", "lag", "execution", "performance", "transport", "delivery", "delivery_channels"]})
	compact.telemetry_delivery["compacted"] = true
	_budget.counters.compacted_snapshots += 1
	event.payload = compact
	# Trim repeated delivery metadata and optional tags before spending the
	# collector allowance on the worst incident evidence.
	_fit_snapshot_envelope(event)
	_compact_incidents(event, original)
	# Keep game-supplied performance aggregates whenever the stricter HTTP
	# envelope still fits. Business custom metrics use their separate log path.
	if original.has("performance"):
		compact["performance"] = original.performance
		if not _snapshot_fits(event):
			compact.erase("performance")
		elif compact.has("reporting"):
			compact.reporting.omitted_sections.erase("performance")
	_fit_snapshot_envelope(event)


func _snapshot_fits(event: Dictionary) -> bool:
	var separate := _routes_separately(str(event.event_name))
	var mobile_log := _uses_mobile_log(separate)
	var runtime_metadata := _uses_runtime_versions(separate)
	return EnvelopeCodec.event_bytes(event, mobile_log, runtime_metadata) + EnvelopeCodec.BATCH_ENVELOPE_BYTES <= _budget.max_batch_bytes and EnvelopeCodec.collector_payload_bytes(event.payload) <= MAX_EVENT_PAYLOAD_BYTES


# Size the complete envelope after projection. Repeated delivery diagnostics
# must not evict measured summaries or their original routing/client identity.
# Full counters remain available through stats(); this never grants upload credit.
func _fit_snapshot_envelope(event: Dictionary) -> void:
	if _snapshot_fits(event): return
	var original: Dictionary = event.payload.telemetry_delivery
	var delivery := {"compacted": true, "details_omitted": true}
	for key: String in ["schema_version", "mode", "reason", "oversize_events", "compacted_snapshots", "suppressed_reports"]:
		if original.has(key): delivery[key] = original[key]
	event.payload.telemetry_delivery = delivery
	if _snapshot_fits(event): return
	# Keep optional tags before repeated counters when the envelope is tighter.
	# The explicit compaction markers are the minimum diagnostic projection.
	delivery.clear()
	delivery.merge({"compacted": true, "details_omitted": true})
	if _snapshot_fits(event): return
	# Arbitrarily large optional tags can consume the entire body allowance.
	# Keep the client key used for query grouping and snapshot replacement; never
	# truncate game/release/session/event IDs or numerical sample values to fit.
	var tags: Dictionary = event.tags
	var keys := tags.keys()
	keys.reverse()
	for key: String in keys:
		if _admission_expired(): return
		if key == "client_instance_id": continue
		tags.erase(key)
		delivery["omitted_tags"] = int(delivery.get("omitted_tags", 0)) + 1
		if _snapshot_fits(event): return
	# A mandatory envelope exceeding the hard cap remains an explicit oversize rejection
	# in _submit. No queue bytes or network tokens have been admitted yet.


# Passive snapshot field only: preserve the worst incident before optional work
# histograms. Bound trimming even for malformed caller-supplied snapshot fields.
func _compact_incidents(event: Dictionary, original: Dictionary) -> void:
	var source := _payload_dictionary(original.get("performance_incidents"))
	if source.is_empty(): return
	var compact: Dictionary = event.payload
	var omitted: Array = compact.get("reporting", {}).get("omitted_sections", [])
	if not source.get("records") is Array or source.records.size() > 2:
		omitted.append("performance_incidents")
		return
	for row: Variant in source.records:
		if not row is Dictionary or not row.get("stage_us") is Dictionary or row.stage_us.size() > 8:
			omitted.append("performance_incidents")
			return
	var incidents := source.duplicate(true)
	# The schema/kind defines these fixed units/scope. Spend the constrained
	# envelope on actual stage evidence rather than repeated descriptors/zeros.
	incidents.erase("measurement")
	incidents.erase("stage_scope")
	for row: Dictionary in incidents.records:
		for field: String in ["omitted_stage_labels", "untracked_stage_observations"]:
			if int(row.get(field, 0)) == 0: row.erase(field)
	compact["performance_incidents"] = incidents
	while not _snapshot_fits(event):
		if _admission_expired(): return
		var trimmed := false
		for index in range(incidents.records.size() - 1, -1, -1):
			var row: Dictionary = incidents.records[index]
			if row.stage_us.size() <= 1: continue
			row.stage_us.erase(row.stage_us.keys().back())
			row["omitted_stage_labels"] = int(row.get("omitted_stage_labels", 0)) + 1
			trimmed = true
			break
		if trimmed: continue
		if incidents.records.size() == 1 and not incidents.records[0].stage_us.is_empty():
			var last: Dictionary = incidents.records[0]
			last.stage_us.clear()
			last["omitted_stage_labels"] = int(last.get("omitted_stage_labels", 0)) + 1
			continue
		if incidents.records.is_empty():
			compact.erase("performance_incidents")
			omitted.append("performance_incidents")
			return
		incidents.records.pop_back()
		incidents["omitted_records"] = int(incidents.get("omitted_records", 0)) + 1


func _begin_gameplay_pressure() -> void:
	if _closed: return
	_budget.begin_gameplay(Time.get_ticks_msec())
	# A new gameplay owner may inherit an existing error backlog. Retire only
	# queued bulk errors, never a live lease, custom event or incident report.
	for queue in [_queue, _separate_queue]:
		for index in range(queue.size() - 1, -1, -1):
			if _budget.pending_bytes <= maxi(0, _budget.configured_queue_bytes * 3 / 4 - HEALTH_QUEUE_RESERVE_BYTES) and _budget.pending_events + _legacy_queue.size() < max_queue_events: break
			if queue[index].event.event_name == "gamewave.client_error": _drop_entry(queue.pop_at(index), "overflow_events")

func _observe_gameplay_pressure(rtt_ms: float, loss: float, buffered: int) -> void:
	if not _closed: _budget.observe_pressure(Time.get_ticks_msec(), rtt_ms, loss, buffered)

func _observe_gameplay_uplink(rtt_ms: float, loss: float, buffered: int,
		outbound_bytes_per_second: float, backlog_ticks: int, probe_timeout: float) -> void:
	if not _closed: _budget.observe_pressure(Time.get_ticks_msec(), rtt_ms, loss, buffered,
		outbound_bytes_per_second, backlog_ticks, probe_timeout)

func _retire_gameplay_pressure() -> void:
	_budget.retire_pressure(Time.get_ticks_msec())

func _monitoring_report_allowed() -> bool:
	var full := _budget.pending_events + _legacy_queue.size() >= max_queue_events
	var allowed := not _closed and not full and _work.health_remaining() >= 1000 and _budget.report_allowed(Time.get_ticks_msec())
	if not allowed: _budget.counters.suppressed_reports += 1
	return allowed

func _monitoring_collection_usec(elapsed: int) -> void:
	_work.time_remaining()
	_work.charge(elapsed)
	_budget.counters.collection_usec += elapsed
	_budget.counters.max_collection_usec = maxi(_budget.counters.max_collection_usec, elapsed)

func _monitoring_delivery_snapshot() -> Dictionary:
	var result := _budget.snapshot(Time.get_ticks_msec())
	result["overflow_events"] += _capacity_refused_events
	result["cpu_rejected_events"] = _cpu_rejected_events
	result["max_charged_work_usec"] = _work.maximum_usec
	return result


func _is_retryable(result: SdkDataResult) -> bool:
	if str(result.error.code) == "TELEMETRY_REDIRECT_REJECTED": return false
	var status_code := int(result.status_code)
	return status_code == 0 or status_code == 408 or status_code == 409 or status_code == 429 or status_code >= 500


## Equal jitter keeps independent clients apart even at the cap. A new report,
## flush, or repeated provider configuration never resets an auth-failure streak.
func _auth_retry_deadline(separate: bool) -> int:
	var failures := mini(AUTH_BACKOFF_MAX_STEP, (_separate_auth_failures if separate else _auth_failures) + 1)
	if separate:
		_separate_auth_failures = failures
	else:
		_auth_failures = failures
	var ceiling := mini(AUTH_BACKOFF_CAP_MS, AUTH_BACKOFF_BASE_MS * (1 << (failures - 1)))
	return Time.get_ticks_msec() + _auth_random.randi_range(ceiling >> 1, ceiling)


func _is_auth_pending(result: SdkDataResult) -> bool:
	var code := str(result.error.code)
	if code == "TELEMETRY_AUTH_REQUIRED" or code == "TELEMETRY_TOKEN_MISSING":
		return true
	# The ingest endpoint answers an expired or revoked credential with 401: the
	# batch stays queued for a renewal instead of being dropped, which is what a
	# match longer than the token lifetime (10 minutes) needs.
	return int(result.status_code) == 401


## The second destination drains independently: its own queue, its own retry
## backoff and its own auth-pending handling. Both spend the shared upload budget.
func _schedule_separate_drain() -> void:
	if _closed or _separate_scheduled or _separate_draining or _budget.busy or not _supports_separate_batch_provider() or _separate_queue.is_empty():
		return
	_arm_drain(true, _route_wake_ms(true, Time.get_ticks_msec()))


func _on_separate_retry_timer() -> void:
	_separate_scheduled = false
	_schedule_separate_drain()


func _drain_separate_deferred() -> void:
	_separate_scheduled = false
	if _closed or _separate_draining or _separate_queue.is_empty() or not _supports_separate_batch_provider():
		return
	var result: SdkDataResult = await _drain_batch(true)
	if not _separate_queue.is_empty():
		if not result.ok and result.error.code == "TELEMETRY_RETRY_PENDING":
			_arm_drain(true, maxi(Time.get_ticks_msec() + 1, int(result.error.details.get("retry_at_ms", Time.get_ticks_msec() + 10))))
		else: _schedule_separate_drain()


func _notify_separate_auth_required() -> void:
	if _separate_auth_required_signalled:
		return
	_separate_auth_required_signalled = true
	auth_required.emit()


func _provider_is_host_owned(provider: Variant) -> bool:
	if not is_instance_valid(provider) or not provider.has_method("uses_host_supplied_credential"):
		return false
	return bool(provider.call("uses_host_supplied_credential"))


## Signal at most once per pending streak so owners can renew without a storm.
func _notify_auth_required() -> void:
	if _auth_required_signalled:
		return
	_auth_required_signalled = true
	auth_required.emit()


func _flush_result(status: String) -> Dictionary:
	var result := stats()
	result.status = status
	return result


func _cancel_flush(operation: Pending) -> void:
	# The owner already detached this retired slot. Never clear a newer slot
	# installed by synchronous completion observers.
	if operation != null:
		operation.complete(Result.failure("CONNECTION_CANCELLED", "Telemetry flush was cancelled", 409))


func _supports_batch_provider() -> bool:
	return is_instance_valid(_provider) and _provider.has_method("submit_batch")


func _uses_mobile_log(separate: bool) -> bool:
	if not separate: return false
	var provider: Variant = _separate_provider
	return provider is PlaywaveTelemetryClient and is_instance_valid(provider) and provider.uses_mobile_log()


func _uses_runtime_versions(separate: bool) -> bool:
	if not separate: return false
	var provider: Variant = _separate_provider
	return provider is PlaywaveTelemetryClient and is_instance_valid(provider) and provider.uses_runtime_versions()


func _supports_separate_batch_provider() -> bool:
	return is_instance_valid(_separate_provider) and _separate_provider.has_method("submit_batch")


func _uses_separate_http() -> bool:
	return _separate_provider is PlaywaveTelemetryClient


# Only the original Web port inherits the launch declaration. After a
# replacement, a port must advertise its own capability or be the exact
# provider bound by the controlled host. Never use this value for attribution.
func _web_lifecycle_source(launch_source: Variant, host_provider: Variant) -> Variant:
	if not is_instance_valid(_separate_provider): return null
	if _separate_provider.has_method("get_lifecycle_context"):
		var generation := _separate_provider_generation
		var context: Variant = _separate_provider.get_lifecycle_context()
		if _closed or generation != _separate_provider_generation: return null
		return context.get("entry_source") if context is Dictionary else null
	if host_provider != null:
		return launch_source if _separate_provider == host_provider else null
	return launch_source if _separate_provider_generation == 1 else null


# Match bounded name validation and strip_edges() normalization before choosing
# work budgets. Keep exact names and short ordinary names allocation-free.
func _is_health_event_name(value: Variant) -> bool:
	if not (value is String or value is StringName): return false
	if value == "gamewave.monitoring_snapshot": return true
	var name: String = value if value is String else str(value)
	return name.length() >= "gamewave.monitoring_snapshot".length() and name.length() <= 256 and name.strip_edges() == "gamewave.monitoring_snapshot"


func _on_event(event: Dictionary) -> void:
	if _closed: return
	var name: Variant = event.get("type", "")
	if (_work.health_remaining() if _is_health_event_name(name) else _work.remaining()) == 0: return
	var raw: Variant = event.get("properties", {})
	if not raw is Dictionary or not (name is String or name is StringName) or str(name).length() > 256: return
	var properties := {}
	var visited := 0
	for key in raw:
		if visited >= MAX_PAYLOAD_FIELDS: break
		visited += 1
		properties[key] = raw[key]
	properties["context"] = event.get("context", {})
	properties["sequence"] = event.get("sequence", 0)
	await emit(str(name), properties)


func _normalize_event(raw: Dictionary, captured_scope: ClientErrorCapture.Scope = null) -> Dictionary:
	if _admission_expired():
		_cpu_preparation_rejected_events += 1
		return {}
	if raw.has("event_id") and not (raw.event_id is String or raw.event_id is StringName): return {}
	for key: String in OPTIONAL_NUMBER_FIELDS:
		if not raw.has(key): continue
		var number: Variant = raw[key]
		if not (number is int or number is float): return {}
		if number is float and (not is_finite(number) or absf(number) > 9007199254740991.0): return {}
	var context := _current_context() if captured_scope == null else captured_scope.to_context()
	var event_name := str(raw.get("event_name", raw.get("type", raw.get("name", "")))).strip_edges()
	if event_name == "":
		return {}
	var work := SanitizeBudget.new()
	work.deadline_usec = _admission_deadline_usec
	work.byte_limit = _work.payload_bytes
	# Generic events retain their configured traversal allowance independently
	# of the HTTP body cap. Snapshots use the bounded full-metric cap below.
	work.remaining = _budget.payload_visit_limit
	var source := _payload_from(raw, event_name == "gamewave.monitoring_snapshot")
	if event_name == "gamewave.monitoring_snapshot":
		# Full bounded performance families can exceed the generic event visit
		# allowance while still fitting the collector. Keep a finite 8192 cap.
		work.remaining = maxi(work.remaining, 8192)
		# Spend the traversal allowance on the always-queried scalar summaries
		# before optional traces. JSON object ordering has no wire semantics.
		if source.get("connections") is Dictionary:
			var links: Dictionary = source.connections
			var first := {}
			for id: String in ["default", "server"]:
				if links.has(id): first[id] = links[id]
			for id in links:
				if first.size() >= MAX_PAYLOAD_FIELDS: break
				if not first.has(id): first[id] = links[id]
			if first.size() < links.size(): work.truncated = true
			source["connections"] = first
		var ordered := {}
		for key: String in ["delivery_credit", "presentation", "sync_clock", "link_health", "reporting", "telemetry_delivery", "performance_incidents", "connections"]:
			if source.has(key): ordered[key] = source[key]
		for key in source:
			if not ordered.has(key): ordered[key] = source[key]
		source = ordered
	var payload: Variant = _sanitize_payload(source, 0, work)
	if work.exhausted and not (event_name == "gamewave.monitoring_snapshot" and work.size_exhausted):
		_cpu_preparation_rejected_events += 1
		return {}
	if work.size_exhausted: work.truncated = true
	if work.truncated: _budget.counters.sanitization_truncated_events += 1
	if _admission_expired():
		_cpu_preparation_rejected_events += 1
		return {}
	# Resolve optional identity fields once before allocating the envelope. A
	# sanitization deadline also bounds this metadata stage, not only payloads.
	var sources: Array = [raw, raw.get("tags"), context]
	var game_id := _first_string(sources, "game_id")
	var release_id := _first_string(sources, "release_id")
	var session_id := _first_string(sources, "session_id")
	if session_id.is_empty(): session_id = _first_string(sources, "game_session_id")
	if _admission_expired():
		_cpu_preparation_rejected_events += 1
		return {}
	var event_id := str(raw.get("event_id", _next_event_id()))
	# These metadata helpers already return strings. Check their limits before
	# envelope allocation, without a temporary field-name array or reconversion.
	if event_id.length() > 4096 or game_id.length() > 4096 or release_id.length() > 4096 or session_id.length() > 4096:
		return {}
	var tags := _merge_tags(raw, context)
	var event := {
		"event_id": event_id,
		"schema_version": int(raw.get("schema_version", DEFAULT_SCHEMA_VERSION)),
		"source_role": DEFAULT_SOURCE_ROLE,
		"event_name": event_name,
		"timestamp_ms": int(raw.get("timestamp_ms", int(Time.get_unix_time_from_system() * 1000.0))),
		"monotonic_ms": int(raw.get("monotonic_ms", Time.get_ticks_msec())),
		"game_id": game_id,
		"session_id": session_id,
		"release_id": release_id,
		"tags": tags if tags.is_empty() else _sanitize_tags(tags),
		"payload": payload,
	}
	if _entry_context == null and not _entry_context_retired and context.has("entry_context"):
		_receive_entry_context(context)
	_update_entry_context_subject()
	var entry_snapshot: EntryContextSnapshot.Snapshot = _entry_context
	if entry_snapshot != null:
		var subject := str(_current_context().get("player_id", ""))
		if subject == _entry_context_subject \
				and (_entry_context_game.is_empty() or event.game_id == _entry_context_game) \
				and (_entry_context_release.is_empty() or event.release_id == _entry_context_release):
			event["entry_context"] = entry_snapshot.to_wire()
	return event


func _admission_expired() -> bool:
	return _admission_deadline_usec > 0 and Time.get_ticks_usec() >= _admission_deadline_usec


func _payload_from(raw: Dictionary, writable := false) -> Dictionary:
	if raw.get("payload", null) is Dictionary:
		# The synchronous sanitizer always creates detached output. Snapshot
		# reordering, severity overrides and truncated roots still take a copy.
		if not writable and raw.payload.size() <= MAX_PAYLOAD_FIELDS and raw.get("level") not in PAYLOAD_LOG_LEVELS:
			return raw.payload
		var payload := {}
		for key in raw.payload:
			if payload.size() >= MAX_PAYLOAD_FIELDS: break
			payload[key] = raw.payload[key]
		# Ingest services have their own envelope severity. Keep the SDK's event
		# severity inside the accepted payload so CLI filters can distinguish it.
		if raw.get("level") in PAYLOAD_LOG_LEVELS:
			payload["log_level"] = raw.level
		return payload
	var payload := {}
	var visited := 0
	for key in raw:
		if visited >= MAX_PAYLOAD_FIELDS: break
		visited += 1
		if not (key is String or key is StringName): continue
		var name := str(key)
		if RESERVED_KEYS.has(name):
			continue
		payload[name] = raw[key]
	return payload


func _merge_tags(raw: Dictionary, context: Dictionary) -> Dictionary:
	var result := {}
	# Context tags are the session-wide baseline (build id, tenant, ...); per-event
	# tags are merged on top so a caller can override a single event.
	var context_tags: Variant = context.get("tags")
	if context_tags is Dictionary:
		var visited := 0
		for key in context_tags:
			if visited >= 16: break
			visited += 1
			if not (key is String or key is StringName): continue
			result[str(key)] = context_tags[key]
	var raw_tags: Variant = raw.get("tags")
	if raw_tags is Dictionary:
		var visited := 0
		for key in raw_tags:
			if visited >= 16: break
			visited += 1
			if not (key is String or key is StringName): continue
			result[str(key)] = raw_tags[key]
	if raw_tags is Dictionary and raw_tags.has("client_instance_id"): result["client_instance_id"] = raw_tags.client_instance_id
	elif context_tags is Dictionary and context_tags.has("client_instance_id"): result["client_instance_id"] = context_tags.client_instance_id
	for key in ["environment", "region", "mode"]:
		if raw.has(key):
			result[key] = raw[key]
		elif context.has(key):
			result[key] = context[key]
	return result


func _sanitize_tags(values: Dictionary) -> Dictionary:
	var result := {}
	# Preserve the anonymous observer label inside the existing 16-tag budget.
	if values.has("client_instance_id"):
		var observer: Variant = values["client_instance_id"]
		if observer is String or observer is StringName or observer is int or observer is float or observer is bool:
			result["client_instance_id"] = str(observer).substr(0, MAX_STRING_LENGTH)
	var visited := 0
	for key in values:
		visited += 1
		if visited > 64: break
		if result.size() >= 16:
			break
		var name := str(key).substr(0, 64)
		if name == "client_instance_id":
			continue
		if _key_info_for(name).sensitive:
			continue
		var value: Variant = values[key]
		if value is String or value is StringName or value is int or value is float or value is bool:
			result[name] = str(value).substr(0, MAX_STRING_LENGTH)
	return result


func _sanitize_payload(value: Variant, depth: int, work: SanitizeBudget = null) -> Variant:
	if work == null: work = SanitizeBudget.new()
	return work.sanitize(value, depth, self)


# Labels and the redaction policy are immutable. Storage stays bounded; a cache
# miss always computes the same facts, including when capacity has been reached.
func _key_info_for(key: String) -> KeyInfo:
	var cached: KeyInfo = _key_info.get(key)
	if cached != null: return cached
	var sensitive := _is_sensitive_key(key)
	var info := KeyInfo.new(sensitive, 0 if sensitive else EnvelopeCodec.value_bytes(key))
	if not _closed and key.length() <= 128 and _key_info.size() < MAX_CACHED_KEYS:
		_key_info[key] = info
	return info


func _is_sensitive_key(key: String) -> bool:
	var normalized := key.to_lower()
	for part in SENSITIVE_KEY_PARTS:
		if normalized.contains(part):
			return true
	return false


func _current_context() -> Dictionary:
	# Internal consumers read only; context() still returns a deep detached copy.
	if not _context_provider.is_valid() and _context.size() <= MAX_PAYLOAD_FIELDS:
		return _context
	var result := {}
	for key in _context:
		if result.size() >= MAX_PAYLOAD_FIELDS: break
		result[key] = _context[key]
	if _context_provider.is_valid():
		var provided: Variant = _context_provider.call()
		if provided is Dictionary:
			var visited := 0
			for key in provided:
				if visited >= MAX_PAYLOAD_FIELDS: break
				visited += 1
				result[key] = provided[key]
	return result


func _session_id(raw: Dictionary, context: Dictionary) -> String:
	var session := _first_string([raw, raw.get("tags", {}), context], "session_id")
	if session != "":
		return session
	return _first_string([raw, raw.get("tags", {}), context], "game_session_id")


func _first_string(sources: Array, key: String) -> String:
	for source in sources:
		if source is Dictionary:
			var value: Variant = source.get(key)
			if value is String and not value.is_empty(): return value
			if value is StringName and not value.is_empty(): return str(value)
	return ""


func _next_event_id() -> String:
	_event_sequence += 1
	return "platform-" + str(Time.get_ticks_msec()) + _event_id_middle + str(_event_sequence)


func _record_event(event_name: String, properties: Dictionary) -> Dictionary:
	var available := _work.health_remaining() if _is_health_event_name(event_name) else _work.remaining()
	if available == 0 or event_name.length() > 256:
		_cpu_preparation_rejected_events += 1
		return {}
	var started := Time.get_ticks_usec()
	var work := SanitizeBudget.new()
	work.deadline_usec = started + available
	var normalized: Variant = _sanitize_payload(properties, 0, work)
	_work.finish(started)
	if work.exhausted or not normalized is Dictionary:
		_cpu_preparation_rejected_events += 1
		return {}
	var event: Dictionary = normalized
	event["event_name"] = event_name
	var size := work.json_bytes + event_name.to_utf8_buffer().size() * 6 + 64
	if size > 65536: return {}
	buffered_events.append(event)
	_buffered_sizes.append(size)
	_buffered_bytes += size
	while buffered_events.size() > max_buffered_events or _buffered_bytes > 65536:
		buffered_events.pop_front()
		_buffered_bytes -= _buffered_sizes.pop_front()
	event_recorded.emit(event.duplicate(true))
	return event


# Lossless bounded copies for legacy adapters. Local observations retain their
# separate redaction/truncation policy; accepted adapter values stay unchanged.
func _check_adapter_properties(value: Variant, depth: int, work: SanitizeBudget) -> void:
	if work.exhausted: return
	if depth > MAX_PAYLOAD_DEPTH or work.remaining <= 0 or work.json_bytes > work.byte_limit or Time.get_ticks_usec() >= work.deadline_usec:
		work.exhausted = true
		return
	work.remaining -= 1
	if value is Dictionary:
		if value.size() > MAX_PAYLOAD_FIELDS:
			work.exhausted = true
			return
		work.json_bytes += 2
		for key in value:
			if not (key is String or key is StringName) or str(key).length() > 128:
				work.exhausted = true
				return
			work.json_bytes += EnvelopeCodec.value_bytes(str(key)) + 2
			_check_adapter_properties(value[key], depth + 1, work)
			if work.exhausted: return
		return
	if value is Array:
		if value.size() > 64:
			work.exhausted = true
			return
		work.json_bytes += 2
		for item in value:
			_check_adapter_properties(item, depth + 1, work)
			work.json_bytes += 1
			if work.exhausted: return
		return
	if value is String or value is StringName:
		if str(value).length() > 4096:
			work.exhausted = true
			return
	elif not (value == null or value is bool or value is int or value is float) or value is float and not is_finite(value):
		work.exhausted = true
		return
	work.json_bytes += EnvelopeCodec.value_bytes(value)
	if work.json_bytes > work.byte_limit: work.exhausted = true
