class_name PlatformTelemetry
extends RefCounted

const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const Requests := preload("res://addons/gamewave_sdk/platform/services/common/provider_requests.gd")
const ClientErrorCapture := preload("res://addons/gamewave_sdk/platform/diagnostics/client_error_capture.gd")
const ClientErrorReporter := preload("res://addons/gamewave_sdk/platform/diagnostics/client_error_reporter.gd")
const EnvelopeCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/telemetry_envelope_codec.gd")
const BizEvents := preload("client_biz_events.gd")
const PlaytimeDiagnostics := preload("playtime_diagnostics.gd")
const EventEncoder := preload("event_encoder.gd")
const SnapshotCodec := preload("snapshot_codec.gd")
const Pending := preload("res://addons/gamewave_sdk/platform/contracts/common/pending_request.gd")
const RetryAfter := preload("res://addons/gamewave_sdk/platform/contracts/common/retry_after.gd")
signal event_recorded(event: Dictionary)
## Raised when a batch could not be sent because the credential is missing or
## expired. This observation must not initiate gameplay credential recovery.
signal auth_required

## Internal admission receipt owns its newly constructed scalar payload. No caller
## payload needs to be detached, and every invocation retains a fresh result.
class AdmissionReceipt extends SdkDataResult:
	const COUNTS := {"accepted": 0, "rejected": 1, "filtered": 0, "queued": 0}
	var _retryable_admission: bool
	var _cpu_refusal: bool
	# Only the normalization path needs these, and sets them before each use.
	var _measured_payload_bytes: int
	var _allow_small_snapshot: bool
	# Exact number of shader_warmup records admitted inside a monitoring_snapshot
	# event (-1 when the submission did not admit a monitoring_snapshot).
	var _admitted_shader_warmup_count := -1
	var _measure_nested := false
	var _flat_worker_payload := false
	func _init(queued: int) -> void:
		# Native bulk assignment copies scalar counts into this result's map.
		# No result or caller-mutable payload is shared between submissions.
		data.assign(COUNTS)
		data["queued"] = queued

# Only negotiated shutdown creates this tracker. An empty queue or an
# aggregate count cannot prove that a particular tail survived filtering.
class ExitDelivery extends RefCounted:
	var pending: Dictionary[String, bool] = {}
	var mobile_pending: Dictionary[String, bool] = {}
	var stopped := false
	var stop_required: bool
	var startup_full_frame := -1
	var waiting_bytes := 0
	var deadline_ms: int

	func _init(deadline: int, require_stop := true) -> void:
		deadline_ms = deadline
		stop_required = require_stop

	func expired() -> bool:
		return Time.get_ticks_msec() >= deadline_ms

	func expect(event: Dictionary, mobile := false) -> void:
		pending[event.event_id] = true
		if mobile: mobile_pending[event.event_id] = true
		if event.event_name == "gamewave.client_lifecycle":
			stop_required = true
			if event.payload.action == "stopped": stopped = true

	func unexpect(event_id: String) -> void:
		pending.erase(event_id)
		mobile_pending.erase(event_id)

	func confirm(entries: Array[QueueEntry], counts: Dictionary) -> void:
		# A partial batch receipt cannot identify which IDs were accepted.
		if counts.get("rejected", 0) != 0:
			return
		for entry in entries:
			pending.erase(entry.event.event_id)
			mobile_pending.erase(entry.event.event_id)

	func drained() -> bool:
		return (not stop_required or stopped) and pending.is_empty()

## Internal immutable key facts; input values and delivery eligibility are not cached.
class KeyInfo extends RefCounted:
	var sensitive: bool
	var encoded_bytes: int
	func _init(blocked: bool, size: int) -> void:
		sensitive = blocked
		encoded_bytes = size

## Internal single-use evidence from one successful request to the same provider.
class ExitBatchReceipt extends RefCounted:
	var destination: String
	var valid_until_ms: int
	var target_bytes: int
	func _init(url: String, received: int, body_bytes: int, elapsed_ms: int, floor_bytes := 1024) -> void:
		destination = url
		valid_until_ms = received + 15000
		# Estimate throughput for a 2.5 s target without letting high RTT on a
		# small non-degraded batch (e.g. a 1-event session batch) shrink below
		# floor_bytes when the request itself completed within 2.5 s.
		var scaled := int(float(body_bytes) * 2500.0 / float(maxi(1, elapsed_ms)))
		if elapsed_ms <= 2500 and body_bytes < floor_bytes:
			scaled = maxi(scaled, floor_bytes)
		target_bytes = clampi(scaled, 1024, 32768)

## Internal single-use durable persistence evidence from the host during exit.
class ExitHandoffReceipt extends RefCounted:
	var destination: String
	var valid_until_ms: int
	func _init(url: String, received: int) -> void:
		destination = url
		valid_until_ms = received + 15000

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
const MAX_DISPATCHES_PER_FRAME := 8
# Exact wire limit for retaining a completed ordinary record after its cutoff.
const MAX_DEFERRED_BYTES := 8192
const MAX_CAPTURE_FIELDS := 16
# A signed business header still incurs channel and owner callbacks, exact
# sizing and route scheduling. A scalar burst's 150 us floor was too short.
const BUSINESS_CAPTURE_USEC := 500
const MAX_SCALAR_FIELDS := 8
const MAX_SCALAR_CHARS := 256
const RETRY_FLOOR_MS := 5000
const DEFAULT_FLUSH_TIMEOUT_SECONDS := 2.0
## Per-destination auth failures share a capped, randomized cooldown. Keeping
## this separate from event retry counts preserves reports during renewal.
const AUTH_BACKOFF_BASE_MS := 1000
const AUTH_BACKOFF_CAP_MS := 30000
const AUTH_BACKOFF_MAX_STEP := 6
## Independent collector limit for one normalized payload, excluding its envelope.
const MAX_EVENT_PAYLOAD_BYTES := SnapshotCodec.MAX_EVENT_PAYLOAD_BYTES
## Routine HTTP batches prefer a small body; a legal larger first event sends alone.
const PREFERRED_BATCH_BYTES := 1024
## Sparse session observations share one small body without bypassing upload credit.
const SESSION_BATCH_BYTES := 4096
## Independently negotiated contiguous playtime segments.
const EFFECTIVE_EVENT := "gamewave.effective_playtime"
## Maximum time since original admission, including repeated gameplay upload pauses.
const _PLAYTIME_RESIDENCE_MS := 60 * 60 * 1000
## Final SDK failures and post-frame errors require a capable independent route.
const START_RESULT := "common_app_gamestart_status"
## Final SDK in-game loading result after platform started and before first playable frame.
const LOAD_RESULT := "common_app_gameload_status"
## A single SDK-owned failure after the playable draw.
const GAMEPLAY_ERROR := "common_app_gameplay_error"
const _RUNTIME_EVENTS := [START_RESULT, LOAD_RESULT, GAMEPLAY_ERROR]
const _SNAPSHOT_EVENT := "gamewave.monitoring_snapshot"
## Session-scoped records share the account fence regardless of priority.
const SESSION_EVENT_NAMES := ["gamewave.playtime", "gamewave.client_lifecycle", EFFECTIVE_EVENT] + _RUNTIME_EVENTS
## Default events routed to the standalone telemetry host when no explicit
## destination list has been configured by the host/game.
const DEFAULT_SEPARATE_HOST_EVENT_NAMES := ["gamewave.monitoring_snapshot", "gamewave.client_error", "gamewave.webrtc_health", "gamewave.sync_health", BizEvents.EVENT] + SESSION_EVENT_NAMES
## Internal records protected from bulk-log admission shortcuts.
const PRIORITY_EVENT_NAMES := SESSION_EVENT_NAMES + [_SNAPSHOT_EVENT]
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
var max_batch_events := DEFAULT_MAX_BATCH_EVENTS:
	set(value): max_batch_events = clampi(value, 1, MAX_BATCH_EVENTS_LIMIT)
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
var _separate_host_defaults_applied: Array = []
var _separate_host_explicit := false
var max_buffered_events := 128
var buffered_events: Array = []
var _buffered_sizes: Array[int] = []
var _buffered_bytes := 0

var _in_flight_events := 0
var _separate_in_flight_events := 0
var _auth_random := RandomNumberGenerator.new()
var _auth_failures := 0
var _separate_auth_failures := 0
# A successful receipt may relax grouping on this route only, never pacing.
const _FAST_RECEIPT_MS := 200
const _FAST_RECEIPT_VALID_MS := 15000
var _fast_until_ms := 0
var _separate_fast_until_ms := 0
var _fast_destination := ""
var _separate_fast_destination := ""
var _exit_receipt: ExitBatchReceipt
var _separate_exit_receipt: ExitBatchReceipt
var _exit_handoff: ExitHandoffReceipt
var _separate_exit_handoff: ExitHandoffReceipt
var _exit_direct_degraded_generation := -1
var _exit_direct_degraded_destination := ""
var _separate_exit_direct_degraded_generation := -1
var _separate_exit_direct_degraded_destination := ""
var _exit_direct_body_capped_generation := -1
var _exit_direct_body_capped_destination := ""
var _separate_exit_direct_body_capped_generation := -1
var _separate_exit_direct_body_capped_destination := ""
var _host_exit_background_deadline_ms := 0
var _in_flight_critical := false
var _legacy_flush_pending := false
# Size of the SDK observer's single deferred timer, used only as a wake
# condition. Actual admission always re-encodes and checks both limits.
var _deferred_interval_bytes := 0
var _capacity_drain_at := -1
var _legacy_flushing := false
var _legacy_flush_deadline_ms := 0
var _next_expiry_warning_ms := 0
var _reported_expiries := 0
var _provider_generation := 0
var _separate_provider_generation := 0
var _provider: Variant
var _separate_provider: Variant
var _requests := Requests.new()
var _client: PlatformClient
var _lifecycle_route_supported: Callable
var _session_route_supported: Callable
var _runtime_channel_provider: Callable
var _play_session_validator: Callable
var _launch_channel := "public"
# Only a failed business batch delays subsequent business selection.
var _business_wake_ms := 0
var _business_only_provider := false
var _channel_generation := 0
var _events: RefCounted
var _flush_operation: RefCounted
var _exit_delivery: ExitDelivery

# A host exit can join a flush while its second destination is still pending.
class BatchFlush extends Pending:
	var failed_routes: Dictionary[bool, SdkDataResult] = {}
	var capacity_only := false
	var legacy_covers_emits := false

## Internal binding for deferred observations. Direct admissions still
## follow compatible provider replacements.
class ObservationRoute extends RefCounted:
	# A context callback can end retries during normalization. This gate
	# affects only new admissions, never delivery of an accepted prefix.
	var admission_open := true
	var business_valid: Callable
	# Only the first synchronous submission sees the validated input.
	# Delivery keeps the route and its fence, never a second payload.
	var business_input: BizEvents.Prepared
	var business_generation: Variant
	var require_business_proof := false
	var service: int
	var provider: int
	var channel: int
	var identity: int
	var owner: String
	var destination: String
	func _init(telemetry: PlatformTelemetry) -> void:
		service = telemetry.get_instance_id()
		provider = telemetry._separate_provider_generation
		channel = telemetry._channel_generation
		identity = telemetry._entry_identity_generation
		owner = telemetry._playtime_owner()
		destination = telemetry._http_destination(telemetry._separate_provider)
	func current(telemetry: PlatformTelemetry) -> bool:
		return service == telemetry.get_instance_id() and not telemetry._closed \
			and provider == telemetry._separate_provider_generation \
			and channel == telemetry._channel_generation and identity == telemetry._entry_identity_generation \
			and destination == telemetry._http_destination(telemetry._separate_provider)

## Internal continuation for one SDK playtime, startup or exit observation. Never
## retain arbitrary provider dictionaries, credentials or nested payloads.
class TimerPreparation extends RefCounted:
	var context: Dictionary
	var captured := false
	var dynamic_context: bool
	var startup := false
	var boundary := false
	var direct_exit := false
	# A settled native stop can precede the request that owns the exit.
	var gameplay_stop_frame := -1
	var allow_span_turn := false
	var waiting_bytes := 0
	var revision: int
	var entry_generation: int

	# A timer may wait behind another observation without a first read.
	func _init(telemetry: PlatformTelemetry, during_startup := false, exit_boundary := false) -> void:
		startup = during_startup
		boundary = exit_boundary
		dynamic_context = telemetry._context_provider.is_valid()
		revision = telemetry._startup_context_revision if startup else telemetry._context_revision
		entry_generation = telemetry._entry_context_generation
		# Cleanup clears the connection before the last admission turn.
		# Only the original, bounded labels may cross that single write.
		if boundary and not dynamic_context and (telemetry._context.get("session_id", "") != "" \
				or telemetry._context.get("release_id", "") != ""):
			capture(telemetry._context)

	func current(telemetry: PlatformTelemetry) -> bool:
		var current_revision := telemetry._startup_context_revision if startup else telemetry._context_revision
		# The startup revision skips initial channel publication. The
		# connection clear marker always uses the full context revision.
		var cleared := boundary and captured and current_revision == revision + 1 \
			and telemetry._connection_clear_revision == telemetry._context_revision
		return (revision == current_revision or cleared) and entry_generation == telemetry._entry_context_generation \
			and (not dynamic_context or telemetry._context_provider.is_valid())

	# Closing publishes lifecycle metadata even when there is no new
	# connection. Compare the timer's attribution only on a context write.
	static func same_attribution(previous: Dictionary, next: Dictionary, startup_observation := false, clearing := false) -> bool:
		for key: String in ["session_id", "game_session_id", "player_id", "game_id", "release_id", "channel",
				"environment", "region", "mode", "tags", "entry_context", "app_context"]:
			if clearing and key in ["session_id", "release_id"] and next.get(key, "") == "": continue
			# Initialization can publish the default channel one frame
			# later. The launch already requires a live public route.
			if startup_observation and key == "channel" and previous.get(key, "") == "" and next.get(key) == "public": continue
			var before: Variant = previous.get(key, "")
			var after: Variant = next.get(key, "")
			if typeof(before) != typeof(after) or before != after: return false
		return true

	func capture(source: Dictionary) -> void:
		if source.has("entry_context"): return
		var fields := {}
		if boundary and source.has("release_id"): fields["release_id"] = source.release_id
		for key: String in ["session_id", "game_session_id", "environment", "region", "mode"]:
			if source.has(key): fields[key] = source[key]
		if not PlatformTelemetry._small_scalar_map(fields): return
		if source.has("tags"):
			var tags: Variant = source.tags
			if not tags is Dictionary or not PlatformTelemetry._small_scalar_map(tags): return
			fields["tags"] = tags.duplicate()
		context = fields
		captured = true

## Internal immutable event, one current-format encoding and original admission accounting.
class QueueEntry extends RefCounted:
	var event: Dictionary
	var encoded_json: String
	var encoded_bytes: int
	var mobile_log: bool
	var runtime_metadata: bool
	var session_event: bool
	var periodic: bool
	var exit_critical: bool
	var health_event: bool
	var background_snapshot := false
	var final_body: PackedByteArray
	var playtime_evidence: bool
	var startup_event: bool
	var early_startup: bool
	var observed_playtime := false
	var incidents_checked: bool
	var has_incidents: bool
	var size: int
	var admitted_ms: int
	var attempts: int
	var admitted_pause_ms: int
	var admitted_playtime_suspend_ms := 0
	var admitted_busy_ms := 0
	var playtime_owner: String
	var owner_bound := false
	var channel_generation := -1
	var entry_context_generation := -1
	var captured_subject := ""
	var play_session_id := ""
	var recovery: ObservationRoute
	func _init(value: Dictionary, encoded_size: int, now: int, encoded := "", mobile := false, metadata := false, deferred := false) -> void:
		event = value
		encoded_json = encoded if deferred or not encoded.is_empty() else EnvelopeCodec.encode_event(value, mobile, metadata)
		encoded_bytes = encoded_size
		mobile_log = mobile
		runtime_metadata = metadata
		size = encoded_size
		admitted_ms = now
		# A deferred timer keeps its session priority, age and exit rules.
		if deferred and value.event_name != "gamewave.sync_health" and value.event_name not in SESSION_EVENT_NAMES: return
		var name: Variant = value.get("event_name", "")
		session_event = PlatformTelemetry._uses_session_delivery(value)
		periodic = name == EFFECTIVE_EVENT and PlatformTelemetry._is_periodic_interval(value)
		exit_critical = name in SESSION_EVENT_NAMES
		health_event = name == "gamewave.monitoring_snapshot" or PlatformTelemetry._is_terminal_sync_timeout(value)
		var payload: Variant = value.get("payload")
		var action := ""
		if name == "gamewave.client_lifecycle" and payload is Dictionary and payload.get("action") is String:
			action = payload.action
		startup_event = action == "started" or action == "first_playable_frame"
		playtime_evidence = action == "first_playable_frame" or name == EFFECTIVE_EVENT

## Internal plan for higher-priority session admission.
class QueueReplacement extends RefCounted:
	var entries: Array[QueueEntry] = []
	var bytes: int

## Internal legacy emit entry carrying channel, identity and play-session fencing.
class LegacyEntry extends RefCounted:
	var event: Dictionary
	var channel_generation := -1
	var entry_context_generation := -1
	var playtime_owner := ""
	var captured_subject := ""
	var play_session_id := ""
	func _init(value: Dictionary, channel := -1, entry_gen := -1, owner := "", subject := "", play_session := "") -> void:
		event = value
		channel_generation = channel
		entry_context_generation = entry_gen
		playtime_owner = owner
		captured_subject = subject
		play_session_id = play_session

## Internal shared traversal allowance for one payload, not per nested container.
class SanitizeBudget extends RefCounted:
	var flat := true
	# json_bytes intentionally includes a trailing separator per nonempty
	# container for the traversal cutoff. Subtract those only for wire size.
	var trailing_separators := 0
	var measure_nested := false
	var remaining := 2048
	var truncated: bool
	var deadline_usec: int
	var exhausted: bool
	var size_exhausted: bool
	var json_bytes: int
	var byte_limit := 65536

	# Keep traversal state local to its owner; no shared payload or identity cache.
	func sanitize(value: Variant, depth: int, owner: PlatformTelemetry) -> Variant:
		if deadline_usec > 0 and owner._work.now_usec() >= deadline_usec:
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
			if depth > 0: flat = false
			json_bytes += 2
			var result := {}
			var count := 0
			for key in value:
				if deadline_usec > 0 and owner._work.now_usec() >= deadline_usec:
					exhausted = true
					break
				if count >= MAX_PAYLOAD_FIELDS or remaining <= 0 or exhausted:
					truncated = true
					break
				count += 1
				if not (key is String or key is StringName): continue
				var name: String = key if key is String else str(key)
				if name.length() > 128: name = name.substr(0, 128)
				var key_info: KeyInfo = owner._key_info.get(name) if owner != null else PlatformTelemetry._key_facts(name)
				if key_info == null: key_info = owner._key_info_for(name)
				if key_info.sensitive:
					continue
				json_bytes += key_info.encoded_bytes + 2
				result[name] = sanitize(value[key], depth + 1, owner)
			# Truncated or normalized keys can collide. Fall back to the
			# canonical encoder when traversal and emitted fields differ.
			if result.size() != count:
				flat = false
				measure_nested = false
			if measure_nested and not result.is_empty(): trailing_separators += 1
			return result
		if value is Array:
			flat = false
			json_bytes += 2
			var result: Array = []
			for index in range(mini(value.size(), 64)):
				if remaining <= 0 or exhausted:
					truncated = true
					break
				result.append(sanitize(value[index], depth + 1, owner))
				json_bytes += 1
			if measure_nested and not result.is_empty(): trailing_separators += 1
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
		if scalar is float: flat = false
		json_bytes += EnvelopeCodec.value_bytes(scalar)
		if json_bytes > byte_limit:
			exhausted = true
			size_exhausted = true
		return scalar


# A single detached job, independent of the HTTP and queue leases. No
# monitor, provider, service, scene node or user callback reaches run().
class _SnapshotJob extends RefCounted:
	var summary: RefCounted
	var event: Dictionary
	var delivery: Dictionary
	var codec: SnapshotCodec
	var work := SanitizeBudget.new()
	var thread_id: int
	var encoded: String
	var size: int
	var fits := false
	var compacted := false
	var final := false
	var final_body: PackedByteArray

	func run() -> void:
		thread_id = OS.get_thread_caller_id()
		var source: Dictionary = summary.call("build")
		event.payload = work.sanitize(PlatformTelemetry._ordered_snapshot(source, work), 0, null)
		_encode()
		if not fits:
			compacted = true
			codec.compact(event, delivery)
			_encode()
		if final and fits:
			final_body = EnvelopeCodec.encode_batch(PackedStringArray([encoded])).to_utf8_buffer()

	func run_final(ready: Callable) -> void:
		run()
		# Scene teardown may happen before the next process_frame. The frame
		# callback still owns cleanup if the deferred call wins the task race.
		ready.call_deferred()

	func _encode() -> void:
		encoded = EnvelopeCodec.encode_event(event, codec.mobile_log, codec.runtime_metadata)
		size = encoded.to_utf8_buffer().size()
		fits = size <= 65536 and SnapshotCodec.fits(event, size, codec.max_batch_bytes)


# Kept on main. A late result may neither migrate nor spend a second slot.
class _SnapshotTicket extends RefCounted:
	var monitor: WeakRef
	var task := -1
	var commit_warmups: Callable
	var cancelled := false
	var metrics: WeakRef
	var exit_owner: ExitDelivery
	var job := _SnapshotJob.new()
	var owner: String
	var attribution: Dictionary
	var generation: Vector2i
	var revision: int
	var entry_generation: int
	var separate: bool
	var provider_generation: int
	var destination: String


var _snapshot_task := -1
var _snapshot_ticket: _SnapshotTicket
# Final cuts outlive their monitor. They share the existing event cap and
# the original shutdown idle deadline. They never extend either one.
var _final_snapshots: Array[_SnapshotTicket] = []
var _final_snapshot_deadline_ms := -1
var _exit_metrics: WeakRef
var _early_final: _SnapshotTicket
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
# Synchronous host callbacks can replace a candidate before the upload
# lease is acquired. An append alone never invalidates the selected prefix.
var _selection_revision := 0
var _queue: Array[QueueEntry] = []
# One capture and one send buffer per destination. Admission accounting,
# expiry and priority replacement include both, plus the single live lease.
var _collect: Array[QueueEntry] = []
var _separate_collect: Array[QueueEntry] = []
var _deferred_admission_enabled := false
var _staged_encoding_enabled := false
var _count_limited_admission_enabled := false
var _staged_encodings := 0
var _deferred_admissions := 0
var _deferred_frame: Array[int] = [-1, -1]
# Independent of queue lifetime. No ID, observation time, payload or mutable
# reference to an admitted event can survive here after the queue drains.
class StagingHeader:
	var fields: Dictionary
	var fixed_bytes: int
	var separate: bool
	var runtime_metadata: bool
	var owner: String
	var frame := Engine.get_process_frames()
	var busy := false

	func _init(entry: QueueEntry, fixed: int, route: bool) -> void:
		fields = entry.event.duplicate()
		fields.erase("payload")
		fields.erase("event_id")
		fields.erase("timestamp_ms")
		fields.erase("monotonic_ms")
		fields.tags = fields.tags.duplicate()
		fixed_bytes = fixed
		separate = route
		runtime_metadata = entry.runtime_metadata
		owner = entry.playtime_owner

var _staging: StagingHeader
var _staging_revision := 0
var _background_enabled := false
var _background_upload_enabled := false
var _worker_http_requests := 0
var _encoding_frame_ready: Callable
var _creation_frame := Engine.get_process_frames()
var _encoder: EventEncoder
var _encoding: EncodingJob
var _prepared_batch: BatchJob
# Keep each selected prefix stable across multiple worker segments.
var _sealed := [false, false]
var _encoded_off_thread := 0
var _batches_off_thread := 0
var _encoder_failures := 0

## Internal main-thread references. The worker only receives the immutable events.
class EncodingJob extends RefCounted:
	var entries: Array[QueueEntry] = []
	var separate: bool
	var generation: int
	var destination: String
	var stalled_publications := 0
	var parts := PackedStringArray()
	var cursor := 0

# A prepared body is a one-use optimization, never a dispatch authorization.
# The queue owns all entries until a fresh eligibility pass obtains a lease.
class BatchJob extends EncodingJob:
	var expected_bytes: int
	var selection: int
	var tail_id: int
	var session_only: bool
	var defer_diagnostics: bool
	var body: PackedByteArray

var _legacy_queue: Array[LegacyEntry] = []
## Second upload destination for `separate_host_event_names`. Retries and
## authentication remain route-local; live requests share one bounded upload lease.
var _separate_queue: Array[QueueEntry] = []
# Scheduling hint only. The queue owns the record and all normal delivery fences.
var _startup_pending := false
var _ordinary_wake_ms := 0
var _dispatch_frame := -1
var _dispatches_this_frame := 0
var _next_frame_drains: Dictionary[bool, int] = {}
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
var _exit_uploads_held := false
var _host_exiting := false
var _direct_exit_flushing := false
# One host exit may flush before and after a deferred admission. A terminal
# route rejection applies across both calls, unlike a rejected single body.
var _exit_route_failures: Dictionary[bool, SdkDataResult] = {}
var _primary_blocked_ms := 0
var _separate_blocked_ms := 0
var _separate_retry_backoff := false
var _separate_retry_after_ms := 0
var _primary_waiting_for_credit := false
var _separate_waiting_for_credit := false
var _gameplay_waits: Dictionary[bool, bool] = {}
var _context: Dictionary = {}
var _context_provider: Callable
var _context_revision := 0
var _connection_clear_revision := -1
var _snapshot_clear_revision := -1
var _startup_context_revision := 0
const EntryContextSnapshot := preload("res://addons/gamewave_sdk/platform/protocol/codec/entry_context_codec.gd")

# Internal. During reauthentication the bound launch still owns queued reports.
# Hold at most one filtered observation for the incoming credential separately.
class PendingApp:
	var fields := {}
	var game := ""
	var release := ""

var _pending_app: PendingApp
var _entry_context: EntryContextSnapshot.Snapshot
var _runtime_app := {}
var _entry_context_subject := ""
var _entry_context_game := ""
var _entry_context_release := ""
var _entry_context_retired := false
var _entry_context_generation := 0
var _entry_identity_generation := -1
var _retired_proof_digest := ""
# Admission observations have one owner: the service that increments them.
var _cpu_preparation_rejected_events := 0
var _ordinary_cpu_refused_events := 0
var _cpu_rejected_events: int:
	get: return _cpu_preparation_rejected_events + _ordinary_cpu_refused_events
# Distinct ordinary-capacity refusals; delivery keeps its own overflow category.
var _capacity_refused_events := 0
# Other drops exclude the two ordinary refusal categories summed by stats().
var _stat_dropped := 0
var _effective_clock_stats := Callable()
var _effective_diagnostics := PlaytimeDiagnostics.new()
var _stats := {
	# Historical counter for permanently switching to synchronous encoding.
	"encoder_fallbacks": 0,
	"background_snapshots": 0,
	"background_final_snapshots": 0,
	"snapshot_worker_thread_id": 0,
	"accepted": 0,
	"rejected": 0,
	"duplicates": 0,
	"enqueued": 0,
	"filtered": 0,
	"sent": 0,
	"failed": 0,
	"handed_off_batches": 0,
	"handed_off_events": 0,
	"server_uploaded_batches": 0,
	"server_uploaded_events": 0,
}

# A trip through testing also invalidates public work that has not yet retried.
func _observe_launch_channel(channel: String) -> void:
	if channel == _launch_channel: return
	_launch_channel = channel
	_channel_generation += 1
	_clear_entry_context()

func _retired_proof(snapshot: EntryContextSnapshot.Snapshot) -> bool:
	return snapshot != null and not _retired_proof_digest.is_empty() and snapshot.proof.sha256_text() == _retired_proof_digest

# Keep the proof outside public event/run-state contexts. Only the current
# lifecycle delivery can complete a snapshot after replacing credentials.
func _receive_entry_context(context: Dictionary, identity_generation := -1) -> void:
	if identity_generation != _entry_identity_generation: return
	if context.has("channel"): _observe_launch_channel(str(context.channel))
	if _entry_context_retired and identity_generation < 0: return
	if _pending_app == null and _entry_context != null and (not _runtime_app.is_empty() or not context.has("app_context")): return
	var next := EntryContextSnapshot.parse(context.get("entry_context"))
	if _retired_proof(next): return
	var app := EntryContextSnapshot.runtime_app(context.get("app_context"))
	if next == null and app.is_empty(): return
	var game := str(context.get("game_id", ""))
	var release := str(context.get("release_id", ""))
	if _pending_app != null:
		if next == null:
			if _pending_app.fields.is_empty():
				_pending_app.fields = app
				_pending_app.game = game
				_pending_app.release = release
			return
		if _entry_context != null and next.proof == _entry_context.proof: return
		# A distinct proof can arrive before the replacement authenticates.
		_activate_replacement("")
	_entry_context_retired = false
	var subject := str(_current_context().get("player_id", ""))
	# Launch and first identity can deliver the two snapshots in either order.
	# A refresh may fill a missing half but cannot rebind a frozen launch.
	var same := not game.is_empty() and not release.is_empty() and _entry_context_game == game \
		and _entry_context_release == release and (_entry_context_subject.is_empty() or _entry_context_subject == subject)
	if _entry_context != null:
		if same and (not context.has("entry_context") or (next != null and next.to_wire() == _entry_context.to_wire())):
			_runtime_app = app
		return
	if not _runtime_app.is_empty() and next == null: return
	if not same or _runtime_app.is_empty(): _runtime_app = app
	_entry_context = next
	_entry_context_subject = subject
	_entry_context_game = game
	_entry_context_release = release

# Observe the live owner independently of event production. Captured error
# scopes may arrive late and must not select or retire the current owner.
func _update_entry_context_subject() -> void:
	if _entry_context == null and _runtime_app.is_empty():
		return
	var subject := str(_current_context().get("player_id", ""))
	if subject.is_empty():
		return
	if _entry_context_subject.is_empty():
		_entry_context_subject = subject
	elif subject != _entry_context_subject:
		_activate_replacement(subject)
	elif _pending_app != null:
		# A token refresh keeps the original launch and may fill a missing half.
		if _runtime_app.is_empty() and not _pending_app.game.is_empty() and not _pending_app.release.is_empty() \
				and _pending_app.game == _entry_context_game and _pending_app.release == _entry_context_release:
			_runtime_app = _pending_app.fields
		_pending_app = null

func _activate_replacement(subject: String) -> void:
	var pending := _pending_app
	_clear_entry_context()
	_entry_context_retired = pending == null or pending.fields.is_empty()
	if _entry_context_retired: return
	_runtime_app = pending.fields
	_entry_context_game = pending.game
	_entry_context_release = pending.release
	_entry_context_subject = subject

# The new credential may repeat the old launch envelope. Keep only a digest
# of the retired proof, never the credential or a history of prior accounts.
func _clear_entry_context() -> void:
	_invalidate_burst()
	_selection_revision += 1
	_pending_app = null
	if _entry_context != null: _retired_proof_digest = _entry_context.proof.sha256_text()
	_entry_context = null
	_runtime_app = {}
	_entry_context_subject = ""
	_entry_context_generation += 1


# Only a new lifecycle identity delivery may install a replacement source.
# Ordinary host refreshes still cannot overwrite the frozen snapshot.
# Initial delivery and recovery after credential loss preserve an unchanged
# source, but must still accept a different valid snapshot.
func _replace_entry_context_identity(context: Dictionary, retire_unbound := true, identity_generation := -1) -> void:
	if identity_generation < _entry_identity_generation: return
	if identity_generation != _entry_identity_generation:
		_selection_revision += 1
		_invalidate_burst()
	_entry_identity_generation = identity_generation
	_pending_app = null
	if context.has("channel"): _observe_launch_channel(str(context.channel))
	var next := EntryContextSnapshot.parse(context.get("entry_context"))
	if next == null or _retired_proof(next) or (_entry_context != null and next.proof == _entry_context.proof):
		if not _entry_context_subject.is_empty():
			_pending_app = PendingApp.new()
		elif retire_unbound:
			var had_entry := _entry_context != null or not _runtime_app.is_empty()
			_clear_entry_context()
			if had_entry:
				_entry_context_retired = true
		return
	if retire_unbound or _entry_context != null: _clear_entry_context()
	_entry_context_retired = false
	_receive_entry_context(context, identity_generation)


func _has_retired_entry_context(event: Dictionary) -> bool:
	if event.has("entry_context") and (_entry_context == null or event.entry_context != _entry_context.to_wire()):
		return true
	return event.has("app_context") and (_runtime_app.is_empty() or event.app_context != _runtime_app)


func _entry_context_waits_for_identity(event: Dictionary) -> bool:
	return (event.has("entry_context") or event.has("app_context")) and str(_current_context().get("player_id", "")) != _entry_context_subject


func _init(client: PlatformClient = null) -> void:
	_client = client
	_auth_random.randomize()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _encoder != null: _encoder.close()


## Internal Platform lifecycle wiring. Games need no error-reporting setup.
func start_client_error_capture(host: Node) -> void:
	if _closed or is_instance_valid(_client_errors): return
	register_default_separate_host_event_names(DEFAULT_SEPARATE_HOST_EVENT_NAMES)
	_client_errors = ClientErrorReporter.new()
	_client_errors.name = "ClientErrorReporter"
	host.add_child(_client_errors)
	_client_errors.start(self, _client_error_scope())


## Adds SDK default separate-host event names without overriding an explicit
## host/game routing table. Safe across multiple SDK modules in any startup order.
func register_default_separate_host_event_names(names: Array) -> void:
	if _separate_host_explicit:
		return
	if not separate_host_event_names.is_empty() and separate_host_event_names != _separate_host_defaults_applied:
		return
	var merged := _normalize_event_names(separate_host_event_names + names)
	separate_host_event_names = merged
	_separate_host_defaults_applied = merged.duplicate()


func configure_provider(provider: Variant) -> void:
	_invalidate_burst()
	if _closed: return
	# Retire the old slot before any cancellation observer can start a new flush.
	var operation := _flush_operation
	_flush_operation = null
	var changed: bool = _provider != provider
	if changed:
		_provider_generation += 1
		_exit_route_failures.erase(false)
		_fast_until_ms = 0
		_fast_destination = ""
		_exit_receipt = null
		_exit_handoff = null
		_exit_direct_degraded_generation = -1
		_exit_direct_degraded_destination = ""
		_exit_direct_body_capped_generation = -1
		_exit_direct_body_capped_destination = ""
		_legacy_flush_pending = false
		_legacy_flushing = false
		_legacy_flush_deadline_ms = 0
		if not _legacy_queue.is_empty():
			_stat_dropped += _legacy_queue.size()
			_legacy_queue.clear()
	_provider = provider
	var generation := _provider_generation
	_invalidate_drain(false)
	if changed: _requests.cancel()
	_cancel_flush(operation)
	if _closed or generation != _provider_generation or provider != _provider: return
	if _auth_failures == 0 and not _route_cooling(false):
		_set_next_drain(false, 0)
	_schedule_drain()


## Configures the destination that carries `separate_host_event_names`.
func configure_separate_provider(provider: Variant) -> void:
	_invalidate_burst()
	if _closed: return
	var operation := _flush_operation
	_flush_operation = null
	if _separate_provider != provider:
		_business_only_provider = false
		_separate_provider_generation += 1
		_exit_route_failures.erase(true)
		_selection_revision += 1
		# Only queued entries can be retired here. The physical request
		# keeps its lease and accounting until its own completion.
		for i in range(_separate_queue.size() - 1, -1, -1):
			if _retire_stale_observation(_separate_queue[i]): _separate_queue.remove_at(i)
		_separate_fast_until_ms = 0
		_separate_fast_destination = ""
		_separate_retry_backoff = false
		_separate_retry_after_ms = 0
		_separate_exit_receipt = null
		_separate_exit_handoff = null
		_separate_exit_direct_degraded_generation = -1
		_separate_exit_direct_degraded_destination = ""
		_separate_exit_direct_body_capped_generation = -1
		_separate_exit_direct_body_capped_destination = ""
		_legacy_flush_pending = false
		_legacy_flushing = false
		_legacy_flush_deadline_ms = 0
	_separate_provider = provider
	var generation := _separate_provider_generation
	_invalidate_drain(true)
	_cancel_flush(operation)
	if _closed or generation != _separate_provider_generation or provider != _separate_provider: return
	if _separate_auth_failures == 0 and not _route_cooling(true):
		_set_next_drain(true, 0)
	_schedule_separate_drain()


func configure(options: Dictionary = {}) -> void:
	_invalidate_burst()
	var counted_before := _count_limited_admission_enabled
	if options.get("count_limited_admission_enabled") is bool and not _closed:
		_count_limited_admission_enabled = options.count_limited_admission_enabled
	if options.get("staged_encoding_enabled") is bool and not _closed:
		_staged_encoding_enabled = options.staged_encoding_enabled
	var policy_changed := _budget.configure(options, Time.get_ticks_msec())
	if options.get("deferred_admission_enabled") is bool and not _closed:
		_deferred_admission_enabled = options.deferred_admission_enabled
	if options.get("background_upload_enabled") is bool and not _closed:
		_background_upload_enabled = options.background_upload_enabled and OS.has_feature("threads") and not OS.has_feature("web")
	if options.get("background_encoding_enabled") is bool and not _closed:
		_background_enabled = options.background_encoding_enabled and OS.has_feature("threads")
		if not _background_enabled:
			if _encoding != null or _prepared_batch != null: _stop_encoder()
			policy_changed = true
	# Toggling rollout options cannot interrupt an already submitted request.
	if not _background_enabled and not _background_upload_enabled and not _budget.busy and _encoder != null:
		_stop_encoder()
	if options.has("max_event_age_seconds"):
		_last_prune_frame = -1
		_next_prune_ms = 0
	if options.has("max_queue_events"):
		max_queue_events = clampi(int(options["max_queue_events"]), 1, DEFAULT_MAX_QUEUE_EVENTS)
	if options.has("max_batch_events"):
		# The ingest endpoint rejects a whole batch above its own limit (currently
		# 50 events), so a larger host configuration would silently lose telemetry.
		max_batch_events = int(options["max_batch_events"])
	if options.has("max_retries"):
		max_retries = maxi(0, int(options["max_retries"]))
	if options.has("flush_timeout_seconds"):
		default_flush_timeout_seconds = maxf(0.05, float(options["flush_timeout_seconds"]))
	if options.has("allowed_event_names") and options["allowed_event_names"] is Array:
		allowed_event_names = _normalize_event_names(options["allowed_event_names"])
	if options.has("separate_host_event_names") and options["separate_host_event_names"] is Array:
		_separate_host_explicit = true
		separate_host_event_names = _normalize_event_names(options["separate_host_event_names"])
	_enforce_queue_bounds()
	if options.has("context") and options["context"] is Dictionary:
		set_context(options["context"])
	if options.has("context_provider") and options["context_provider"] is Callable:
		configure_context_provider(options["context_provider"])
	if (policy_changed or counted_before != _count_limited_admission_enabled) and not _closed:
		# Recompute soft wakes under the new policy, including live rollback.
		# Auth, identity, retry and startup deadlines survive the change.
		_selection_revision += 1
		_invalidate_drain(false)
		_invalidate_drain(true)
		if _primary_waiting_for_credit: _set_next_drain(false, 0)
		if _separate_waiting_for_credit: _set_next_drain(true, 0)
		_schedule_drain()
		_schedule_separate_drain()


func set_context(context: Dictionary) -> void:
	_set_context(context, false)


func _set_context(context: Dictionary, closing: bool, connection_clear := false) -> void:
	if not TimerPreparation.same_attribution(_context, context):
		_context_revision += 1
		if (closing or connection_clear) and TimerPreparation.same_attribution(_context, context, false, true):
			_snapshot_clear_revision = _context_revision
			if closing: _connection_clear_revision = _context_revision
		if not TimerPreparation.same_attribution(_context, context, true): _startup_context_revision += 1
	_invalidate_burst()
	_context = context.duplicate(true)
	_update_entry_context_subject()
	_refresh_client_error_scope()


# Internal only. Even launches without either identifier have an owner.
func _entry_observation_generation() -> Vector2i:
	return Vector2i(_entry_identity_generation, _channel_generation)


# Detached scalar attribution for passive entry spans. Never returns proof,
# credentials, principal data, or a synthetic replacement launch identifier.
func _entry_observation_ids() -> Dictionary:
	var ids := {}
	if _entry_context_retired: return ids
	if _entry_context != null:
		if EntryContextSnapshot.identifier(_entry_context.launch_id): ids["launch_id"] = _entry_context.launch_id
		var attempt: Variant = _entry_context.payload.get("play_attempt_id")
		if EntryContextSnapshot.identifier(attempt): ids["play_attempt_id"] = attempt
	if not ids.has("play_attempt_id") and EntryContextSnapshot.identifier(_runtime_app.get("play_attempt_id")):
		ids["play_attempt_id"] = _runtime_app.play_attempt_id
	return ids


func configure_context_provider(provider: Callable) -> void:
	_context_revision += 1
	_startup_context_revision += 1
	_invalidate_burst()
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
	if provider == _separate_provider:
		_business_only_provider = options.get("business_only") == true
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


# Admission can use the existing event slots without a time cutoff. Keep
# error capture, session delivery, shutdown and the sender on their clocks.
func _count_limited(name: String) -> bool:
	# The request is emitted after sampling but before shutdown. A slow cut
	# must not suppress that notification or borrow the session reserve.
	return _count_limited_admission_enabled and not _host_exiting \
			and (_exit_delivery == null or name == "app_exit_requested") \
			and name != ClientErrorCapture.EVENT and (name == EFFECTIVE_EVENT or name not in SESSION_EVENT_NAMES)


# Keep the old policy near capacity. A new admission there could be
# evicted by the very next exit, losing the timer's pending retry.
func _span_headroom() -> bool:
	return max_queue_events - _budget.pending_events - _legacy_queue.size() > _work.SESSION_EVENTS \
			and _budget.configured_queue_bytes - _budget.pending_bytes > SESSION_BATCH_BYTES


# Input selection only sees ordinary slots. A waiting non-input span
# can also use this frame's one remaining playtime turn.
func _boundary_capacity(limit: int, retry_non_input := false) -> int:
	if not _count_limited(EFFECTIVE_EVENT): return limit if _work.remaining() > 0 else 0
	var slots := _work.ordinary_slots_remaining()
	if retry_non_input and _work.has_playtime_slot() and _span_headroom(): return mini(limit, 1)
	return mini(limit, slots)


func emit(event_name: String, properties: Dictionary = {}) -> SdkDataResult:
	if _closed:
		return Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409)
	# Count once before notifying observers, which may synchronously emit again.
	var health := _is_health_event_name(event_name)
	var available := _work.health_remaining() if health else _work.remaining()
	var name := event_name.strip_edges() if _count_limited_admission_enabled and event_name.length() <= 256 else ""
	var by_count: bool = not name.is_empty() and _count_limited(name) and name not in SESSION_EVENT_NAMES \
			and _work.has_ordinary_slot() and _supports_batch_provider() \
			and not (name == "gamewave.sync_health" and properties.get("event_type") == "sync_lifecycle_timeout")
	var forecast_capture := false
	if available == 0 and not by_count and not health and _deferred_admission_enabled and not _host_exiting \
			and _budget.pending_events + _legacy_queue.size() < max_queue_events \
			and event_name.length() <= 256 and properties.size() <= MAX_CAPTURE_FIELDS \
			and event_name.strip_edges() not in PRIORITY_EVENT_NAMES \
			and _supports_batch_provider():
		available = _work.take_capture_time()
		forecast_capture = available > 0
	var event := _record_event(event_name, properties, available, by_count)
	if event.is_empty():
		return Result.success({"accepted": 0, "rejected": 1})
	if not is_instance_valid(_provider):
		return Result.failure("TELEMETRY_UNSUPPORTED", "This multiplayer-service does not provide the client Telemetry endpoint", 501, event)
	if _supports_batch_provider():
		return _submit([{"event_name": event_name, "payload": properties}], null, true,
			null, false, false, forecast_capture)
	# Legacy callbacks still own their execution contract, but the SDK never
	# copies their unbounded original input after admitting its bounded view.
	if _work.time_remaining() == 0: return Result.success({"accepted": 0, "rejected": 1})
	var copy_started := _work.now_usec()
	var work := SanitizeBudget.new()
	work.deadline_usec = copy_started + _work.time_remaining()
	_check_adapter_properties(properties, 0, work)
	var bounded := {}
	if not work.exhausted and work.json_bytes <= work.byte_limit and _work.now_usec() < work.deadline_usec:
		bounded = properties.duplicate(true)
	_work.charge(_work.now_usec() - copy_started)
	if work.exhausted or work.json_bytes > work.byte_limit or _work.now_usec() >= work.deadline_usec:
		return Result.failure("TELEMETRY_ADMISSION_REJECTED", "Telemetry properties exceed the bounded adapter work or payload limit", 429)
	_note_legacy_emit()
	return await _requests.invoke_from(_provider, "emit", [event_name, bounded])


func record_event(event_name: String, properties: Dictionary = {}) -> bool:
	if _closed:
		return false
	var event := {"event_name": event_name, "payload": properties}
	var result: SdkDataResult
	if get_script() == PlatformTelemetry:
		if _staging != null and not _staging.busy and event_name == _staging.fields.event_name \
				and _try_burst(event) != null: return true
		# Boolean observers need no detached receipt for a known refusal.
		if _refused_queue_size(event) >= 0: return false
		result = _submit(event)
	else:
		# Custom sinks can override submit(), including its failure semantics.
		result = submit(event)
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
func _submit_client_errors(records: Array[ClientErrorCapture.Record], defer_errors_on_budget := false) -> Array[ClientErrorCapture.Record]:
	var deferred_errors: Array[ClientErrorCapture.Record] = []
	for index in records.size():
		var record: ClientErrorCapture.Record = records[index]
		if _work.remaining() == 0:
			for rem_idx in range(index, records.size()):
				var remaining_record: ClientErrorCapture.Record = records[rem_idx]
				if defer_errors_on_budget and remaining_record.level == "ERROR":
					deferred_errors.append(remaining_record)
				else:
					_cpu_preparation_rejected_events += 1
					_stat_dropped += 1
			break
		var cpu_before := _cpu_rejected_events
		var res := _submit(record.to_wire(), record.scope)
		if defer_errors_on_budget and record.level == "ERROR" \
				and int(res.data.get("accepted", 0)) == 0 \
				and int(res.data.get("filtered", 0)) == 0 \
				and _cpu_rejected_events > cpu_before:
			deferred_errors.append(record)
	return deferred_errors


func _has_client_error_work_budget() -> bool:
	return _work.remaining() > 0


func _has_deferred_client_errors() -> bool:
	return not _closed and is_instance_valid(_client_errors) and _can_deliver_client_error() \
		and is_event_name_allowed(ClientErrorCapture.EVENT) and _client_errors.has_pending_errors()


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


func _record_client_diagnostic(origin: String, kind: String, message: String, level: String = "ERROR",
		component: String = "", details: Dictionary = {}, scope_override: ClientErrorCapture.Scope = null) -> void:
	if _closed:
		return
	var scope := _capture_diagnostic_scope(scope_override, details)
	if is_instance_valid(_client_errors):
		var admitted: bool = _client_errors.capture.observe_structured(origin, kind, message, level, component, details, scope)
		if admitted and _can_deliver_client_error() and _has_client_error_work_budget():
			_client_errors.drain()
		elif admitted and _can_deliver_client_error():
			_client_errors._next_drain_ms = 0
		return
	if not _can_deliver_client_error():
		return
	_submit(ClientErrorCapture.build_structured_wire(origin, kind, message, level, component, details), scope)


func _refresh_launch_channel() -> void:
	if _runtime_channel_provider.is_valid():
		var channel := str(_runtime_channel_provider.call())
		if not channel.is_empty():
			_observe_launch_channel(channel)


func _supports_legacy_provider() -> bool:
	return is_instance_valid(_provider) and not _supports_batch_provider() and _provider.has_method("emit")


func _can_deliver_client_error() -> bool:
	return _supports_batch_provider() or _routes_separately(ClientErrorCapture.EVENT) or _supports_legacy_provider()


func _capture_diagnostic_scope(scope_override: ClientErrorCapture.Scope, details: Dictionary) -> ClientErrorCapture.Scope:
	_refresh_launch_channel()
	_update_entry_context_subject()
	var scope := _client_error_scope() if scope_override == null else scope_override.copy()
	scope.provenance_tracked = true
	scope.channel_generation = _channel_generation
	scope.entry_context_generation = _entry_context_generation
	scope.entry_identity_generation = _entry_identity_generation
	var live_subject := str(_current_context().get("player_id", ""))
	scope.entry_subject = _entry_context_subject if not _entry_context_subject.is_empty() else live_subject
	scope.account_bound = not scope.entry_subject.is_empty()
	var raw_play_session: Variant = details.get("play_session_id", "")
	if raw_play_session is String and not raw_play_session.strip_edges().is_empty():
		scope.play_session_id = raw_play_session.strip_edges()
		scope.playtime_owner = _playtime_owner()
	return scope


func _play_session_still_valid(session_id: String, game_id: String, release_id: String) -> bool:
	if session_id.is_empty():
		return true
	if _play_session_validator.is_valid():
		return bool(_play_session_validator.call(session_id, game_id, release_id))
	var ctx := _current_context()
	var live_game := str(ctx.get("game_id", ""))
	if not live_game.is_empty() and not game_id.is_empty() and live_game != game_id:
		return false
	var live_release := str(ctx.get("release_id", ""))
	if live_release.is_empty():
		live_release = _entry_context_release
	if not live_release.is_empty() and not release_id.is_empty() and live_release != release_id:
		return false
	return true


func _diagnostic_provenance_retired(scope: ClientErrorCapture.Scope) -> bool:
	if scope == null or not scope.provenance_tracked:
		return false
	_refresh_launch_channel()
	_update_entry_context_subject()
	if scope.channel_generation >= 0 and scope.channel_generation != _channel_generation:
		return true
	if scope.entry_context_generation >= 0 and scope.entry_context_generation != _entry_context_generation:
		return true
	var live_subject := str(_current_context().get("player_id", ""))
	if scope.account_bound:
		if not live_subject.is_empty() and live_subject != scope.entry_subject:
			return true
		if not _entry_context_subject.is_empty() and _entry_context_subject != scope.entry_subject:
			return true
	elif _pending_app != null \
			or (scope.entry_identity_generation >= 0 and _entry_identity_generation != scope.entry_identity_generation):
		return true
	if not scope.play_session_id.is_empty():
		if scope.playtime_owner.is_empty() or _playtime_owner() != scope.playtime_owner:
			return true
		if not _play_session_still_valid(scope.play_session_id, scope.game_id, scope.release_id):
			return true
	return false


func _queued_entry_status(event: Dictionary, channel_gen: int, entry_gen: int, entry_owner: String,
		captured_subject: String, play_session: String, current_playtime_owner: String) -> String:
	var live_subject := str(_current_context().get("player_id", ""))
	if (channel_gen >= 0 and channel_gen != _channel_generation) \
			or (entry_gen >= 0 and entry_gen != _entry_context_generation) \
			or (not entry_owner.is_empty() and entry_owner != current_playtime_owner) \
			or (not captured_subject.is_empty() and not live_subject.is_empty() and live_subject != captured_subject) \
			or (not captured_subject.is_empty() and not _entry_context_subject.is_empty() and _entry_context_subject != captured_subject) \
			or (not play_session.is_empty() and not _play_session_still_valid(play_session, str(event.get("game_id", "")), str(event.get("release_id", "")))) \
			or _has_retired_entry_context(event):
		return "drop"
	if _entry_context_waits_for_identity(event) \
			or (not captured_subject.is_empty() and live_subject != captured_subject):
		return "wait"
	return "send"


# Only small single inputs may spend the frame's one forecast exception.
# Full queues and actual CPU exhaustion retain their constant-time refusal.
func _can_capture_forecast(event: Dictionary, frame: int, prepared := false) -> bool:
	if not _deferred_admission_enabled or _host_exiting or not _work.can_capture(frame): return false
	if prepared and _work.time_remaining() < BUSINESS_CAPTURE_USEC: return false
	if event.size() > 32: return false
	var payload: Variant = event.get("payload")
	return payload == null or (payload is Dictionary and payload.size() <= MAX_CAPTURE_FIELDS)


func submit(events: Variant) -> SdkDataResult:
	if events is Dictionary:
		if _staging != null and not _staging.busy and events.get("event_name") is String \
				and events.event_name == _staging.fields.event_name:
			var result := _try_burst(events)
			if result != null: return result
		var queued := _refused_queue_size(events)
		if queued >= 0: return AdmissionReceipt.new(queued)
	return _submit(events)


# Accept only the two public single-event shapes. Overrides (including tags,
# routing fields, level and schema) always need their own normalization.
static func _plain_input(raw: Dictionary) -> bool:
	if not raw.get("payload") is Dictionary: return false
	var fields := 2 + int(raw.has("event_id")) + int(raw.has("timestamp_ms")) + int(raw.has("monotonic_ms"))
	return raw.size() == fields and raw.get("event_name") is String \
			and raw.get("event_id", "") is String and raw.get("event_id", "").length() <= 256 \
			and raw.get("timestamp_ms", 0) is int and raw.get("monotonic_ms", 0) is int


static func _variable_bytes(event: Dictionary, payload_bytes: int) -> int:
	return payload_bytes + EnvelopeCodec.value_bytes(event.event_id) \
			+ str(event.timestamp_ms).length() + str(event.monotonic_ms).length()


func _invalidate_burst() -> void:
	_staging = null
	_staging_revision += 1


func _try_burst(raw: Dictionary) -> AdmissionReceipt:
	var started := _work.now_usec()
	var frame := Engine.get_process_frames()
	var available := _work.time_remaining()
	var before := _work.used_usec()
	var header := _staging
	var first := header.frame != frame
	var forecast := first and _work.ordinary_exhausted(frame)
	# The first copy still needs an ordinary slot. Subsequent copies use
	# bounded burst turns. Never grant a new forecast exception on a miss.
	header.busy = true
	var turn := _work.take_burst_turn(frame, first)
	var captured := turn and _capture_burst(raw, header, forecast)
	if not captured and _staging == header: _invalidate_burst()
	var result: AdmissionReceipt
	if captured:
		result = AdmissionReceipt.new(_budget.pending_events + _legacy_queue.size() - _in_flight_events - _separate_in_flight_events)
		result.data.accepted = 1
		result.data.rejected = 0
		if first: _work.finish_staged()
		var late := _work.now_usec() - started >= _work.preparation_limit(available)
		if forecast or late or available < _work.MIN_CAPTURE_USEC:
			_deferred_admissions += 1
			_deferred_frame[int(header.separate)] = frame
		if forecast or late: _invalidate_burst()
		else:
			header.frame = frame
			header.busy = false
		if header.separate: _schedule_separate_drain()
		else: _schedule_drain()
	var elapsed := _work.now_usec() - started
	if captured and first and not forecast: _work.observe_admission(elapsed)
	_budget.counters.admission_usec += elapsed
	_budget.counters.max_admission_usec = maxi(_budget.counters.max_admission_usec, elapsed)
	_work.charge_scope(started, before)
	return result


func _staging_route_current(header: StagingHeader) -> bool:
	if _routes_separately(header.fields.event_name) != header.separate: return false
	if not header.separate: return _supports_batch_provider()
	return not _uses_mobile_log(true) and _uses_runtime_versions(true) == header.runtime_metadata


func _capture_burst(raw: Dictionary, header: StagingHeader, forecast: bool) -> bool:
	var separate := header.separate
	if _closed or _host_exiting or _flush_operation != null or not _background_enabled \
			or _entry_context != null or not _runtime_app.is_empty() or _context_provider.is_valid() \
			or _budget.pending_events + _legacy_queue.size() >= max_queue_events \
			or (_separate_waiting_for_credit if separate else _primary_waiting_for_credit): return false
	var name: String = header.fields.event_name
	if not _plain_input(raw) or raw.event_name != name or not is_event_name_allowed(name): return false
	# Leave the one forecast turn to normal admission if the route already changed.
	if forecast and not _staging_route_current(header): return false
	var payload: Dictionary = raw.payload
	if not _small_scalar_map(payload): return false
	# Only previously vetted keys. Unseen, sensitive or non-scalar inputs
	# go back through the regular redaction and traversal policy.
	var bytes := 2 if payload.is_empty() else 1
	for key: String in payload:
		var info: KeyInfo = _key_info.get(key)
		if info == null or info.sensitive: return false
		bytes += info.encoded_bytes + 2 + EnvelopeCodec.value_bytes(payload[key])
	if bytes + 1 > _work.payload_bytes or payload.size() + 1 > _budget.payload_visit_limit: return false
	var event := header.fields.duplicate()
	event.payload = payload.duplicate()
	event.tags = event.tags.duplicate()
	if raw.has("event_id"):
		# Preserve the same sequence as normalization without formatting an unused ID.
		_event_sequence += 1
		event.event_id = raw.event_id
	else:
		event.event_id = _next_event_id()
	event.timestamp_ms = raw.timestamp_ms if raw.has("timestamp_ms") else int(Time.get_unix_time_from_system() * 1000.0)
	event.monotonic_ms = raw.monotonic_ms if raw.has("monotonic_ms") else Time.get_ticks_msec()
	var size := header.fixed_bytes + _variable_bytes(event, bytes)
	if size > MAX_DEFERRED_BYTES or not _encoded_event_fits(event, size): return false
	if forecast and _work.take_capture_time(true) == 0: return false
	# Both calls can reenter. Recheck the binding, ordinary slots and shared
	# capacity before attaching this snapshot to the current collection.
	_refresh_launch_channel()
	var owner := _playtime_owner()
	if header != _staging or owner != header.owner or _closed or _host_exiting or _flush_operation != null \
			or not _staging_route_current(header) \
			or not _work.has_ordinary_slot() or _entry_context != null or not _runtime_app.is_empty() \
			or _budget.pending_events + _legacy_queue.size() >= max_queue_events \
			or _budget.pending_bytes + size > _budget.configured_queue_bytes: return false
	var now := Time.get_ticks_msec()
	if not _budget.admit(size): return false
	var entry := QueueEntry.new(event, size, now, "", false, header.runtime_metadata, true)
	entry.playtime_owner = owner
	entry.owner_bound = true
	if _staged_encoding_enabled: entry.channel_generation = _channel_generation
	entry.admitted_pause_ms = _budget.paused_ms(now)
	entry.admitted_playtime_suspend_ms = _budget.playtime_suspended_ms(now)
	if separate:
		_wake_new_ordinary(entry, true, now)
		_separate_collect.append(entry)
	else: _collect.append(entry)
	_stats.enqueued += 1
	return true


# A nonnegative result counts one refusal and reports the queued snapshot.
# Otherwise the caller must enter normal admission, including first-frame pruning.
func _refused_queue_size(raw: Dictionary) -> int:
	var frame := Engine.get_process_frames()
	var pending := _budget.pending_events + _legacy_queue.size()
	var full := pending >= max_queue_events
	if not (full and _last_prune_frame == frame):
		if _work._ordinary_exhausted_frame != frame: return -1
		if not full and _count_limited_admission_enabled and _work.has_ordinary_slot(): return -1
		if not full and _can_capture_forecast(raw, frame): return -1

	# Only classify when blocked. Aliases, priority and padded health names
	# still go through normal admission. A sync timeout depends on its payload.
	var name: Variant = raw.get("event_name", "")
	if name == "" and not raw.has("event_name"): return -1
	if name in PRIORITY_EVENT_NAMES: return -1
	if name == "gamewave.sync_health" and _is_terminal_sync_timeout(raw): return -1
	if not name is String or name.length() > _SNAPSHOT_EVENT.length():
		if _is_health_event_name(name): return -1
	if _closed or (not is_instance_valid(_provider) and not _supports_separate_batch_provider()): return -1

	if full: _capacity_refused_events += 1
	else: _ordinary_cpu_refused_events += 1
	# Pending includes both physically live batches.
	return pending - _in_flight_events - _separate_in_flight_events


static func _is_loading_heartbeat(event: Dictionary) -> bool:
	if event.get("event_name") != EFFECTIVE_EVENT: return false
	var payload: Variant = event.get("payload")
	return payload is Dictionary and payload.get("reason") == "loading"


static func _is_effective_span(event: Dictionary) -> bool:
	return event.get("event_name") == EFFECTIVE_EVENT and not _is_loading_heartbeat(event)


# Only the SDK's low-frequency timer and exit boundary use session delivery.
# Input history and other potentially bursty boundaries remain ordinary.
static func _is_periodic_interval(event: Dictionary) -> bool:
	if event.get("event_name") != EFFECTIVE_EVENT: return false
	var payload: Variant = event.get("payload")
	return payload is Dictionary and payload.get("reason") is String and payload.reason in ["interval", "loading"]


static func _uses_session_delivery(event: Dictionary) -> bool:
	var name: Variant = event.get("event_name", "")
	if name == GAMEPLAY_ERROR: return false
	if name != EFFECTIVE_EVENT: return name in SESSION_EVENT_NAMES
	var payload: Variant = event.get("payload")
	return payload is Dictionary and payload.get("reason") is String and payload.reason in ["interval", "loading", "stopped"]


# A CPU refusal can precede encoding. Only use the count as evidence
# when live requests and a bounded, non-replaceable session prefix fill
# every slot. Otherwise keep the ordinary replacement and byte checks.
func _exit_prefix_full() -> bool:
	var needed := max_queue_events - _in_flight_events - _separate_in_flight_events
	if needed > _work.SESSION_EVENTS or needed > _separate_queue.size(): return false
	for index in needed:
		var entry: QueueEntry = _separate_queue[index]
		if not entry.session_event or entry.periodic: return false
	return true


func _join_gameplay_stop(event: Dictionary, timer: TimerPreparation) -> void:
	if _exit_prefix_full(): timer.waiting_bytes = maxi(1, timer.waiting_bytes)
	timer.direct_exit = _exit_delivery == null
	if _exit_delivery != null:
		_exit_delivery.expect(event)
		_exit_delivery.waiting_bytes = maxi(_exit_delivery.waiting_bytes, timer.waiting_bytes)


# Skip repeat encoding and provider callbacks while the original size
# still cannot fit. Admission rechecks the actual size before committing.
func _can_retry_boundary(preparation: TimerPreparation, input: bool) -> bool:
	return _boundary_capacity(1, not input) > 0 and _has_admission_room(preparation)


func _has_admission_room(preparation: TimerPreparation) -> bool:
	return _budget.pending_events + _legacy_queue.size() < max_queue_events \
		and _budget.pending_bytes + preparation.waiting_bytes <= _budget.configured_queue_bytes


# Temporary pressure counts as a loss only if the original span expires.
func _drop_boundary(preparation: TimerPreparation) -> void:
	if preparation.waiting_bytes > 0: _budget.counters.overflow_events += 1
	_stat_dropped += 1


# A dynamic adapter can change its labels on the next call. Read only
# at observation time, using the same allowance as admission.
func _capture_waiting_observation(preparation: TimerPreparation, session := true) -> void:
	if _work.remaining(session) <= 0: return
	var started := _work.now_usec()
	preparation.capture(_current_context())
	_work.finish(started, session)


func _submit(events: Variant, captured_scope: ClientErrorCapture.Scope = null,
		single_emit_counted := false, recovery: ObservationRoute = null, early_startup := false,
		defer_interval_overflow := false, forecast_capture := false, timer: TimerPreparation = null) -> SdkDataResult:
	var admission_started := _work.now_usec()
	var prepared: BizEvents.Prepared
	if recovery != null:
		prepared = recovery.business_input
		recovery.business_input = null
	if defer_interval_overflow: _deferred_interval_bytes = 0
	if _closed:
		return Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409)
	if not is_instance_valid(_provider) and not _supports_separate_batch_provider():
		var count: int = events.size() if events is Array else 1
		return Result.failure("TELEMETRY_UNSUPPORTED", "This multiplayer-service does not provide the client Telemetry endpoint", 501, {"events": count})
	_work.time_remaining()
	var spent_before := _work.used_usec()
	var prevalidated: bool = _staged_encoding_enabled and prepared != null and is_same(events, prepared.data) \
			and _work.payload_bytes >= prepared.wire_bytes + 3 and _budget.payload_visit_limit >= 27
	var single_health: bool = events is Dictionary and (_is_health_event_name(events.get("event_name", events.get("type", events.get("name", "")))) or _is_terminal_sync_timeout(events))
	# Passive log storms commonly arrive one event at a time. Refuse those
	# without allocating a batch plan, scanning queues or normalizing payloads.
	if events is Dictionary and not single_health and not PRIORITY_EVENT_NAMES.has(events.get("event_name", "")):
		var pending := _budget.pending_events + _legacy_queue.size()
		var full := pending >= max_queue_events
		# A refused ordinary record cannot use freed priority capacity. Revisit
		# expiry at most once this frame; upload still fences every candidate.
		if full and _last_prune_frame != Engine.get_process_frames() and _work.time_remaining() > 0:
			var prune_started := _work.now_usec()
			_prune_for_work(Time.get_ticks_msec(), prune_started + _work.time_remaining())
			_work.charge(_work.now_usec() - prune_started)
			pending = _budget.pending_events + _legacy_queue.size()
			full = pending >= max_queue_events
		if full or (_work.remaining() == 0 and not (_count_limited_admission_enabled and _work.has_ordinary_slot()) \
				and not _can_capture_forecast(events, Engine.get_process_frames(), prevalidated)):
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
	var result := AdmissionReceipt.new(0)
	var outer_deadline := _admission_deadline_usec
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
		# The same callback may now return a different session. A timer
		# waiting behind another report may never have had a funded read.
		if recovery != null and timer != null and timer.dynamic_context and not timer.captured:
			_stat_dropped += 1
			filtered += 1
			continue
		# The capability and context callbacks below can synchronously
		# replace the account even on the timer's first admission.
		var periodic: bool = raw_name == EFFECTIVE_EVENT and _is_periodic_interval(event)
		var interval_owner := _playtime_owner() if periodic or timer != null else ""
		# The server rejects batches carrying event names outside its allow-list
		# (400 event_name_not_allowed). Dropping them here keeps the rest of the
		# pipeline clean instead of burning retries on a permanent rejection.
		var raw_name_str := str(raw_name).strip_edges()
		var raw_is_loading_hb: bool = raw_name_str == EFFECTIVE_EVENT and event is Dictionary and _is_loading_heartbeat(event)
		if not is_event_name_allowed(str(raw_name)) or (raw_name_str == EFFECTIVE_EVENT and not (_accepts_loading_heartbeat() if raw_is_loading_hb else _accepts_effective_playtime())):
			filtered += 1
			continue
		var name := str(raw_name).strip_edges()
		# Only the validated, bounded game API may admit the reserved name.
		var business := name == BizEvents.EVENT
		if business and (recovery == null or not recovery.business_valid.is_valid()):
			filtered += 1
			continue
		if name in _RUNTIME_EVENTS and (not _routes_separately(name) or not _supports_session_capability(_runtime_event_capability(name))):
			filtered += 1
			continue
		var session_event := _uses_session_delivery(event)
		# Ordinary short spans can retry temporary capacity pressure.
		# A Web closing gap stays with the exit FIFO and its original policy.
		var short_span := timer != null and not timer.boundary and not session_event and name == EFFECTIVE_EVENT
		var terminal_sync := _is_terminal_sync_timeout(event)
		var health_event: bool = _is_health_event_name(raw_name) or terminal_sync
		if not session_event and not health_event and _budget.pending_events + _legacy_queue.size() >= max_queue_events:
			if short_span:
				# The count limit alone prevented any size measurement.
				timer.waiting_bytes = 1
				result._retryable_admission = true
				rejected += 1
				continue
			_budget.counters.overflow_events += 1
			_stat_dropped += 1
			rejected += 1
			continue
		# Timer reports can wait for a fresh frame. Leave the four reserved
		# admissions for lifecycle, running time and the final segment.
		var reserve_cpu := (session_event and not periodic) or terminal_sync
		if timer != null and not timer.current(self):
			_stat_dropped += 1
			filtered += 1
			continue
		var retain_ready := _deferred_admission_enabled and input_count == 1 and not _host_exiting \
				and not session_event and not health_event and name not in PRIORITY_EVENT_NAMES \
				and captured_scope == null and recovery == null
		# A business observation already owns a validated route. Client errors
		# retain their captured scope. Neither needs a second retry queue.
		var stage: bool = _staged_encoding_enabled and input_count == 1 and not _host_exiting \
				and not session_event and not health_event and name not in PRIORITY_EVENT_NAMES \
				and (recovery == null or business) and get_script() == PlatformTelemetry
		var by_count: bool = _count_limited_admission_enabled and not session_event and not terminal_sync \
				and captured_scope == null and (timer == null or short_span) and _count_limited(name) \
				and (name != EFFECTIVE_EVENT or event.get("event_name") == EFFECTIVE_EVENT) \
				and not (name == "gamewave.sync_health" and event.get("payload") is Dictionary and event.payload.get("event_type") == "sync_lifecycle_timeout") \
				and (single_emit_counted or _work.has_ordinary_slot())
		# A periodic span can use an ordinary slot after time runs out.
		# Only a live observer may claim the shared overflow turn, before
		# normalization callbacks. Never borrow a session admission.
		var span_turn := false
		if timer != null and timer.allow_span_turn and _count_limited(name) and _span_headroom():
			span_turn = _work.take_playtime_slot()
			by_count = span_turn or _work.has_ordinary_slot()
			if by_count: reserve_cpu = false
		var available_usec: int
		if by_count:
			# Reserve before context callbacks. Nested submits see the occupied slot.
			if not single_emit_counted and not span_turn: _work.finish_staged()
			available_usec = _work.time_remaining()
		elif single_emit_counted: available_usec = _work.time_remaining(reserve_cpu)
		elif reserve_cpu: available_usec = _work.remaining(true)
		elif health_event or periodic: available_usec = _work.health_remaining()
		else: available_usec = _work.remaining(false)
		if not by_count and available_usec == 0 and (retain_ready or stage) and _can_capture_forecast(event, Engine.get_process_frames(), prevalidated):
			available_usec = _work.take_capture_time()
			forecast_capture = available_usec > 0
		if not by_count and available_usec == 0:
			_refuse_admission_cpu(result)
			rejected += 1
			continue
		var event_started := _work.now_usec()
		var preparation_usec := available_usec
		if not session_event and not health_event:
			preparation_usec = _work.preparation_limit(available_usec)
		_admission_deadline_usec = 0 if by_count else event_started + preparation_usec
		if captured_scope != null and _diagnostic_provenance_retired(captured_scope):
			_stat_dropped += 1
			rejected += 1
			continue
		result._measured_payload_bytes = -1
		result._measure_nested = stage
		result._flat_worker_payload = false
		result._allow_small_snapshot = (stage or (retain_ready and _background_enabled)) \
				and (by_count or preparation_usec >= _work.MIN_CAPTURE_USEC) and event.size() <= 32
		var staging_revision := _staging_revision
		var static_source: bool = retain_ready and _background_enabled and not batch_input and not single_emit_counted and not _context_provider.is_valid() \
				and raw_name == name and _plain_input(event)
		var normalized: Dictionary
		# The business schema has ten fixed fields and two flat maps with at
		# most 16 scalar values combined. Preserve stricter caller limits by
		# using the original sanitizer when its traversal might truncate.
		if stage and business and prevalidated and (by_count or preparation_usec >= BUSINESS_CAPTURE_USEC):
			result._measured_payload_bytes = prepared.wire_bytes
			normalized = _event_envelope(event, name, _current_context(), event.payload, null, true, result)
		else:
			normalized = _normalize_event(event, captured_scope, result, timer)
		if by_count or single_emit_counted: _work.charge(_work.now_usec() - event_started, reserve_cpu)
		else: _work.finish(event_started, reserve_cpu)
		if normalized.is_empty():
			rejected += 1
			continue
		# The last normalization primitive may have crossed the cutoff.
		# Only an already sanitized, precisely measurable standard snapshot
		# may continue. Never start a full payload encoding on that path.
		var late_snapshot := _admission_expired()
		var measured_payload := result._measured_payload_bytes
		if late_snapshot and (measured_payload < 0 or measured_payload > MAX_DEFERRED_BYTES \
				or (not stage and (not retain_ready or normalized.has("entry_context") or normalized.has("app_context")))):
			_refuse_admission_cpu(result)
			rejected += 1
			continue
		# Bind diagnostics to the account without changing their routing or priority.
		var needs_owner: bool = business or normalized.event_name in SESSION_EVENT_NAMES or normalized.event_name == "commerce_products_failed"
		var owner := _playtime_owner() if needs_owner else ""
		if (periodic or timer != null) and owner != interval_owner:
			filtered += 1
			continue
		if needs_owner and owner.is_empty():
			rejected += 1
			continue
		var routed_separately := _routes_separately(str(normalized.get("event_name", "")))
		if recovery != null and not routed_separately:
			filtered += 1
			continue
		# Direct collectors cannot add a signed launch. Negotiated host
		# bridges attach their own proof after receiving the sanitized batch.
		if business and ((recovery.require_business_proof and not normalized.has("entry_context")) \
				or normalized.payload != event.payload or normalized.payload.play_channel != _launch_channel):
			filtered += 1
			continue
		if normalized.event_name in _RUNTIME_EVENTS and (not routed_separately or not _has_runtime_attempt(normalized)):
			filtered += 1
			continue
		if normalized.event_name == "gamewave.client_lifecycle" and normalized.get("payload") is Dictionary \
				and normalized.payload.has("platform_loaded_at") and not _accepts_gameload_status():
			normalized.payload.erase("platform_loaded_at")
		if not routed_separately and not is_instance_valid(_provider):
			rejected += 1
			continue
		var legacy_route := not routed_separately and not _supports_batch_provider()
		if legacy_route:
			retain_ready = false
			if forecast_capture or late_snapshot:
				_refuse_admission_cpu(result)
				rejected += 1
				continue
		var tracked_provenance := captured_scope != null and captured_scope.provenance_tracked
		var payload_play_session := ""
		var normalized_payload: Variant = normalized.get("payload")
		if normalized_payload is Dictionary and normalized_payload.get("play_session_id") is String:
			payload_play_session = str(normalized_payload.get("play_session_id", "")).strip_edges()
		var effective_play_session := captured_scope.play_session_id if tracked_provenance and not captured_scope.play_session_id.is_empty() else (
			payload_play_session if normalized.event_name == ClientErrorCapture.EVENT else "")
		var effective_subject := captured_scope.entry_subject if tracked_provenance else (
			str(_current_context().get("player_id", "")) if business or not effective_play_session.is_empty() else "")
		# Staging can outlive the current login even without a worker.
		# An empty owner must also be compared on a subsequent login.
		var bind_ordinary_owner := stage or (not session_event and not health_event and (
				_background_enabled or _budget.unbounded_batch_target_enabled or retain_ready))
		var effective_owner := owner
		if effective_owner.is_empty():
			if tracked_provenance and not captured_scope.playtime_owner.is_empty():
				effective_owner = captured_scope.playtime_owner
			elif not effective_play_session.is_empty() or (bind_ordinary_owner and not retain_ready):
				effective_owner = _playtime_owner()
		var effective_channel := captured_scope.channel_generation if tracked_provenance else (
			_channel_generation if (stage or business or normalized.event_name in _RUNTIME_EVENTS or normalized.has("app_context") or not effective_play_session.is_empty() or _is_loading_heartbeat(normalized)) else -1)
		var effective_entry_gen := captured_scope.entry_context_generation if tracked_provenance else (
			_entry_context_generation if (business or normalized.has("entry_context") or normalized.has("app_context") or not effective_play_session.is_empty()) else -1)
		if legacy_route:
			if not _supports_legacy_provider():
				rejected += 1
				continue
			if timer != null and not timer.current(self):
				_stat_dropped += 1
				filtered += 1
				continue
			# Explicit legacy adapters retain their own emit/flush contract. The
			# SDK HTTP providers always use the bounded batch path below.
			if _budget.pending_events + _legacy_queue.size() >= max_queue_events:
				rejected += 1
				_stat_dropped += 1
			else:
				_legacy_queue.append(LegacyEntry.new(normalized, effective_channel, effective_entry_gen, effective_owner, effective_subject, effective_play_session))
				if normalized.event_name == "gamewave.monitoring_snapshot":
					var legacy_sw: Variant = normalized.get("payload", {}).get("shader_warmup")
					result._admitted_shader_warmup_count = (legacy_sw as Array).size() if legacy_sw is Array else 0
				accepted += 1
			continue
		var encoding_started := _work.now_usec()
		var mobile_log := _uses_mobile_log(routed_separately)
		var runtime_metadata := _uses_runtime_versions(routed_separately)
		# Only an isolated timer may start a worker turn. When other records
		# are waiting, leave the shared worker free for their batch. Exit
		# boundaries and bursty input history still encode synchronously.
		var timer_ready := timer != null and not timer.boundary and not short_span and not early_startup \
				and (periodic or name == "gamewave.playtime") \
				and _budget.pending_events == 0 and _encoding == null
		# For tiny signed diagnostics a native encode costs less than a second
		# traversal of the signed header plus a worker round trip. Still permit
		# a delayed turn when only the forecast or the cutoff blocks it.
		var staged: bool = stage and measured_payload >= 0 and measured_payload <= MAX_DEFERRED_BYTES and not mobile_log \
				and (forecast_capture or late_snapshot or business or measured_payload > 256 or not normalized.has("entry_context"))
		# An exact nested measurement alone cannot qualify a record for
		# the older, larger flat worker allowance.
		var deferred := staged or (_background_enabled and result._flat_worker_payload and not mobile_log \
				and (timer_ready or (name not in SESSION_EVENT_NAMES and recovery == null)) \
				and not health_event and not _host_exiting \
				and not normalized.has("entry_context") and not normalized.has("app_context"))
		if late_snapshot and not deferred:
			_refuse_admission_cpu(result)
			rejected += 1
			continue
		var encoded_json := "" if deferred else EnvelopeCodec.encode_event(normalized, mobile_log, runtime_metadata)
		var size := EnvelopeCodec.standard_event_bytes(normalized, measured_payload, runtime_metadata) if deferred else encoded_json.to_utf8_buffer().size()
		if (late_snapshot or forecast_capture) and size > MAX_DEFERRED_BYTES:
			_refuse_admission_cpu(result)
			rejected += 1
			continue
		if deferred and (size > EventEncoder.MAX_BYTES or (staged and size > MAX_DEFERRED_BYTES)):
			deferred = false
			encoded_json = EnvelopeCodec.encode_event(normalized, false, runtime_metadata)
			size = encoded_json.to_utf8_buffer().size()
		var fits := _encoded_event_fits(normalized, size)
		if not fits and normalized.event_name == "gamewave.monitoring_snapshot" and not _admission_expired():
			_compact_snapshot(normalized)
			encoded_json = EnvelopeCodec.encode_event(normalized, mobile_log, runtime_metadata)
			size = encoded_json.to_utf8_buffer().size()
			fits = _encoded_event_fits(normalized, size)
		# Finish the immutable snapshot and its exact size before consulting
		# the owner. A slow host callback can consume the rest of this frame.
		_work.charge(_work.now_usec() - encoding_started, reserve_cpu)
		if retain_ready and effective_play_session.is_empty() and not needs_owner:
			effective_owner = _playtime_owner()
		if _closed: return Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409)
		var now := Time.get_ticks_msec()
		# A completed record can occupy its normal queue slot without another
		# sweep, serialization or caller retry. Never publish a partial snapshot.
		var delay_dispatch := forecast_capture or late_snapshot or _admission_expired()
		if not delay_dispatch and (not retain_ready or _budget.pending_events > 0):
			_prune_for_work(now, _admission_deadline_usec)
			if _closed: return Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409)
			delay_dispatch = _admission_expired()
		if delay_dispatch and ((not retain_ready and not stage) or size > MAX_DEFERRED_BYTES):
			_refuse_admission_cpu(result)
			rejected += 1
			continue
		# A provider callback can rotate the route or retire this observation
		# during exit. Retirement already counted the loss, even on a full queue.
		if recovery != null and (not recovery.admission_open or not recovery.current(self) or recovery.owner != owner):
			filtered += 1
			continue
		if timer != null and not timer.current(self):
			_stat_dropped += 1
			filtered += 1
			continue
		if not fits or size > 65536:
			_budget.counters.oversize_events += 1
			_stat_dropped += 1
			rejected += 1
			continue
		# Business traffic cannot borrow the last health slot or the
		# session capacity. A stalled destination must stay bounded too.
		if business and (_budget.pending_events + _legacy_queue.size() >= max_queue_events - 1 \
				or _budget.pending_bytes + size > _budget.configured_queue_bytes / 2):
			_budget.counters.overflow_events += 1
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
		if _uses_session_delivery(normalized) or _is_terminal_sync_timeout(normalized):
			replacement = _session_replacement(size, not _is_periodic_interval(normalized))
		var replacement_count := replacement.entries.size() if replacement != null else 0
		var replacement_bytes := replacement.bytes if replacement != null else 0
		# Only bounded SDK continuations can wait for transient capacity.
		# No partial eviction, extra queue credit or loss per retry.
		# A mobile local entry may retry capacity without early upload credit.
		var mobile_startup := timer != null and timer.startup and not timer.boundary
		# A recovered launch can use the last slot ahead of a negotiated
		# tail. Keep that exact tail eligible for the existing exit FIFO.
		var mobile_tail: bool = _exit_delivery != null and _exit_delivery.pending.has(normalized.event_id) \
				and ((normalized.payload is Dictionary and normalized.payload.get("platform") in ["android", "ios"]) \
				or _exit_delivery.mobile_pending.has(normalized.event_id))
		var pending_tail := timer != null and (timer.direct_exit or timer.gameplay_stop_frame >= 0)
		if ((defer_interval_overflow and periodic) or ((mobile_startup or mobile_tail or pending_tail or short_span) and size <= _budget.configured_queue_bytes)) \
				and not batch_input and (_budget.pending_events - replacement_count + _legacy_queue.size() >= max_queue_events \
				or _budget.pending_bytes - replacement_bytes + size > _budget.configured_queue_bytes):
			if mobile_tail: _exit_delivery.waiting_bytes = size
			elif mobile_startup or short_span or pending_tail: timer.waiting_bytes = size
			else: _deferred_interval_bytes = size
			result._retryable_admission = true
			rejected += 1
			continue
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
		if replacement != null: _commit_session_replacement(replacement)
		if early_startup and mobile_startup and _exit_delivery != null and _budget.pending_events + _legacy_queue.size() >= max_queue_events:
			_exit_delivery.startup_full_frame = Engine.get_process_frames()
		var queued := QueueEntry.new(normalized, size, now, encoded_json, mobile_log, runtime_metadata, deferred)
		# Only the playtime observer can supply the admission token.
		queued.observed_playtime = short_span or (timer != null and not timer.boundary and (queued.periodic \
				or (name == "gamewave.playtime" and normalized.payload.get("reason") == "interval")))
		if staged and deferred: _staged_encodings += 1
		# Coalesce late admissions into one frame wake. A resumed send can
		# still run if new admissions have already spent that frame's time.
		if delay_dispatch or (by_count and _work.remaining() == 0):
			_deferred_admissions += 1
			_deferred_frame[int(routed_separately)] = Engine.get_process_frames()
		if _is_effective_span(normalized): _effective_diagnostics.admitted += 1
		queued.recovery = recovery
		queued.playtime_owner = effective_owner
		queued.owner_bound = not effective_owner.is_empty() or bind_ordinary_owner
		queued.channel_generation = effective_channel
		queued.entry_context_generation = effective_entry_gen
		queued.captured_subject = effective_subject
		queued.play_session_id = effective_play_session
		queued.admitted_pause_ms = _budget.paused_ms(now)
		queued.admitted_playtime_suspend_ms = _budget.playtime_suspended_ms(now)
		if name == _SNAPSHOT_EVENT: _mark_snapshot_admission(queued)
		_wake_new_ordinary(queued, routed_separately, now)
		if _background_enabled and not session_event and not health_event and recovery == null \
				and not _host_exiting and _flush_operation == null and not queued.exit_critical:
			if routed_separately: _separate_collect.append(queued)
			else: _collect.append(queued)
			if deferred and not delay_dispatch \
					and static_source and _deferred_admission_enabled and staging_revision == _staging_revision and not _context_provider.is_valid() \
					and _entry_context == null and _runtime_app.is_empty() and not _context.has("entry_context") \
					and name not in [ClientErrorCapture.EVENT, "gamewave.sync_health", "commerce_products_failed"] \
					and size <= MAX_DEFERRED_BYTES and effective_owner.length() <= 256 and get_script() == PlatformTelemetry:
				_staging = StagingHeader.new(queued, size - _variable_bytes(normalized, measured_payload), routed_separately)
		elif routed_separately:
			_separate_queue.append(queued)
			if early_startup and queued.startup_event and not batch_input:
				queued.early_startup = true
				_startup_pending = true
				# Replace a sleeping ordinary timer, never a destination cooldown.
				_invalidate_drain(true)
				if _separate_waiting_for_credit or _separate_blocked_ms == 0:
					_set_next_drain(true, 0)
		else: _queue.append(queued)
		if normalized.event_name == "gamewave.monitoring_snapshot":
			_budget.monitor_admitted(now)
			var admitted_sw: Variant = normalized.get("payload", {}).get("shader_warmup")
			result._admitted_shader_warmup_count = (admitted_sw as Array).size() if admitted_sw is Array else 0
		accepted += 1
	# Wake the existing capacity drain even when the CPU limit masked
	# a full queue. A measured size, when available, is more precise.
	if result._retryable_admission and not batch_input and _exit_prefix_full():
		if timer != null and timer.direct_exit:
			timer.waiting_bytes = maxi(1, timer.waiting_bytes)
		elif _exit_delivery != null and _exit_delivery.pending.has(events.get("event_id", "")):
			_exit_delivery.waiting_bytes = maxi(1, _exit_delivery.waiting_bytes)
	# Count rejected/dropped normalization too: overload must remain visible.
	_work.charge_scope(admission_started, spent_before)
	_admission_deadline_usec = outer_deadline
	_stats["enqueued"] = int(_stats["enqueued"]) + accepted
	if filtered > 0:
		_stats["filtered"] = int(_stats.get("filtered", 0)) + filtered
	if accepted > 0 and (_supports_batch_provider() or _supports_separate_batch_provider()):
		_schedule_drain()
		_schedule_separate_drain()
	if accepted > 0 and not _legacy_queue.is_empty() and _supports_legacy_provider():
		_drain_legacy_deferred.call_deferred()
	# These counts are newly computed scalars, not caller-owned data requiring
	# a second map and deep copy through the general result factory.
	result.data["queued"] = _budget.pending_events + _legacy_queue.size() - _in_flight_events - _separate_in_flight_events
	result.data["accepted"] = accepted
	result.data["rejected"] = rejected
	result.data["filtered"] = filtered
	# Queue scheduling and the caller's detached receipt are admission work too.
	# Charge them before another same-frame call can consume the allowance.
	var elapsed := _work.now_usec() - admission_started
	_budget.counters.admission_usec += elapsed
	_budget.counters.max_admission_usec = maxi(_budget.counters.max_admission_usec, elapsed)
	# A completed ordinary attempt predicts whether another is useful in this
	# allowance. Priority/batch records and fast refusals never train the hint.
	if not forecast_capture and events is Dictionary and not single_health and events.get("event_name", "") not in PRIORITY_EVENT_NAMES:
		_work.observe_admission(elapsed)
	_work.charge_scope(admission_started, spent_before)
	return result


# Host providers advertising this capability attach the signed launch themselves.
# A direct HTTP route cannot fill in a missing proof after admission.
func _has_runtime_attempt(event: Dictionary) -> bool:
	if not event.has("entry_context"): return not _uses_separate_http()
	# Keep signed IDs authoritative. Only an absent or empty ID permits the
	# ordinary observation frozen with this event, including on retry.
	var attempt: Variant = event.entry_context.payload.get("play_attempt_id", "")
	if attempt is String and attempt.is_empty():
		attempt = event.get("app_context", {}).get("play_attempt_id")
	return EntryContextSnapshot.identifier(attempt)


static func _runtime_event_capability(event_name: String) -> String:
	return "gameload_status" if event_name == LOAD_RESULT else "client_runtime_events"


func _accepts_effective_playtime() -> bool:
	if not _routes_separately(EFFECTIVE_EVENT) or not is_event_name_allowed(EFFECTIVE_EVENT): return false
	return _supports_session_capability("effective_playtime")


func _accepts_gameload_status() -> bool:
	if not _routes_separately(LOAD_RESULT) or not is_event_name_allowed(LOAD_RESULT): return false
	return _supports_session_capability("gameload_status")


func _accepts_loading_heartbeat() -> bool:
	if not _routes_separately(EFFECTIVE_EVENT) or not is_event_name_allowed(EFFECTIVE_EVENT): return false
	return _supports_session_capability("loading_heartbeat")


func _supports_session_capability(capability: String) -> bool:
	var generation := _separate_provider_generation
	var supported := false
	if _separate_provider.has_method("get_lifecycle_context"):
		var metadata: Variant = _separate_provider.get_lifecycle_context()
		supported = metadata is Dictionary and metadata.get(capability) == true
	elif _session_route_supported.is_valid():
		supported = _session_route_supported.call(_separate_provider, capability)
	if capability in ["client_runtime_events", "gameload_status", "loading_heartbeat"]:
		if not _runtime_channel_provider.is_valid(): return false
		_observe_launch_channel(_runtime_channel_provider.call())
		if _launch_channel != "public": return false
	return supported and not _closed and generation == _separate_provider_generation

## True when this event name uploads to the separate telemetry host instead of
## the control plane. A separate destination has to exist and declare the name.
func _routes_separately(event_name: String) -> bool:
	# A tokenless Host can vouch for this one envelope without enabling
	# other traffic on a previously unconfigured Collector.
	if _business_only_provider and event_name != BizEvents.EVENT: return false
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
		return await _flush_legacy_provider(timeout_seconds)
	return await _flush_batches(timeout_seconds)


func _drain_exit_capacity(timeout_seconds: float, waiting_bytes := 0) -> void:
	# A small queue can fill again after each admission. Do not retry
	# an unsuccessful capacity drain until new work has been admitted.
	if _capacity_drain_at == _stats.enqueued: return
	_capacity_drain_at = _stats.enqueued
	var required_bytes := waiting_bytes if waiting_bytes > 0 else _deferred_interval_bytes
	if _exit_delivery != null: _exit_delivery.waiting_bytes = 0
	# Keep the shared drain running. Once a slot opens, admission must
	# proceed even if the other destination is still backing off.
	if _flush_operation == null:
		_flush_batches(timeout_seconds, true)
	var tree := Engine.get_main_loop()
	while tree is SceneTree and _flush_operation != null and not _closed \
			and (_budget.pending_events + _legacy_queue.size() >= max_queue_events \
				or _budget.pending_bytes + required_bytes > _budget.configured_queue_bytes):
		await tree.process_frame


# Exit may first need a slot for a deferred interval or startup event.
# Keep the legacy flush for the final pass after admission.
func _flush_batches(timeout_seconds: float, capacity_only := false) -> SdkDataResult:
	# Explicit flushes own a deadline. Retire an outstanding job without
	# joining its thread, then use the ordinary bounded synchronous path.
	if _encoding != null: _stop_encoder()
	_prepared_batch = null
	_publish_captures(true)
	var operation := _flush_operation
	if operation == null:
		operation = BatchFlush.new()
		operation.capacity_only = capacity_only
		_flush_operation = operation
		_drain_until_empty(operation, timeout_seconds if timeout_seconds >= 0.0 else default_flush_timeout_seconds)
	elif not capacity_only and operation is BatchFlush:
		# A public flush joining the drain still requires the full contract.
		operation.capacity_only = false
	if (operation.result == null):
		await operation.finished
	if _flush_operation == operation:
		_flush_operation = null
	return operation.result


# Local only. The regular monitoring report deliberately uses a different projection.
func _effective_playtime_stats() -> Dictionary:
	var result: Dictionary = _effective_clock_stats.call() if _effective_clock_stats.is_valid() else {}
	_effective_diagnostics.append_to(result, _queued_spans())
	return result


# Bounded by the shared queue capacity (256), only on explicit reads and close.
func _queued_spans() -> int:
	if _effective_diagnostics.admitted == 0: return 0
	var count := 0
	for queue: Array in [_queue, _collect, _separate_queue, _separate_collect]:
		for entry: QueueEntry in queue:
			if _is_effective_span(entry.event): count += 1
	return count


func stats() -> Dictionary:
	var result := _stats.duplicate(true)
	result["dropped"] = _stat_dropped + _capacity_refused_events + _ordinary_cpu_refused_events
	result["queued"] = _queue.size() + _legacy_queue.size() + _separate_queue.size() + _collect.size() + _separate_collect.size()
	result["separate_queued"] = _separate_queue.size() + _separate_collect.size()
	result["encoded_off_thread"] = _encoded_off_thread
	result["batches_off_thread"] = _batches_off_thread
	result["encoder_failures"] = _encoder_failures
	result["worker_http_requests"] = _worker_http_requests
	result["deferred_admissions"] = _deferred_admissions
	result["staged_encodings"] = _staged_encodings
	result["separate_destination"] = _supports_separate_batch_provider()
	result["batch_provider"] = _supports_batch_provider()
	result["delivery"] = _monitoring_delivery_snapshot()
	result["effective_playtime"] = _effective_playtime_stats()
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
	_effective_diagnostics.closed_pending += _queued_spans() + _effective_diagnostics.in_flight
	_effective_diagnostics.in_flight = 0
	_invalidate_burst()
	if is_instance_valid(_client_errors):
		_client_errors.stop()
		_client_errors.queue_free()
		_client_errors = null
	_closed = true
	_cancel_exit_snapshot()
	_exit_metrics = null
	_exit_uploads_held = false
	_stop_encoder()
	_collect.clear()
	_separate_collect.clear()
	_invalidate_drain(false)
	_invalidate_drain(true)
	for timer: Timer in [_primary_wake, _separate_wake]:
		if is_instance_valid(timer): timer.queue_free()
	_primary_wake = null
	_separate_wake = null
	_closed_generation += 1
	_selection_revision += 1
	_exit_route_failures.clear()
	detach_events()
	var operation := _flush_operation
	_flush_operation = null
	_cancel_flush(operation)
	_requests.cancel()
	_provider = null
	_separate_provider = null
	_separate_retry_backoff = false
	_separate_retry_after_ms = 0
	_exit_receipt = null
	_separate_exit_receipt = null
	_exit_handoff = null
	_separate_exit_handoff = null
	_exit_direct_degraded_generation = -1
	_exit_direct_degraded_destination = ""
	_separate_exit_direct_degraded_generation = -1
	_separate_exit_direct_degraded_destination = ""
	_exit_direct_body_capped_generation = -1
	_exit_direct_body_capped_destination = ""
	_separate_exit_direct_body_capped_generation = -1
	_separate_exit_direct_body_capped_destination = ""
	_host_exit_background_deadline_ms = 0
	_in_flight_critical = false
	_legacy_flush_pending = false
	_legacy_flushing = false
	_legacy_flush_deadline_ms = 0
	_queue.clear()
	_in_flight_events = 0
	_separate_in_flight_events = 0
	_legacy_queue.clear()
	_separate_queue.clear()
	_startup_pending = false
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


func _flush_legacy_provider(timeout_seconds: float = -1.0) -> SdkDataResult:
	var effective_timeout := timeout_seconds if timeout_seconds >= 0.0 else default_flush_timeout_seconds
	var timeout_ms := int(ceil(maxf(effective_timeout, 0.0) * 1000.0))
	var strict_deadline := timeout_ms > 0
	var deadline_ms := Time.get_ticks_msec() + timeout_ms
	_start_legacy_queue()
	if not _legacy_queue.is_empty():
		return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry is waiting for its source identity", 408, {"queued": _legacy_queue.size()})
	var operation := _flush_operation
	if operation == null:
		operation = Pending.new()
		_flush_operation = operation
		_run_legacy_flush(operation, deadline_ms, strict_deadline)
	if (operation.result == null):
		await operation.finished
	if _flush_operation == operation:
		_flush_operation = null
	return operation.result


func _drain_legacy_deferred() -> void:
	if _closed or not _supports_legacy_provider():
		return
	_start_legacy_queue()


func _start_legacy_queue() -> void:
	if _closed or not _supports_legacy_provider():
		return
	_refresh_launch_channel()
	_update_entry_context_subject()
	var current_playtime_owner := _playtime_owner()
	for _index in _legacy_queue.size():
		if _closed or _legacy_queue.is_empty(): break
		var entry: LegacyEntry = _legacy_queue.pop_front()
		if not is_event_name_allowed(str(entry.event.get("event_name", ""))):
			_stats.filtered += 1
			continue
		var status := _queued_entry_status(entry.event, entry.channel_generation, entry.entry_context_generation,
			entry.playtime_owner, entry.captured_subject, entry.play_session_id, current_playtime_owner)
		if status == "drop":
			_stat_dropped += 1
		elif status == "wait":
			_legacy_queue.append(entry)
		else:
			_note_legacy_emit()
			_requests.invoke_from(_provider, "emit", [str(entry.event.get("event_name", "")), entry.event.duplicate(true)])


func _note_legacy_emit() -> void:
	# A public flush can already be in flight when the host starts exiting.
	# Its snapshot cannot cover an emit that happened after the call.
	if _flush_operation is BatchFlush: _flush_operation.legacy_covers_emits = false
	if _host_exiting and _supports_separate_batch_provider(): _legacy_flush_pending = true


func _legacy_provider_active(require_emit: bool) -> bool:
	return _supports_legacy_provider() if require_emit else (is_instance_valid(_provider) and not _supports_batch_provider())


func _deadline_reached(deadline_ms: int, strict_deadline: bool) -> bool:
	var now := Time.get_ticks_msec()
	return now >= deadline_ms if strict_deadline else now > deadline_ms


func _await_legacy_requests_until(operation: RefCounted, deadline_ms: int, require_emit := true, strict_deadline := true) -> SdkDataResult:
	if require_emit:
		_start_legacy_queue()
		if not _legacy_queue.is_empty():
			return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry is waiting for its source identity", 408, {"queued": _legacy_queue.size()})
	if _deadline_reached(deadline_ms, strict_deadline):
		return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout"))
	var leg := Pending.new()
	var provider_gen := _provider_generation
	_run_legacy_flush_into(leg, operation, provider_gen, require_emit, deadline_ms, strict_deadline)
	while leg.result == null and operation.result == null and not _closed and _legacy_provider_active(require_emit) and provider_gen == _provider_generation:
		if Time.get_ticks_msec() >= deadline_ms:
			leg.complete(Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout")))
			break
		var main_loop := Engine.get_main_loop()
		if main_loop is SceneTree:
			await main_loop.process_frame
		else:
			leg.complete(Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout")))
			break
	if operation.result != null:
		return operation.result
	if _closed or not _legacy_provider_active(require_emit) or provider_gen != _provider_generation:
		return Result.failure("CONNECTION_CANCELLED", "Telemetry flush was cancelled", 409)
	return leg.result


func _run_legacy_flush_into(leg: RefCounted, operation: RefCounted, provider_gen: int, require_emit: bool,
		deadline_ms: int, strict_deadline: bool) -> void:
	var had_pending := not _requests._pending.is_empty()
	var waited := await _requests.wait_pending()
	# wait_pending snapshots the request list. Include any asynchronous
	# emits that arrived while waiting before taking the provider snapshot.
	while waited and operation is BatchFlush and not _requests._pending.is_empty() \
			and leg.result == null and operation.result == null and not _closed \
			and not _deadline_reached(deadline_ms, true):
		waited = await _requests.wait_pending()
	if not waited or _closed or operation.result != null or leg.result != null \
			or not _legacy_provider_active(require_emit) or provider_gen != _provider_generation:
		leg.complete(Result.failure("CONNECTION_CANCELLED", "Telemetry flush was cancelled", 409))
		return
	if _deadline_reached(deadline_ms, strict_deadline or had_pending):
		leg.complete(Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout")))
		return
	# Joining a shorter flush can time out before it reaches the provider.
	# In that case the host's final pass still owns the pending legacy work.
	if operation is BatchFlush:
		operation.legacy_covers_emits = true
		_legacy_flush_pending = false
	if not _provider.has_method("flush"):
		leg.complete(Result.success({"status": "completed"}))
		return
	var flush_res := await _requests.invoke_from(_provider, "flush")
	if _closed or operation.result != null or leg.result != null \
			or not _legacy_provider_active(require_emit) or provider_gen != _provider_generation:
		return
	if _deadline_reached(deadline_ms, strict_deadline):
		leg.complete(Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout")))
		return
	leg.complete(flush_res)


func _run_legacy_flush(operation: RefCounted, deadline_ms: int, strict_deadline := true) -> void:
	while operation.result == null and not _closed and _has_deferred_client_errors():
		if _has_client_error_work_budget():
			_client_errors.drain()
			_start_legacy_queue()
			if not _legacy_queue.is_empty():
				operation.complete(Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry is waiting for its source identity", 408, {"queued": _legacy_queue.size()}))
				return
			if not _has_deferred_client_errors():
				break
		if Time.get_ticks_msec() >= deadline_ms:
			operation.complete(Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout")))
			return
		var main_loop := Engine.get_main_loop()
		if not (main_loop is SceneTree):
			operation.complete(Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout")))
			return
		await main_loop.process_frame
	if operation.result != null:
		return
	if _supports_legacy_provider():
		_start_legacy_queue()
		if not _legacy_queue.is_empty():
			operation.complete(Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry is waiting for its source identity", 408, {"queued": _legacy_queue.size()}))
			return
	var result := await _await_legacy_requests_until(operation, deadline_ms, false, strict_deadline)
	if operation.result == null:
		operation.complete(result)


func _drain_until_empty(operation: RefCounted, timeout_seconds: float) -> void:
	var result := await _run_drain_until_empty(operation, timeout_seconds)
	if not _closed:
		if not _queue.is_empty():
			_schedule_drain()
		if not _separate_queue.is_empty():
			_schedule_separate_drain()
	if operation.result == null:
		operation.complete(result if result != null else Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409))


func _run_drain_until_empty(operation: RefCounted, timeout_seconds: float) -> SdkDataResult:
	var effective_timeout := timeout_seconds if timeout_seconds >= 0.0 else default_flush_timeout_seconds
	var timeout_ms := int(ceil(maxf(effective_timeout, 0.0) * 1000.0))
	var strict_deadline := timeout_ms > 0
	var deadline_ms := Time.get_ticks_msec() + timeout_ms
	var result: SdkDataResult
	while operation.result == null and not _closed:
		if _has_deferred_client_errors() and not _has_client_error_work_budget() and Time.get_ticks_msec() < deadline_ms:
			var wait_loop := Engine.get_main_loop()
			if wait_loop is SceneTree:
				_invalidate_drain(false)
				_invalidate_drain(true)
				await wait_loop.process_frame
				continue
		if is_instance_valid(_client_errors) and _has_client_error_work_budget():
			var had_pending_errors: bool = bool(_client_errors.has_pending_errors())
			_client_errors.drain()
			if had_pending_errors and (_work.time_remaining() == 0 or _has_deferred_client_errors()) and Time.get_ticks_msec() < deadline_ms:
				var drain_loop := Engine.get_main_loop()
				if drain_loop is SceneTree:
					_invalidate_drain(false)
					_invalidate_drain(true)
					await drain_loop.process_frame
					continue
		if not _legacy_queue.is_empty() and _supports_legacy_provider():
			_start_legacy_queue()
		if (not _queue.is_empty() or not _separate_queue.is_empty() or _budget.busy) and _deadline_reached(deadline_ms, strict_deadline):
			return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout"))
		var remaining := maxf(0.0, float(deadline_ms - Time.get_ticks_msec()) / 1000.0)
		result = await _drain_routes_until_empty(operation, remaining)
		if operation.result != null:
			return operation.result
		if result == null or operation.capacity_only: return result
		var background_capped := not result.ok and result.error != null and result.error.code == "TELEMETRY_EXIT_BACKGROUND_CAPPED"
		# A refused interval on the batch route must not suppress a pending
		# legacy flush or repeat one already completed by a joined operation.
		var flush_legacy := _legacy_flush_pending if _host_exiting else result.ok
		if flush_legacy and not _closed and _supports_legacy_provider():
			var legacy_flushed := false
			var legacy_deadline := deadline_ms
			while operation.result == null and not _closed and _supports_legacy_provider():
				if background_capped:
					legacy_deadline = mini(legacy_deadline, Time.get_ticks_msec() + 250)
					_legacy_flushing = true
					_legacy_flush_deadline_ms = legacy_deadline
				var legacy_result := await _await_legacy_requests_until(operation, legacy_deadline, true, strict_deadline)
				if _flush_operation == operation:
					_legacy_flushing = false
					_legacy_flush_deadline_ms = 0
				if operation.result != null:
					return operation.result
				if not legacy_result.ok:
					if background_capped and legacy_result.error != null and legacy_result.error.code == "TELEMETRY_FLUSH_TIMEOUT" \
							and not _deadline_reached(deadline_ms, strict_deadline):
						return result
					return legacy_result
				legacy_flushed = true
				# New emits already handed to the legacy host need their snapshot
				# before a late batch can consume the remaining time in backoff.
				if _legacy_flush_pending: continue
				if (not _queue.is_empty() or not _separate_queue.is_empty() or _budget.busy) and (not _host_exiting or _has_batch_exit_blocking_uploads()):
					if _deadline_reached(deadline_ms, strict_deadline):
						return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout"))
					var batch_remaining := maxf(0.0, float(deadline_ms - Time.get_ticks_msec()) / 1000.0)
					var followup := await _drain_routes_until_empty(operation, batch_remaining)
					if operation.result != null:
						return operation.result
					# A later successful batch cannot acknowledge an earlier rejection.
					if result.ok or background_capped or not followup.ok: result = followup
					if not _host_exiting and not result.ok: return result
					background_capped = not result.ok and result.error != null and result.error.code == "TELEMETRY_EXIT_BACKGROUND_CAPPED"
					legacy_flushed = false
				if _legacy_queue.is_empty() and not _legacy_flush_pending:
					break
				if _deadline_reached(deadline_ms, strict_deadline):
					return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout"))
			if legacy_flushed and result.ok and operation.result == null and not _closed:
				result = Result.success(_flush_result("completed"))
		if result == null or not result.ok: break
		# Run ready routes and the legacy flush first. An empty queue during
		# preparation is not completion. Do not repeat an idle legacy flush.
		if _has_pending_final_snapshot() and not _has_deferred_client_errors():
			var tree := Engine.get_main_loop() as SceneTree
			while _has_pending_final_snapshot() and _queue.is_empty() and _separate_queue.is_empty() and not _has_deferred_client_errors() \
					and operation.result == null and not _closed:
				if tree == null or Time.get_ticks_msec() >= deadline_ms:
					return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout"))
				await tree.process_frame
			if operation.result != null: return operation.result
			if not _queue.is_empty() or not _separate_queue.is_empty(): continue
		if not _has_deferred_client_errors(): break
		if Time.get_ticks_msec() >= deadline_ms:
			return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout"))
		var main_loop := Engine.get_main_loop()
		if not (main_loop is SceneTree):
			return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout"))
		await main_loop.process_frame
	return result


func _rejected_single_body(result: SdkDataResult) -> bool:
	return result.status_code in [400, 413, 422] and not _is_auth_pending(result) \
		and result.error.code not in ["TELEMETRY_UNSUPPORTED", "TELEMETRY_REDIRECT_REJECTED"]


## Drains every configured destination within the deadline. Returns the first
## blocking failure, or ok when both queues are empty.
func _drain_routes_until_empty(operation: BatchFlush, timeout_seconds: float) -> SdkDataResult:
	var deadline_ms := Time.get_ticks_msec() + int(maxf(timeout_seconds, 0.0) * 1000.0)
	var first_failure: SdkDataResult
	var rejected_body: SdkDataResult
	var failed_routes := _exit_route_failures if _host_exiting else operation.failed_routes
	# Request cancellation may resume this coroutine synchronously, before
	# configure installs its new provider or close clears the remaining queue.
	while operation.result == null and not _closed and (not _queue.is_empty() or not _separate_queue.is_empty() or _budget.busy) and Time.get_ticks_msec() <= deadline_ms:
		var loop_now := Time.get_ticks_msec()
		if _exit_delivery != null and loop_now >= _exit_delivery.deadline_ms: break
		var primary_active := not failed_routes.has(false) and _route_has_exit_work(false, loop_now)
		var separate_active := not failed_routes.has(true) and _route_has_exit_work(true, loop_now)
		if not _budget.busy and not primary_active and not separate_active:
			break
		if _host_exiting and _budget.busy and not _in_flight_critical \
				and not _route_has_critical_exit_work(false, loop_now) \
				and not _route_has_critical_exit_work(true, loop_now) \
				and _direct_background_exit_expired(loop_now):
			break
		# A shared wait cannot be resolved by choosing a different destination.
		# Yield before route selection, which can inspect the whole backlog.
		var paced := _budget.minimum_pacing_wait_ms(loop_now) > 0 and not _has_ready_exit_handoff(loop_now)
		if _exit_uploads_held or _budget.busy or (paced and not (separate_active and _startup_ready(loop_now))):
			var draining_loop := Engine.get_main_loop()
			if draining_loop is SceneTree:
				await draining_loop.process_frame
				continue
			break
		var separate := _select_route(loop_now)
		if failed_routes.has(separate) or (_host_exiting and not _route_has_exit_work(separate, loop_now)):
			separate = not separate
		if failed_routes.has(separate) or (_host_exiting and not _route_has_exit_work(separate, loop_now)):
			break
		var wake_now := Time.get_ticks_msec()
		if wake_now < _route_wake_ms(separate, wake_now) or not _take_dispatch_turn():
			var main_loop := Engine.get_main_loop()
			if main_loop is SceneTree:
				await main_loop.process_frame
				continue
			break
		var result: SdkDataResult = await _drain_batch(separate, false, false, deadline_ms)
		if operation.result != null or _closed: break
		if not result.ok:
			if not _is_retryable(result) or result.error.code == "TELEMETRY_UNSUPPORTED":
				# A rejected body already spent its credit and was removed.
				# Keep other first attempts eligible on exit. A short joined
				# flush must still report timeout if it leaves work behind.
				if _host_exiting and _rejected_single_body(result):
					if rejected_body == null: rejected_body = result
					continue
				if first_failure == null: first_failure = result
				failed_routes[separate] = result
	if operation.result != null:
		return operation.result
	if _closed:
		return Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409)
	if first_failure != null: return first_failure
	for route: bool in failed_routes:
		if not _route_queue(route).is_empty(): return failed_routes[route]
	if _queue.is_empty() and _separate_queue.is_empty() and not _budget.busy:
		if rejected_body != null: return rejected_body
		return Result.success(_flush_result("completed"))
	if _host_exiting and not _has_batch_exit_blocking_uploads(Time.get_ticks_msec()):
		if rejected_body != null: return rejected_body
		return Result.failure("TELEMETRY_EXIT_BACKGROUND_CAPPED", "Direct background exit budget exhausted", 408, _flush_result("background_capped"))
	return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout"))


func _route_queue(separate: bool) -> Array:
	return _separate_queue if separate else _queue


# Only the main thread changes queue ownership. Swap arrays when idle.
# With retained retries or partial batches, older records keep their order.
func _publish_captures(force := false) -> void:
	if force: _sealed.fill(false)
	if not _collect.is_empty() and (force or not _sealed[0] or _queue.is_empty()):
		if _queue.is_empty() and not _budget.busy:
			var previous := _queue
			_queue = _collect
			_collect = previous
		else:
			_queue.append_array(_collect)
			_collect.clear()
	if not _separate_collect.is_empty() and (force or not _sealed[1] or _separate_queue.is_empty()):
		if _separate_queue.is_empty() and not _budget.busy:
			var previous := _separate_queue
			_separate_queue = _separate_collect
			_separate_collect = previous
		else:
			_separate_queue.append_array(_separate_collect)
			_separate_collect.clear()


func _stop_encoder() -> void:
	_sealed.fill(false)
	_encoding = null
	_prepared_batch = null
	if _encoder != null:
		_encoder.close()
		_encoder = null
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.process_frame.is_connected(_poll_encoding):
		tree.process_frame.disconnect(_poll_encoding)


func _encoder_failed() -> void:
	_invalidate_burst()
	_encoder_failures += 1
	_stop_encoder()
	_publish_captures(true)


func _can_encode_async() -> bool:
	if not _background_enabled or _host_exiting or _flush_operation != null: return false
	return _worker_frame_ready()


func _worker_frame_ready(snapshot := false) -> bool:
	if Engine.get_process_frames() <= _creation_frame: return false
	# A periodic report already ran on the pool. Its dispatch must not
	# depend on having a playtime scope or a rendered frame (e.g. headless).
	if snapshot: return true
	return _encoding_frame_ready.is_null() or (_encoding_frame_ready.is_valid() and _encoding_frame_ready.call() == true)


func _ensure_worker() -> bool:
	if _encoder != null:
		if _encoder.running(): return true
		_encoder_failed()
	# Another owner (including a retiring one) keeps its single slot.
	if EventEncoder.has_owner(): return false
	_encoder = EventEncoder.new()
	if _encoder.start(): return true
	_encoder_failed()
	return false


func _offer_upload(job: PlatformClient.Upload) -> bool:
	if _closed or not _background_upload_enabled or _encoder == null: return false
	if _exit_delivery != null and _exit_delivery.expired(): return false
	if not _encoder.offer_http(job): return false
	_worker_http_requests += 1
	return true


func _wait_for_worker(started: int, session_only: bool) -> SdkDataResult:
	# Both routes share the worker. Leave the selected events and their
	# original credit untouched and resume once on a later frame.
	_work.charge(_work.now_usec() - started, session_only)
	_deferred_frame.fill(Engine.get_process_frames())
	return Result.success(_flush_result("encoding"))


# Dispatch only the already selected route and batch. A result never owns
# queue capacity. Sending always makes a fresh selection after publication.
func _encode_async(entries: Array[QueueEntry], separate: bool, generation: int, destination: String) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or _closed or _encoding != null: return false
	var job := EncodingJob.new()
	job.separate = separate
	job.generation = generation
	job.destination = destination
	var snapshots: Array[Dictionary] = []
	var bytes := 0
	for entry: QueueEntry in entries:
		if not entry.encoded_json.is_empty(): continue
		if snapshots.size() >= EventEncoder.MAX_EVENTS or bytes + entry.size > EventEncoder.MAX_BYTES: break
		bytes += entry.size
		job.entries.append(entry)
		if entry.event.has("entry_context") or entry.event.has("app_context"):
			snapshots.append(entry.event.payload)
		else:
			snapshots.append(EnvelopeCodec.standard_snapshot(entry.event, entry.runtime_metadata))
	if snapshots.is_empty() or not _ensure_worker(): return false
	if not _encoder.offer(snapshots): return false
	_encoding = job
	_sealed[int(separate)] = true
	tree.process_frame.connect(_poll_encoding, CONNECT_ONE_SHOT)
	return true


func _poll_encoding() -> void:
	var job := _encoding
	if _closed or job == null: return
	var started := _work.now_usec()
	var remaining := _work.time_remaining()
	var deadline := started + (EventEncoder.APPLY_USEC if _count_limited_admission_enabled else mini(remaining, EventEncoder.APPLY_USEC))
	var ready: bool
	if job is BatchJob:
		job.body = _encoder.take_batch()
		ready = not job.body.is_empty()
	else:
		if job.parts.is_empty(): job.parts = _encoder.take()
		ready = not job.parts.is_empty()
	if not ready:
		# Frame count says nothing about a low-priority thread's progress.
		# Poll the same job without waiting, copying or resubmitting it.
		if not _encoder.running(): _encoder_failed()
	elif job.generation != (_separate_provider_generation if job.separate else _provider_generation) \
			or job.destination != _http_destination(_separate_provider if job.separate else _provider):
		_sealed[int(job.separate)] = false
		_encoding = null
	elif job is BatchJob:
		if job.body.size() != job.expected_bytes:
			_encoder_failed()
		else:
			_prepared_batch = job
			_encoding = null
	elif job.parts.size() != job.entries.size():
		_encoder_failed()
	else:
		var owner := _playtime_owner()
		var metadata := _uses_runtime_versions(job.separate)
		var mobile := _uses_mobile_log(job.separate)
		if _closed or _encoding != job: return
		var queue := _route_queue(job.separate)
		var previous := job.cursor
		var end := mini(job.entries.size(), job.cursor + EventEncoder.APPLY_EVENTS)
		while job.cursor < end and _work.now_usec() < deadline:
			var entry := job.entries[job.cursor]
			var encoded := job.parts[job.cursor]
			job.cursor += 1
			if not queue.has(entry) or entry.mobile_log or not entry.encoded_json.is_empty(): continue
			if mobile or entry.runtime_metadata != metadata or (entry.owner_bound and entry.playtime_owner != owner): continue
			if entry.event.has("entry_context") or entry.event.has("app_context"):
				encoded = EnvelopeCodec.join_standard(EnvelopeCodec.standard_snapshot(entry.event, metadata), encoded)
			if encoded.to_utf8_buffer().size() != entry.size:
				_encoder_failed()
				break
			entry.encoded_json = encoded
			_encoded_off_thread += 1
		if job.cursor == job.entries.size(): _encoding = null
		elif job.cursor != previous: job.stalled_publications = 0
		else:
			job.stalled_publications += 1
			if job.stalled_publications >= EventEncoder.MAX_STALLED_PUBLICATIONS:
				# Release the shared slot, not the entries. Unpublished entries
				# remain eligible for background encoding on the next selection.
				_sealed[int(job.separate)] = false
				_encoding = null
	_work.charge(_work.now_usec() - started)
	if _encoding != null:
		(Engine.get_main_loop() as SceneTree).process_frame.connect(_poll_encoding, CONNECT_ONE_SHOT)
		return
	_schedule_drain()
	_schedule_separate_drain()


func _route_draining(separate: bool) -> bool:
	return _separate_draining if separate else _draining


func _route_next_drain_ms(separate: bool) -> int:
	return _separate_next_drain_ms if separate else _next_drain_ms


func _has_exit_handoff(separate: bool, now: int) -> bool:
	if not _host_exiting or _closed: return false
	var receipt := _separate_exit_handoff if separate else _exit_handoff
	if receipt == null or now >= receipt.valid_until_ms: return false
	var provider: Variant = _separate_provider if separate else _provider
	return is_instance_valid(provider) and receipt.destination == _http_destination(provider)


func _has_ready_exit_handoff(now: int) -> bool:
	for separate: bool in [true, false]:
		if _has_exit_handoff(separate, now) and not _route_queue(separate).is_empty() \
				and (_supports_separate_batch_provider() if separate else _supports_batch_provider()) \
				and now >= _route_next_drain_ms(separate):
			return true
	return false


# The queue preserves admission order when both milestones wait for the
# same upload slot. A removed or retired entry cannot leave a second owner.
func _next_startup() -> QueueEntry:
	if _startup_pending:
		for entry: QueueEntry in _separate_queue:
			if entry.early_startup: return entry
		_startup_pending = false
	return null


func _startup_ready(now: int) -> bool:
	return _startup_pending and now >= _separate_next_drain_ms and _supports_separate_batch_provider() and _next_startup() != null


func _only_business_waiting(now: int) -> bool:
	return now < _business_wake_ms and not _host_exiting and _separate_collect.is_empty() \
		and not _separate_queue.is_empty() and _separate_queue.all(func(entry: QueueEntry) -> bool: return entry.event.event_name == BizEvents.EVENT)

func _prompt_uploads(direct_span := false) -> bool:
	return _count_limited_admission_enabled and _budget.immediate_upload_enabled and _budget.unmetered_upload_enabled \
			and not _host_exiting and _exit_delivery == null and (_budget.session_exit_deadline_ms < 0 \
				or (direct_span and _direct_exit_flushing and Time.get_ticks_msec() < _budget.session_exit_deadline_ms))


func _prompt_candidate(entry: QueueEntry) -> bool:
	return _fresh_ordinary(entry) or _prompt_metered(entry)


func _prompt_metered(entry: QueueEntry) -> bool:
	# The terminal session batch starts a protected pacing interval longer
	# than the whole direct flush. Keep a fresh short span on its normal
	# metered clock, without giving it any of the session exit credit.
	return (entry.observed_playtime or (entry.health_event and entry.event.event_name == _SNAPSHOT_EVENT)) \
		and entry.attempts == 0 and _prompt_uploads(entry.observed_playtime and not entry.session_event)


func _route_wake_ms(separate: bool, now: int, automatic := false) -> int:
	if separate and _next_startup() != null: return _separate_next_drain_ms
	# Derive an effective wake without rewriting the destination's auth or
	# retry deadline. The upload policy remains the sole shared pacing owner.
	if _has_exit_handoff(separate, now): return _route_next_drain_ms(separate)
	var wake := maxi(_route_next_drain_ms(separate), now + _budget.minimum_pacing_wait_ms(now))
	if separate and _only_business_waiting(now): wake = maxi(wake, _business_wake_ms)
	# Check the startup window per record when prompt traffic can share
	# the route. Leave destination cooldowns and shared pressure intact.
	return maxi(wake, _ordinary_wake_ms) if automatic and not _prompt_uploads() else wake


func _fresh_ordinary(entry: QueueEntry) -> bool:
	# Input history shares the ordinary selection turn, but remains part of
	# the metered session stream on departure and cancellation.
	return not entry.exit_critical and not entry.health_event and entry.attempts == 0


func _same_ordinary_scope(first: QueueEntry, entry: QueueEntry) -> bool:
	# Route and live authorization are checked separately. Even two valid
	# records can describe different launches or observers on that route.
	return first.owner_bound == entry.owner_bound and first.playtime_owner == entry.playtime_owner \
		and first.channel_generation == entry.channel_generation \
		and first.entry_context_generation == entry.entry_context_generation and first.captured_subject == entry.captured_subject \
		and first.play_session_id == entry.play_session_id and first.event.game_id == entry.event.game_id \
		and first.event.release_id == entry.event.release_id and first.event.session_id == entry.event.session_id \
		and first.event.tags.get("client_instance_id", "") == entry.event.tags.get("client_instance_id", "")


func _wake_new_ordinary(entry: QueueEntry, separate: bool, now: int) -> void:
	# Both admission paths must reconsider a business-only timer. The next
	# wake still respects the destination's own retry deadline.
	if separate and _separate_scheduled and now < _business_wake_ms and entry.event.event_name != BizEvents.EVENT:
		_invalidate_drain(true)
	if not (_separate_waiting_for_credit if separate else _primary_waiting_for_credit): return
	if _is_bulk_diagnostic(entry) and _budget.defer_diagnostics(now): return
	if not (_budget.immediate_upload_enabled or _budget.unmetered_upload_enabled) or _host_exiting: return
	var prompt_metered := _prompt_metered(entry)
	if not prompt_metered and not _fresh_ordinary(entry): return
	var wait := _budget.wait_ms(entry.encoded_bytes + EnvelopeCodec.BATCH_ENVELOPE_BYTES, now, false, not prompt_metered, false, prompt_metered)
	if wait > 0:
		# A newly queued report may be funded before the next credit
		# poll. Shorten only a soft wait, never an auth or retry deadline.
		if not prompt_metered or now + wait >= _route_next_drain_ms(separate) or _budget.gameplay_paused(now) or _budget.congested(now): return
		_invalidate_drain(separate)
		_set_next_drain(separate, now + wait, true, true)
		return
	_invalidate_drain(separate)
	_set_next_drain(separate, 0)


func _schedule_drain() -> void:
	if _closed or _drain_scheduled or _draining or _budget.busy or _encoding != null or not _supports_batch_provider() or (_queue.is_empty() and _collect.is_empty()):
		return
	_arm_drain(false, _route_wake_ms(false, Time.get_ticks_msec(), true))


func _on_retry_timer() -> void:
	_drain_scheduled = false
	_schedule_drain()


func _invalidate_drain(separate: bool) -> void:
	_next_frame_drains.erase(separate)
	var timer := _separate_wake if separate else _primary_wake
	if is_instance_valid(timer): timer.stop()
	if separate:
		_separate_wake_revision += 1
		_separate_scheduled = false
	else:
		_primary_wake_revision += 1
		_drain_scheduled = false


# Only committed game cleanup can grant this last session turn. Preserve
# destination cooldowns and leave both ordinary upload policies untouched.
func _begin_session_exit(deadline: int) -> void:
	if _closed or _host_exiting or _final_snapshot_deadline_ms >= 0: return
	_final_snapshot_deadline_ms = deadline
	_release_exit_snapshot()
	if not _supports_separate_batch_provider(): return
	_budget.begin_session_exit(deadline)
	_session_batches = 0
	_invalidate_drain(true)
	_set_next_drain(true, 0 if _separate_waiting_for_credit else _separate_blocked_ms, true)


# Called only after game shutdown. Replace ordinary scheduled wakes with
# the explicit flush, retaining identity, auth and server retry deadlines.
func _begin_host_exit(idle_deadline_ms := -1) -> void:
	_invalidate_burst()
	if _encoding != null: _stop_encoder()
	_prepared_batch = null
	_publish_captures(true)
	if _closed or _host_exiting: return
	var now := Time.get_ticks_msec()
	_host_exiting = true
	_final_snapshot_deadline_ms = idle_deadline_ms
	# Share the live table even if the other destination cancels the flush.
	# A rejected single body can no longer block subsequent exit reports.
	if _flush_operation is BatchFlush:
		_exit_route_failures = _flush_operation.failed_routes
		for route: bool in _exit_route_failures.keys():
			if _rejected_single_body(_exit_route_failures[route]): _exit_route_failures.erase(route)
	_host_exit_background_deadline_ms = now + _budget.HOST_EXIT_DIRECT_BACKGROUND_MS
	_legacy_flush_pending = _supports_legacy_provider() and _supports_separate_batch_provider() \
		and not (_flush_operation is BatchFlush and _flush_operation.legacy_covers_emits)
	_legacy_flushing = false
	_legacy_flush_deadline_ms = 0
	# Discard any pre-exit gameplay receipts so a routine small upload at high
	# RTT cannot shrink fresh host_exit Batch 1 below 16 KiB.
	_exit_receipt = null
	_separate_exit_receipt = null
	_budget.begin_host_exit(now)
	_invalidate_drain(false)
	_invalidate_drain(true)
	var separate_exit_wait := 0 if _separate_waiting_for_credit else _separate_blocked_ms
	# When exiting immediately after a retryable server/transport backoff (e.g.
	# 503), cap only the local retry floor so critical startup/gameload records
	# can retry within short mobile host exit deadlines while preserving auth
	# backoff and any explicit server Retry-After deadline.
	if _separate_retry_backoff and _route_has_critical_exit_work(true, now):
		var exit_floor := maxi(now + 1000, _separate_retry_after_ms)
		if separate_exit_wait > exit_floor:
			separate_exit_wait = exit_floor
	_set_next_drain(false, 0 if _primary_waiting_for_credit else _primary_blocked_ms, true)
	_set_next_drain(true, separate_exit_wait, true)
	_session_batches = 0
	# Always prefer the separate Collector route first on host_exit when one is
	# configured (even if errors are still buffered in ClientErrorReporter and
	# enqueued at flush() start) so an un-armed local durable spool arms
	# handoff (~20 ms) before direct primary traffic.
	if _supports_separate_batch_provider():
		_prefer_separate = true
	_release_exit_snapshot()


func _direct_background_exit_expired(now := Time.get_ticks_msec()) -> bool:
	return _host_exiting and _host_exit_background_deadline_ms > 0 and now >= _host_exit_background_deadline_ms


func _is_exit_direct_degraded(separate: bool, provider_generation: int, destination: String) -> bool:
	if separate:
		return _separate_exit_direct_degraded_generation == provider_generation \
			and _separate_exit_direct_degraded_destination == destination
	return _exit_direct_degraded_generation == provider_generation \
		and _exit_direct_degraded_destination == destination


func _set_exit_direct_degraded(separate: bool, provider_generation: int, destination: String, degraded: bool) -> void:
	if separate:
		_separate_exit_direct_degraded_generation = provider_generation if degraded else -1
		_separate_exit_direct_degraded_destination = destination if degraded else ""
	else:
		_exit_direct_degraded_generation = provider_generation if degraded else -1
		_exit_direct_degraded_destination = destination if degraded else ""


func _is_exit_direct_body_capped(separate: bool, provider_generation: int, destination: String) -> bool:
	if separate:
		return _separate_exit_direct_body_capped_generation == provider_generation \
			and _separate_exit_direct_body_capped_destination == destination
	return _exit_direct_body_capped_generation == provider_generation \
		and _exit_direct_body_capped_destination == destination


func _set_exit_direct_body_capped(separate: bool, provider_generation: int, destination: String, capped: bool) -> void:
	if separate:
		_separate_exit_direct_body_capped_generation = provider_generation if capped else -1
		_separate_exit_direct_body_capped_destination = destination if capped else ""
	else:
		_exit_direct_body_capped_generation = provider_generation if capped else -1
		_exit_direct_body_capped_destination = destination if capped else ""


func _route_has_critical_exit_work(separate: bool, now: int) -> bool:
	var queue := _route_queue(separate)
	if queue.is_empty(): return false
	if _has_exit_handoff(separate, now): return true
	for entry: QueueEntry in queue:
		if _is_exit_critical_entry(entry): return true
	return false


func _route_has_actionable_direct_background_work(separate: bool, now: int) -> bool:
	if not _host_exiting or _direct_background_exit_expired(now): return false
	var queue := _route_queue(separate)
	if queue.is_empty(): return false
	if not (_supports_separate_batch_provider() if separate else _supports_batch_provider()): return false
	# Skip idle waiting when this route's earliest permitted attempt (retry/auth
	# backoff or post-allowance pacing for the smallest queued background entry)
	# already lands at or after the direct background exit cap.
	if _route_wake_ms(separate, now) >= _host_exit_background_deadline_ms: return false
	if not _budget.busy:
		var min_body_bytes := -1
		for entry: QueueEntry in queue:
			if _is_exit_critical_entry(entry): continue
			var candidate_bytes := mini(entry.size, entry.encoded_bytes) + EnvelopeCodec.BATCH_ENVELOPE_BYTES
			if min_body_bytes < 0 or candidate_bytes < min_body_bytes:
				min_body_bytes = candidate_bytes
		if min_body_bytes < 0: return false
		var credit_wait := _budget.wait_ms(min_body_bytes, now)
		if credit_wait > 0 and now + credit_wait >= _host_exit_background_deadline_ms:
			return false
	return true


func _route_has_exit_work(separate: bool, now: int) -> bool:
	var queue := _route_queue(separate)
	if queue.is_empty(): return false
	if not _host_exiting: return true
	if _route_has_critical_exit_work(separate, now): return true
	return _route_has_actionable_direct_background_work(separate, now)


func _has_critical_exit_uploads(now := Time.get_ticks_msec()) -> bool:
	if _closed: return false
	if _budget.busy and _in_flight_critical: return true
	return _route_has_critical_exit_work(false, now) or _route_has_critical_exit_work(true, now)


func _has_batch_exit_blocking_uploads(now := Time.get_ticks_msec()) -> bool:
	if _closed or _budget.pending_events <= 0: return false
	if not _host_exiting: return true
	if _has_critical_exit_uploads(now): return true
	if _direct_background_exit_expired(now): return false
	if _budget.busy: return true
	return _route_has_actionable_direct_background_work(false, now) \
		or _route_has_actionable_direct_background_work(true, now)


func _has_exit_blocking_uploads(now := Time.get_ticks_msec()) -> bool:
	if _closed: return false
	if _has_batch_exit_blocking_uploads(now): return true
	if _host_exiting and _legacy_flushing and now < _legacy_flush_deadline_ms: return true
	if _host_exiting and _legacy_flush_pending and _budget.pending_events > 0 \
			and _direct_background_exit_expired(now) \
			and now < _host_exit_background_deadline_ms + 250:
		return true
	return false


func _host_exit_idle_cap_ms(deadline_ms: int) -> int:
	if not _host_exiting or _host_exit_background_deadline_ms <= 0: return deadline_ms
	var now := Time.get_ticks_msec()
	if _has_critical_exit_uploads(now): return deadline_ms
	if _legacy_flushing and not _has_batch_exit_blocking_uploads(now):
		return mini(deadline_ms, _legacy_flush_deadline_ms)
	var cap := _host_exit_background_deadline_ms
	if _legacy_flush_pending:
		cap += 250
	return mini(deadline_ms, cap)


# Admission charges this count until release, including while a batch is
# in flight or waiting for another attempt. Both destinations share it.
# During host_exit, non-session direct background diagnostics are bounded by
# HOST_EXIT_DIRECT_BACKGROUND_MS once all critical/handoff work has settled.
func _has_pending_uploads() -> bool:
	return _has_exit_blocking_uploads(Time.get_ticks_msec())


func _begin_direct_exit_flush() -> void:
	_direct_exit_flushing = not OS.has_feature("web")
	_hold_exit_uploads(false)


func _host_exit_has_prior_work() -> bool:
	return _budget.pending_events > 0 or _budget.busy or _legacy_flush_pending \
			or not _legacy_queue.is_empty() or _has_deferred_client_errors() or _flush_operation != null


# Check hard stops before considering post-cleanup session credit.
# During cleanup the route still needs a normally funded turn.
func _direct_exit_turn_available(deadline: int, during_cleanup := false) -> bool:
	var now := Time.get_ticks_msec()
	if now >= deadline or _separate_next_drain_ms >= deadline: return false
	if _has_exit_handoff(true, now): return true
	if _budget.upload_paused(now, false): return false
	if not during_cleanup and _budget.session_exit_fits(EnvelopeCodec.BATCH_ENVELOPE_BYTES, now): return true
	var credit := _budget.minimum_credit_wait_ms(EnvelopeCodec.BATCH_ENVELOPE_BYTES, now)
	# Pressure can lift. A host may still have its terminal allowance.
	var wait := _budget.minimum_pacing_wait_ms(now) if _host_exiting or _budget.congested(now) else _budget.pacing_wait_ms(now, false)
	var earliest := maxi(_separate_next_drain_ms, now + maxi(credit, wait))
	# Game cleanup can finish on this very turn. Do not turn a future
	# opportunity on the caller's longer clock into queued, blocking work.
	return earliest <= now if during_cleanup else earliest < deadline


# Window departure can span frames. Keep the next upload available until
# the exit records are queued or the close is cancelled. Leave in-flight work alone.
func _hold_exit_uploads(hold: bool) -> void:
	if _exit_uploads_held == hold: return
	_exit_uploads_held = hold
	if hold:
		_invalidate_drain(false)
		_invalidate_drain(true)
	else:
		_schedule_drain()
		_schedule_separate_drain()


func _arm_drain(separate: bool, deadline_ms: int) -> void:
	if _closed or _exit_uploads_held or _host_exiting: return
	if _exit_delivery != null and _exit_delivery.expired(): return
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


func _take_dispatch_turn() -> bool:
	# A synchronous provider can release the lease and enqueue another
	# deferred call in this same frame. Flush and both routes share the cap.
	var frame := Engine.get_process_frames()
	if _dispatch_frame != frame:
		_dispatch_frame = frame
		_dispatches_this_frame = 0
	if _dispatches_this_frame >= MAX_DISPATCHES_PER_FRAME: return false
	_dispatches_this_frame += 1
	return true


func _resume_frame_drains() -> void:
	# Godot identifies signal connections by method, ignoring bound arguments.
	# Share one wake while preserving the independent revisions of both routes.
	for separate: bool in _next_frame_drains:
		_dispatch_drain.bind(separate, _next_frame_drains[separate], true).call_deferred()
	_next_frame_drains.clear()


func _dispatch_drain(separate: bool, revision: int, resumed := false) -> void:
	if _closed or revision != (_separate_wake_revision if separate else _primary_wake_revision): return
	# One frame wake for both destinations. A sustained stream of late
	# captures must not postpone an already resumed turn indefinitely.
	var wait_for_frame := not resumed and _deferred_frame[int(separate)] == Engine.get_process_frames() and not _startup_pending
	if wait_for_frame or not _take_dispatch_turn():
		var loop := Engine.get_main_loop()
		if loop is SceneTree:
			_next_frame_drains[separate] = revision
			if not loop.process_frame.is_connected(_resume_frame_drains):
				loop.process_frame.connect(_resume_frame_drains, CONNECT_ONE_SHOT)
		return
	if separate: await _drain_separate_deferred()
	else: await _drain_deferred()


func _arm_pending_retry(separate: bool, result: SdkDataResult) -> bool:
	if result.ok or result.error.code != "TELEMETRY_RETRY_PENDING": return false
	var now := Time.get_ticks_msec()
	# A session-only turn can select the other destination. Its cooldown
	# must not park a ready queue. Yield once to get a fresh frame budget.
	if _prompt_uploads():
		if _route_next_drain_ms(separate) <= now:
			_deferred_frame[int(separate)] = Engine.get_process_frames()
		return false
	_arm_drain(separate, maxi(now + 1, int(result.error.details.get("retry_at_ms", now + 10))))
	return true


func _drain_deferred() -> void:
	_drain_scheduled = false
	if _closed or _draining or (_queue.is_empty() and _collect.is_empty()) or not _supports_batch_provider():
		return
	var result: SdkDataResult = await _drain_batch()
	if not _queue.is_empty() or not _collect.is_empty():
		if not _arm_pending_retry(false, result): _schedule_drain()


# Match PlatformClient._dispatch. An HTTP provider can change address without
# changing identity. Other providers retain their object-generation boundary.
func _http_destination(provider: Variant) -> String:
	if provider is PlaywaveTelemetryClient and is_instance_valid(provider):
		return provider._target_url().trim_suffix("/") + provider.endpoint
	return ""


func _drain_batch(separate := false, choose_route := true, force_session := false, flush_deadline_ms := 0) -> SdkDataResult:
	if _closed: return Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409)
	if _budget.busy or _route_draining(separate): return Result.success(_flush_result("draining"))
	var gate_started := _work.now_usec()
	var now := Time.get_ticks_msec()
	if _exit_delivery != null and now >= _exit_delivery.deadline_ms:
		return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Host exit deadline reached", 408)
	var remaining := _work.time_remaining()
	var early := (choose_route or separate) and _startup_ready(now)
	if _encoding != null and not early: return Result.success(_flush_result("encoding"))
	if _encoding == null: _publish_captures()
	if _prepared_batch != null: _sealed[int(_prepared_batch.separate)] = false
	var minimum_wait := 0 if early or _has_ready_exit_handoff(now) else _budget.minimum_pacing_wait_ms(now)
	if minimum_wait > 0:
		# The scheduler/flush combine this floor with the route's deadline.
		# An earlier auth deadline still retains its exact original value.
		var waiting := Result.success(_flush_result("paced"))
		_work.charge(_work.now_usec() - gate_started)
		return waiting
	# A counted turn still charges elapsed work. Its bounds are the queue,
	# batch and dispatch limits. Only a session-only turn can use the reserve.
	var session_only := force_session or (not _count_limited_admission_enabled and remaining == 0)
	if session_only and _work.time_remaining(true) == 0:
		return _yield_drain_cpu(separate, now)
	var preparation_started := _work.now_usec()
	var timed := session_only or not _count_limited_admission_enabled
	var preparation_deadline := preparation_started + _work.time_remaining(session_only) if timed else 0
	_prune_for_work(now, preparation_deadline)
	if choose_route: separate = _select_route(now, separate, session_only)
	if now < _route_next_drain_ms(separate):
		_work.charge(_work.now_usec() - preparation_started, session_only)
		return Result.failure("TELEMETRY_RETRY_PENDING", "Telemetry retry is cooling down", 429, {"retry_at_ms": _route_next_drain_ms(separate)})
	var handoff_active := _has_exit_handoff(separate, now)
	var early_startup := early and separate and _next_startup() != null
	if _budget.upload_paused(now, early_startup):
		_budget.counters.paused_upload_attempts += 1
		_set_next_drain(separate, maxi(_route_next_drain_ms(separate), now + _budget.GAMEPLAY_POLL_MS),
			false, _budget.immediate_upload_enabled or _budget.unmetered_upload_enabled)
		_work.charge(_work.now_usec() - preparation_started, session_only)
		return Result.success(_flush_result("paused"))
	# If even the framing and request allowance are unfunded, no record can
	# send. Recheck at most one second later so changed queues/policy can
	# still expose a smaller eligible batch. No authorization is cached.
	var session_exit := separate and now < _budget.session_exit_deadline_ms
	var session_credit_blocked := false
	var minimum_body_wait := 0 if handoff_active else _budget.wait_ms(EnvelopeCodec.BATCH_ENVELOPE_BYTES, now, early_startup, true, session_exit)
	if minimum_body_wait > 0:
		var deadline := now + mini(minimum_body_wait, 1000)
		_set_next_drain(separate, maxi(_route_next_drain_ms(separate), deadline), _host_exiting, true)
		_work.charge(_work.now_usec() - preparation_started, session_only)
		return Result.success(_flush_result("paced"))
	_refresh_launch_channel()
	_update_entry_context_subject()
	var queue := _route_queue(separate)
	if queue.is_empty():
		_work.charge(_work.now_usec() - preparation_started, session_only)
		return Result.success(_flush_result("empty"))
	if not (_supports_separate_batch_provider() if separate else _supports_batch_provider()):
		_work.charge(_work.now_usec() - preparation_started, session_only)
		return Result.failure("TELEMETRY_UNSUPPORTED", "Telemetry destination is unavailable", 501)
	var batch_entries: Array[QueueEntry] = []
	var encoded_parts := PackedStringArray()
	var needs_encoding := false
	var synchronous := false
	var body_bytes := EnvelopeCodec.BATCH_ENVELOPE_BYTES
	var mobile_log := _uses_mobile_log(separate)
	var runtime_metadata := _uses_runtime_versions(separate)
	var retry := false
	var ordinary_batch := false
	var prompt_metered_batch := false
	var report_wait := 0
	var short_span_blocked := false
	var startup_hold := now < _ordinary_wake_ms and _prompt_uploads() and flush_deadline_ms == 0 and not early_startup
	var separate_protected := not _host_exiting and (_budget.immediate_upload_enabled \
		or _budget.unmetered_upload_enabled or _budget.unbounded_batch_target_enabled)
	var waiting_for_credit := false
	var waiting_for_identity := false
	var direct_background_expired := _host_exiting and not handoff_active and _direct_background_exit_expired(now)
	var provider: Variant = _separate_provider if separate else _provider
	var provider_generation := _separate_provider_generation if separate else _provider_generation
	var destination := _http_destination(provider)
	var fast_until := _separate_fast_until_ms if separate else _fast_until_ms
	if destination != (_separate_fast_destination if separate else _fast_destination): fast_until = 0
	# A pre-existing receipt cannot establish capacity on a newly weak link.
	# Reuse only a fresh success from this destination during the busy period.
	var receipt_ms := fast_until - _FAST_RECEIPT_VALID_MS if now < fast_until else -1
	var defer_diagnostics := not _host_exiting and _budget.defer_diagnostics(now, receipt_ms)
	# Revalidate only the selected prefix on the common path. Removal,
	# replacement or another selection changes the revision. Critical and
	# session arrivals change the tail even if filtering kept the same size.
	var prepared := _prepared_batch
	_prepared_batch = null
	var tail_id: int = queue.back().get_instance_id()
	var same_route := prepared != null and prepared.separate == separate \
		and prepared.generation == provider_generation and prepared.destination == destination
	var reuse_prefix := same_route and prepared.selection == _selection_revision and prepared.tail_id == tail_id \
		and prepared.session_only == session_only and prepared.defer_diagnostics == defer_diagnostics \
		and not _host_exiting and not handoff_active and flush_deadline_ms == 0 and _budget.session_exit_deadline_ms < 0
	# A nested flush may filter records without ever taking a lease.
	# Starting its selection invalidates the outer plan in either case.
	_selection_revision += 1
	var selection := _selection_revision
	var candidates: Array[QueueEntry] = []
	if early_startup:
		var startup := _next_startup()
		if startup == null:
			_work.charge(_work.now_usec() - preparation_started, session_only)
			return Result.success(_flush_result("filtered"))
		candidates.append(startup)
	elif reuse_prefix:
		candidates = prepared.entries
	else:
		candidates = _ordinary_candidates(queue, now, session_only, direct_background_expired)
	if (session_only or direct_background_expired) and candidates.is_empty():
		_work.charge(_work.now_usec() - preparation_started, session_only)
		if direct_background_expired and not session_only:
			return Result.success(_flush_result("background_capped"))
		return _yield_drain_cpu(separate, now)
	var routine_target := _budget.routine_target(now, fast_until)
	var exit_body_capped := _is_exit_direct_body_capped(separate, provider_generation, destination)
	var exit_degraded := exit_body_capped or _is_exit_direct_degraded(separate, provider_generation, destination)
	var exit_target := _budget.target_batch_bytes if exit_degraded else mini(_budget.HOST_EXIT_DIRECT_INITIAL_TARGET_BYTES, _budget.max_batch_bytes)
	var exit_receipt := _separate_exit_receipt if separate else _exit_receipt
	if not exit_body_capped and exit_receipt != null and exit_receipt.destination == destination and now < exit_receipt.valid_until_ms:
		exit_target = mini(exit_receipt.target_bytes, _budget.HOST_EXIT_DIRECT_TARGET_BYTES)
	var current_playtime_owner := _playtime_owner()
	if _closed or (separate and provider_generation != _separate_provider_generation):
		_work.charge(_work.now_usec() - preparation_started, session_only)
		return Result.failure("CONNECTION_CANCELLED", "Telemetry provider changed", 409)
	if selection != _selection_revision: return _stale_selection(preparation_started, session_only)
	var check_owner := false
	var check_lifecycle := separate and not _lifecycle_route_supported.is_null()
	var allow_lifecycle := true
	var check_runtime := true
	var allow_runtime := false
	var check_effective := true
	var check_business := true
	var check_gameload := true
	var check_loading_hb := true
	var allow_business := false
	var allow_effective := false
	var allow_gameload := false
	var allow_loading_hb := false
	var scanned := 0
	# An immediate backlog can outgrow one frame during a short CPU stall.
	# Leave part of this turn for encoding, provider copies and final checks.
	# Only the already validated prefix can advance. The suffix stays queued.
	var slice_ordinary := _budget.immediate_upload_enabled and not _host_exiting and not handoff_active
	var selection_deadline := preparation_started + (preparation_deadline - preparation_started) * 3 / 5 if timed else 0
	for entry: QueueEntry in candidates:
		if session_credit_blocked and entry.session_event: continue
		if defer_diagnostics and _is_bulk_diagnostic(entry):
			waiting_for_credit = true
			continue
		# A metered head already set the next attempt for these segments.
		# Keep looking for unrelated traffic without validating its whole tail.
		if short_span_blocked and entry.observed_playtime and not entry.session_event and entry.attempts == 0: continue
		# Keep the business envelope isolated. A refused batch can never
		# take a diagnostic, playtime or another SDK record down with it.
		var business: bool = entry.event.event_name == BizEvents.EVENT
		if not batch_entries.is_empty() and (business != (batch_entries[0].event.event_name == BizEvents.EVENT) \
				or (business and batch_entries.size() >= BizEvents.BURST)):
			break
		# A retry or a restored observation must also travel alone.
		if entry.startup_event and not batch_entries.is_empty(): break
		if timed:
			var selection_now := _work.now_usec()
			if selection_now >= preparation_deadline:
				if (handoff_active or _host_exiting) and not batch_entries.is_empty():
					break
				if not ((handoff_active or _host_exiting) and scanned == 0):
					_work.charge(_work.now_usec() - preparation_started, session_only)
					return await _retry_session_preparation(separate, choose_route, session_only, now, flush_deadline_ms)
			if slice_ordinary and ordinary_batch and selection_now >= selection_deadline: break
		scanned += 1
		if _retire_stale_observation(entry):
			queue.erase(entry)
			continue
		# A new arrival may share a frame with an earlier sweep. Recheck the
		# selected record's lifetime/identity before it can enter a live batch.
		if (entry.owner_bound and entry.playtime_owner != current_playtime_owner) or _entry_remaining_ms(entry, now) <= 0:
			queue.erase(entry)
			_drop_entry(entry, "expired_events")
			continue
		if business:
			if not batch_entries.is_empty() and (not _same_ordinary_scope(batch_entries[0], entry) \
					or entry.recovery == null or entry.recovery.business_generation != batch_entries[0].recovery.business_generation): break
			if check_business:
				check_business = false
				allow_business = separate and not _host_exiting and entry.recovery != null \
					and entry.recovery.business_valid.is_valid() and entry.recovery.business_valid.call()
				if _closed or selection != _selection_revision: return _stale_selection(preparation_started, session_only)
			if not allow_business or entry.event.session_id != _session_id({}, _current_context()):
				check_business = true
				queue.erase(entry)
				_budget.release(entry.size)
				_stats.filtered += 1
				continue
		if entry.event.event_name in _RUNTIME_EVENTS:
			var is_gameload: bool = entry.event.event_name == LOAD_RESULT
			var allowed_for_entry := false
			if is_gameload:
				if check_gameload:
					check_gameload = false
					var generation_before := _separate_provider_generation
					allow_gameload = separate and _accepts_gameload_status()
					if _closed or generation_before != _separate_provider_generation:
						_work.charge(_work.now_usec() - preparation_started, session_only)
						return Result.failure("CONNECTION_CANCELLED", "Telemetry provider changed", 409)
					if selection != _selection_revision: return _stale_selection(preparation_started, session_only)
				allowed_for_entry = allow_gameload
			else:
				if check_runtime:
					check_runtime = false
					var generation_before := _separate_provider_generation
					allow_runtime = separate and _supports_separate_batch_provider() and _supports_session_capability("client_runtime_events")
					if _closed or generation_before != _separate_provider_generation:
						_work.charge(_work.now_usec() - preparation_started, session_only)
						return Result.failure("CONNECTION_CANCELLED", "Telemetry provider changed", 409)
					if selection != _selection_revision: return _stale_selection(preparation_started, session_only)
				allowed_for_entry = allow_runtime
			if not allowed_for_entry or not _routes_separately(entry.event.event_name) or not is_event_name_allowed(entry.event.event_name) or not _has_runtime_attempt(entry.event):
				if is_gameload and _exit_delivery != null:
					_exit_delivery.unexpect(entry.event.event_id)
				queue.erase(entry)
				_budget.release(entry.size)
				_stats.filtered += 1
				continue
		if entry.channel_generation >= 0 and entry.channel_generation != _channel_generation:
			queue.erase(entry)
			_budget.release(entry.size)
			_stats.filtered += 1
			continue
		# A replacement destination can support lifecycle without supporting spans.
		if entry.event.event_name == EFFECTIVE_EVENT:
			var is_loading_hb: bool = _is_loading_heartbeat(entry.event)
			if is_loading_hb:
				if check_loading_hb:
					check_loading_hb = false
					var generation_before := _separate_provider_generation
					allow_loading_hb = _accepts_loading_heartbeat()
					if _closed or generation_before != _separate_provider_generation:
						_work.charge(_work.now_usec() - preparation_started, session_only)
						return Result.failure("CONNECTION_CANCELLED", "Telemetry provider changed", 409)
					if selection != _selection_revision: return _stale_selection(preparation_started, session_only)
				if not allow_loading_hb:
					queue.erase(entry)
					_budget.release(entry.size)
					_stats.filtered += 1
					continue
			else:
				if check_effective:
					check_effective = false
					var generation_before := _separate_provider_generation
					allow_effective = _accepts_effective_playtime()
					if _closed or generation_before != _separate_provider_generation:
						_work.charge(_work.now_usec() - preparation_started, session_only)
						return Result.failure("CONNECTION_CANCELLED", "Telemetry provider changed", 409)
					if selection != _selection_revision: return _stale_selection(preparation_started, session_only)
				if not allow_effective:
					queue.erase(entry)
					_budget.release(entry.size)
					_stats.filtered += 1
					continue
		# An incompatible pending event would reject the entire host batch.
		# Consult the observer at most once per batch, only for lifecycle work.
		if entry.session_event and entry.event.event_name == "gamewave.client_lifecycle":
			if check_lifecycle:
				check_lifecycle = false
				var checked_generation := _separate_provider_generation
				allow_lifecycle = _lifecycle_route_supported.is_valid() and _lifecycle_route_supported.call()
				if _closed or checked_generation != _separate_provider_generation:
					_work.charge(_work.now_usec() - preparation_started, session_only)
					return Result.failure("CONNECTION_CANCELLED", "Telemetry provider changed", 409)
				if selection != _selection_revision: return _stale_selection(preparation_started, session_only)
			if not allow_lifecycle:
				queue.erase(entry)
				_budget.release(entry.size)
				_stats.filtered += 1
				continue
			if entry.event.get("payload") is Dictionary and entry.event.payload.has("platform_loaded_at"):
				if check_gameload:
					check_gameload = false
					var gl_gen := _separate_provider_generation
					allow_gameload = separate and _accepts_gameload_status()
					if _closed or gl_gen != _separate_provider_generation:
						_work.charge(_work.now_usec() - preparation_started, session_only)
						return Result.failure("CONNECTION_CANCELLED", "Telemetry provider changed", 409)
					if selection != _selection_revision: return _stale_selection(preparation_started, session_only)
				if not allow_gameload:
					entry.event.payload.erase("platform_loaded_at")
					_prepare_entry_encoding(entry, mobile_log, runtime_metadata)
		if not is_event_name_allowed(entry.event.event_name):
			queue.erase(entry)
			_budget.release(entry.size)
			_stats.filtered += 1
			continue
		var provenance_status := _queued_entry_status(entry.event, entry.channel_generation,
			entry.entry_context_generation, entry.playtime_owner, entry.captured_subject,
			entry.play_session_id, current_playtime_owner)
		if selection != _selection_revision: return _stale_selection(preparation_started, session_only)
		if provenance_status == "drop":
			queue.erase(entry)
			_budget.release(entry.size)
			_stat_dropped += 1
			continue
		if provenance_status == "wait":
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
		# Do not let a fresh record exempt a health report or retry from its
		# own credit and timing checks, or inherit that report's soft target.
		var ordinary_entry := _fresh_ordinary(entry)
		var prompt_metered := _prompt_metered(entry)
		if startup_hold and not ordinary_entry and not prompt_metered:
			if entry.session_event: session_credit_blocked = true
			waiting_for_credit = true
			continue
		if not batch_entries.is_empty() and not _host_exiting:
			if separate_protected and (ordinary_batch != ordinary_entry or prompt_metered_batch != prompt_metered): break
			# Keep snapshots out of short playtime batches.
			if prompt_metered and entry.health_event != batch_entries[0].health_event: break
			if (separate_protected or _background_enabled) and ordinary_batch and ordinary_entry \
					and not _same_ordinary_scope(batch_entries[0], entry): break
		var session_batch := _is_session_entry(entry) if batch_entries.is_empty() else _is_session_entry(batch_entries[0])
		var target := maxi(_budget.target_batch_bytes, SESSION_BATCH_BYTES) if session_batch else routine_target
		# Once gameplay cleanup has completed, pack queued detail under the
		# existing terminal allowance instead of spending it on request overhead.
		# When the host confirms durable spool persistence, drain remaining
		# batches locally up to the handoff target without network pacing waits.
		# Session FIFO, hard caps and retry deadlines still apply.
		if handoff_active:
			target = mini(_budget.max_batch_bytes, _budget.HOST_EXIT_HANDOFF_TARGET_BYTES)
		elif _host_exiting and not session_batch:
			target = _budget.target_batch_bytes if exit_body_capped else mini(maxi(routine_target, exit_target), _budget.max_batch_bytes)
		# Active gameplay keeps health reports and retries in small bodies.
		elif not session_batch and (entry.exit_critical or entry.health_event or entry.attempts > 0 or retry or (not batch_entries.is_empty() and batch_entries[0].health_event)):
			target = _budget.target_batch_bytes
		if not batch_entries.is_empty() and (_is_session_entry(entry) != session_batch or body_bytes + addition > mini(target, _budget.max_batch_bytes)): break
		var entry_wait := 0 if handoff_active else _budget.wait_ms(body_bytes + addition, now, early_startup, ordinary_entry, session_exit and session_batch, prompt_metered)
		if entry_wait > 0:
			if prompt_metered:
				if not batch_entries.is_empty(): break
				report_wait = entry_wait if report_wait == 0 else mini(report_wait, entry_wait)
				if entry.observed_playtime and not session_batch: short_span_blocked = true
			if session_batch and (session_exit or _prompt_uploads()):
				if not batch_entries.is_empty(): break
				# Smaller followers cannot pass an unfunded session head.
				# Other traffic can still use its own ordinary allowance.
				session_credit_blocked = true
			# A standalone launch costs one extra request. During an explicit
			# flush, let a short refill keep the session tail together instead
			# of stranding its last record behind the next ordinary interval.
			if session_batch and not batch_entries.is_empty() and not _host_exiting \
					and now < _ordinary_wake_ms and entry_wait < _budget.GAMEPLAY_POLL_MS \
					and now + entry_wait < flush_deadline_ms:
				_work.charge(_work.now_usec() - preparation_started, session_only)
				_set_next_drain(separate, now + entry_wait, false, true)
				return Result.success(_flush_result("paced"))
			waiting_for_credit = true
			continue
		# Split only at the first gap. A pending head must never be
		# overtaken, and a paced request should still cover the whole group.
		if encoded.is_empty() and not needs_encoding:
			if slice_ordinary and ordinary_batch and not _budget.congested(now):
				synchronous = not _can_encode_async()
				if _closed or selection != _selection_revision: return _stale_selection(preparation_started, session_only)
				if not synchronous: break
			needs_encoding = true
		batch_entries.append(entry)
		ordinary_batch = ordinary_entry
		prompt_metered_batch = prompt_metered
		if entry.owner_bound: check_owner = true
		encoded_parts.append(encoded)
		body_bytes += addition
		retry = retry or entry.attempts > 0
		if entry.startup_event: break
	if batch_entries.is_empty():
		# A session-only turn never examined the ordinary entries. When only
		# the protected stream is paced, yield CPU instead of making fresh
		# traffic inherit its one-second credit poll. No lease or timer reset.
		var retry_ordinary := session_only and waiting_for_credit and _prompt_uploads() \
			and _budget.pacing_wait_ms(now) == 0 \
			and (startup_hold or _budget.pacing_wait_ms(now, false) > 0) and queue.size() > candidates.size() \
			and queue.any(_prompt_candidate)
		_work.charge(_work.now_usec() - preparation_started, session_only)
		if not allow_lifecycle:
			if queue.is_empty(): return Result.success(_flush_result("filtered"))
		if waiting_for_identity:
			_set_next_drain(separate, now + 1000, true)
			return Result.success(_flush_result("identity_pending"))
		if retry_ordinary:
			_set_next_drain(separate, now + 50)
			return Result.success(_flush_result("cpu_budget"))
		if waiting_for_credit:
			# Re-evaluate bounded credit waits when the queue changes. An unfunded
			# large event must not pin small reports behind a multi-minute timer.
			var delay := mini(report_wait, 1000) if report_wait > 0 else 1000
			if startup_hold: delay = mini(delay, _ordinary_wake_ms - now)
			_set_next_drain(separate, now + delay, _host_exiting or _budget.pacing_wait_ms(now) == 0, true)
		return Result.success(_flush_result("paced" if waiting_for_credit else "oversize"))
	# Selection never mixes session and non-session records in a batch.
	session_exit = session_exit and batch_entries[0].session_event
	var wait := 0 if handoff_active else _budget.wait_ms(body_bytes, now, early_startup, ordinary_batch, session_exit, prompt_metered_batch)
	if wait > 0:
		_work.charge(_work.now_usec() - preparation_started, session_only)
		_set_next_drain(separate, maxi(_route_next_drain_ms(separate), now + mini(wait, 1000)))
		return Result.success(_flush_result("paced"))
	if needs_encoding:
		var background := not synchronous and _can_encode_async()
		if _closed or selection != _selection_revision: return _stale_selection(preparation_started, session_only)
		if background:
			if not _encode_async(batch_entries, separate, provider_generation, destination):
				return _wait_for_worker(preparation_started, session_only)
			_work.charge(_work.now_usec() - preparation_started, session_only)
			return Result.success(_flush_result("encoding"))
		# Synchronous modes (including explicit shutdown) retain progress.
		for index in batch_entries.size():
			if not encoded_parts[index].is_empty(): continue
			var pending := batch_entries[index]
			_prepare_entry_encoding(pending, mobile_log, runtime_metadata)
			if pending.encoded_bytes != pending.size:
				queue.erase(pending)
				_drop_entry(pending, "oversize_events")
				return _stale_selection(preparation_started, session_only)
			encoded_parts[index] = pending.encoded_json
			if timed and _work.now_usec() >= preparation_deadline:
				_work.charge(_work.now_usec() - preparation_started, session_only)
				return await _retry_session_preparation(separate, choose_route, session_only, now, flush_deadline_ms)
	var body_only: bool = provider is PlaywaveTelemetryClient and provider.get_script() == PlaywaveTelemetryClient and provider._accepts_body_only()
	var snapshot := batch_entries[0].background_snapshot
	var automatic := not early_startup and not _host_exiting and not handoff_active \
			and _budget.session_exit_deadline_ms < 0 and flush_deadline_ms == 0 and _flush_operation == null
	# During host shutdown the playtime observer has retired. Reuse the native
	# HTTP worker instead of polling every request stage on a game frame.
	# PlatformClient still resolves managed transport first. Handoff, the
	# shared lease, session priority and dispatch deadlines remain unchanged.
	var worker_ready := body_only and not early_startup and not handoff_active \
			and (_background_upload_enabled or (_background_enabled and not _host_exiting)) \
			and _worker_frame_ready(snapshot or _host_exiting)
	if _closed or selection != _selection_revision: return _stale_selection(preparation_started, session_only)
	if body_only and automatic and snapshot and not worker_ready and (_background_enabled or _background_upload_enabled):
		return _wait_for_worker(preparation_started, session_only)
	var threaded := worker_ready and _ensure_worker()
	if automatic and worker_ready and not threaded: return _wait_for_worker(preparation_started, session_only)
	var batch: Array[Dictionary] = []
	var encoded_batch := ""
	var body := PackedByteArray()
	if not body_only:
		for index in batch_entries.size():
			if timed and (handoff_active or _host_exiting) and not batch.is_empty() and _work.now_usec() >= preparation_deadline:
				batch_entries.resize(index)
				encoded_parts.resize(index)
				body_bytes = EnvelopeCodec.BATCH_ENVELOPE_BYTES
				retry = false
				for part_index in batch_entries.size():
					body_bytes += batch_entries[part_index].encoded_bytes + (EnvelopeCodec.EVENT_SEPARATOR_BYTES if part_index > 0 else 0)
					retry = retry or batch_entries[part_index].attempts > 0
				break
			batch.append(batch_entries[index].event.duplicate(true))
		encoded_batch = EnvelopeCodec.encode_batch(encoded_parts)
	elif batch_entries.size() == 1 and batch_entries[0].final_body.size() == body_bytes:
		body = batch_entries[0].final_body
		_batches_off_thread += 1
	elif same_route and prepared.entries == batch_entries and prepared.parts == encoded_parts and prepared.body.size() == body_bytes:
		body = prepared.body
		_batches_off_thread += 1
	else:
		# A changed selection needs a new body, with the same execution policy.
		if threaded and automatic and _background_enabled:
			if not _encoder.offer_batch(encoded_parts): return _wait_for_worker(preparation_started, session_only)
			var job := BatchJob.new()
			job.entries = batch_entries
			job.parts = encoded_parts
			job.expected_bytes = body_bytes
			job.separate = separate
			job.generation = provider_generation
			job.destination = destination
			job.selection = selection
			job.tail_id = tail_id
			job.session_only = session_only
			job.defer_diagnostics = defer_diagnostics
			_encoding = job
			_sealed[int(separate)] = true
			(Engine.get_main_loop() as SceneTree).process_frame.connect(_poll_encoding, CONNECT_ONE_SHOT)
			_work.charge(_work.now_usec() - preparation_started, session_only)
			return Result.success(_flush_result("encoding"))
		body = EnvelopeCodec.encode_batch(encoded_parts).to_utf8_buffer()
	if (check_owner and _playtime_owner() != current_playtime_owner) or selection != _selection_revision:
		return _stale_selection(preparation_started, session_only)
	_work.charge(_work.now_usec() - preparation_started, session_only)
	if timed and not handoff_active and not _host_exiting and _work.time_remaining(session_only) == 0:
		return await _retry_session_preparation(separate, choose_route, session_only, now, flush_deadline_ms)
	# Reentrant identity and lifecycle observers can also change the route
	# during preparation. Leave the queue and lease intact for a fresh plan.
	if _closed or provider_generation != (_separate_provider_generation if separate else _provider_generation) or destination != _http_destination(provider):
		return Result.failure("CONNECTION_CANCELLED", "Telemetry destination changed", 409)
	var batch_is_session := _is_session_entry(batch_entries[0])
	var batch_has_exit_critical := false
	for entry: QueueEntry in batch_entries:
		if _is_exit_critical_entry(entry):
			batch_has_exit_critical = true
			break
	if _host_exiting and not handoff_active and not batch_has_exit_critical and _direct_background_exit_expired(Time.get_ticks_msec()):
		return Result.success(_flush_result("background_capped"))
	# Reentrant preparation and ordinary callbacks share the negotiated deadline.
	if _exit_delivery != null and _exit_delivery.expired():
		return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Host exit deadline reached", 408)
	now = Time.get_ticks_msec()
	if not timed and flush_deadline_ms > 0 and now >= flush_deadline_ms:
		return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Telemetry flush timed out", 408, _flush_result("timeout"))
	if session_exit and now >= _budget.session_exit_deadline_ms:
		return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Session exit deadline reached", 408)
	var lease_started := _budget.begin_handoff(body_bytes, retry) if handoff_active else _budget.begin(body_bytes, retry, now, early_startup, ordinary_batch, session_exit, prompt_metered_batch)
	if not lease_started: return Result.success(_flush_result("draining"))
	if early_startup:
		batch_entries[0].early_startup = false
		# Keep ordinary automatic uploads spaced after launch. Explicit
		# shutdown flushes retain their short diagnostic window.
		if now >= _ordinary_wake_ms and _budget.pacing_wait_ms(now) == 0:
			_ordinary_wake_ms = now + _budget.NORMAL_GAP_MS
			# Either route's queued callback can select this launch. Retire both
			# old wakes before a synchronous receipt releases the shared lease.
			# Completion rearms both routes against the new window, preserving
			# destination cooldowns and any pending early draw.
			_invalidate_drain(false)
			_invalidate_drain(true)
	_prefer_separate = not separate
	_session_batches = mini(2, _session_batches + 1) if batch_is_session else 0
	_set_route_draining(separate, true)
	if not batch_entries[0].startup_event: _sealed[int(separate)] = false
	for entry: QueueEntry in batch_entries:
		queue.erase(entry)
		if _is_effective_span(entry.event): _effective_diagnostics.in_flight += 1
	var generation := _closed_generation
	# Provider replacement cancels logical service operations, not an HTTP body
	# already being sent. Keep the shared lease until the actual call returns.
	# Consume the hint on attempt. A failed, rejected or superseded request
	# cannot grant a follow-up burst, even if old upload credit remains.
	if separate: _separate_fast_until_ms = 0
	else: _fast_until_ms = 0
	if separate: _separate_exit_receipt = null
	else: _exit_receipt = null
	if separate: _separate_exit_handoff = null
	else: _exit_handoff = null
	if separate: _separate_in_flight_events = batch_entries.size()
	else: _in_flight_events = batch_entries.size()
	_in_flight_critical = handoff_active or batch_has_exit_critical
	if provider is PlaywaveTelemetryClient:
		if _host_exiting and not _in_flight_critical and _host_exit_background_deadline_ms > 0:
			var remaining_bg_ms := maxi(100, _host_exit_background_deadline_ms - Time.get_ticks_msec())
			provider._next_timeout_override_seconds = float(remaining_bg_ms) / 1000.0
		else:
			provider._next_timeout_override_seconds = 0.0
	var result: SdkDataResult
	if (_exit_delivery != null and _exit_delivery.expired()) or (session_exit and Time.get_ticks_msec() >= _budget.session_exit_deadline_ms):
		result = Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Exit deadline reached", 408)
	else:
		if not handoff_active and not early_startup:
			# Measure pacing at dispatch, excluding preparation and queue removal.
			# A truncated millisecond could otherwise shorten the shared minimum.
			_budget.mark_attempt(ceili(Time.get_ticks_usec() / 1000.0), (ordinary_batch or prompt_metered_batch) and not retry)
		if body_only:
			var offer := _offer_upload if threaded and _background_upload_enabled else Callable()
			result = await provider._submit_prepared(batch_entries.size(), body, offer, batch_entries[0].event.event_name == BizEvents.EVENT)
			if _encoder != null and not _background_upload_enabled and not _background_enabled: _stop_encoder()
		elif provider.has_method("submit_encoded_batch"):
			result = Result.normalize(await provider.call("submit_encoded_batch", batch, encoded_batch))
		else:
			result = Result.normalize(await provider.call("submit_batch", batch))
	if _closed or generation != _closed_generation: return result
	var effective_count := _effective_diagnostics.in_flight
	_effective_diagnostics.in_flight = 0
	if separate: _separate_in_flight_events = 0
	else: _in_flight_events = 0
	_in_flight_critical = false
	var declined := threaded and not result.ok and result.error._failure_stage == "upload_not_started"
	if declined: _budget.cancel_unstarted(body_bytes, retry)
	_budget.busy = false
	# Prepared HTTP validates this count in _send_telemetry. Other providers
	# can mutate the detached array, so only the service selection is authoritative.
	if result.ok and not body_only and not EnvelopeCodec.valid_batch_counts(result.data, batch_entries.size()):
		# Preserve the negotiated exit's terminal failure for malformed host
		# receipts. Waiting for another attempt can consume the host deadline.
		var receipt_status := result.status_code if separate and _exit_delivery != null else 502
		result = Result.failure("INVALID_RESPONSE", "Invalid telemetry batch counts", receipt_status)
	if provider_generation != (_separate_provider_generation if separate else _provider_generation):
		# Retain the actual HTTP lease until completion, but do not let an old
		# receipt spend retries or reset the replacement's authentication streak.
		_requeue(batch_entries, separate)
		result = Result.failure("CONNECTION_CANCELLED", "Telemetry provider changed", 409)
	elif declined:
		# No transport took ownership. Retain the batch without spending a retry.
		_requeue(batch_entries, separate)
		_deferred_frame.fill(Engine.get_process_frames())
		result = Result.success(_flush_result("encoding"))
	elif not result.ok and batch_entries[0].event.event_name == BizEvents.EVENT:
		# A refused optional observation must not suspend playtime, request
		# credential renewal or mark a concurrent exit flush as failed.
		# Keep Retry-After on the business lane and release the batch once.
		var wait_ms := maxi(RETRY_FLOOR_MS, RetryAfter.from_result(result))
		_business_wake_ms = maxi(_business_wake_ms, Time.get_ticks_msec() + wait_ms)
		for entry: QueueEntry in batch_entries: _budget.release(entry.size)
		_stats.failed += batch_entries.size()
		result = Result.success(_flush_result("business_dropped"))
	elif result.ok:
		var received := Time.get_ticks_msec()
		var accepted_count := int(result.data.accepted)
		var duplicates_count := int(result.data.get("duplicates", 0))
		var handoff_marker := _host_exiting and str(result.data.get("handoff", "")) == "persisted"
		var host_persisted := handoff_marker and accepted_count > 0
		if host_persisted:
			if destination == _http_destination(provider):
				var handoff_receipt := ExitHandoffReceipt.new(destination, received)
				if separate: _separate_exit_handoff = handoff_receipt
				else: _exit_handoff = handoff_receipt
			_budget.record_handoff(accepted_count)
			_stats.handed_off_batches += 1
			_stats.handed_off_events += accepted_count
		elif not handoff_marker:
			if accepted_count > 0 or duplicates_count > 0:
				_stats.server_uploaded_batches += 1
				_stats.server_uploaded_events += accepted_count
			var elapsed_ms := received - now
			var rejected_count := int(result.data.get("rejected", 0))
			if (accepted_count > 0 or duplicates_count > 0) and rejected_count == 0 and destination == _http_destination(provider):
				if _host_exiting and not exit_body_capped:
					var initial_target := mini(_budget.HOST_EXIT_DIRECT_INITIAL_TARGET_BYTES, _budget.max_batch_bytes)
					var floor_bytes := _budget.target_batch_bytes if exit_degraded else initial_target
					var receipt := ExitBatchReceipt.new(destination, received, body_bytes, elapsed_ms, floor_bytes)
					if separate: _separate_exit_receipt = receipt
					else: _exit_receipt = receipt
				if elapsed_ms <= _FAST_RECEIPT_MS and not exit_body_capped:
					if separate:
						_separate_fast_destination = destination
						_separate_fast_until_ms = received + _FAST_RECEIPT_VALID_MS
					else:
						_fast_destination = destination
						_fast_until_ms = received + _FAST_RECEIPT_VALID_MS
			elif _host_exiting and destination == _http_destination(provider) and (rejected_count > 0 or (accepted_count == 0 and duplicates_count == 0)):
				_set_exit_direct_degraded(separate, provider_generation, destination, true)
		_stats.accepted += accepted_count
		_stats.rejected += int(result.data.get("rejected", 0))
		_stats.duplicates += int(result.data.get("duplicates", 0))
		_stats.sent += batch_entries.size()
		if effective_count > 0:
			_effective_diagnostics.receipt(effective_count, batch_entries.size(), result.data)
		if separate and _exit_delivery != null:
			_exit_delivery.confirm(batch_entries, result.data)
		for entry: QueueEntry in batch_entries: _budget.release(entry.size)
		if separate:
			_separate_auth_required_signalled = false
			_separate_auth_failures = 0
			_separate_retry_backoff = false
			_separate_retry_after_ms = 0
		else:
			_auth_required_signalled = false
			_auth_failures = 0
		_set_next_drain(separate, 0)
	elif _is_auth_pending(result):
		_requeue(batch_entries, separate)
		if separate:
			_separate_retry_backoff = false
			_separate_retry_after_ms = 0
		_set_next_drain(separate, _auth_retry_deadline(separate), true)
		if separate:
			if provider == _separate_provider and not _provider_is_host_owned(provider): _notify_separate_auth_required()
		elif provider == _provider: _notify_auth_required()
	else:
		var failed_elapsed_ms := Time.get_ticks_msec() - now
		var err_code := str(result.error.code) if result.error != null else ""
		if _host_exiting and destination == _http_destination(provider):
			# An automatic upload may finish while the exit flush waits on
			# its lease. Record its refusal before releasing the queue slot.
			if (not _is_retryable(result) or err_code == "TELEMETRY_UNSUPPORTED") and not _rejected_single_body(result):
				_exit_route_failures[separate] = result
			if result.status_code in [400, 413, 422]:
				# Permanent body/size rejections pin direct exit grouping at 1 KiB
				# for the rest of this exit so fast-RTT 413-capped endpoints cannot
				# bounce back to 8 KiB / 32 KiB and drop later batches.
				_set_exit_direct_body_capped(separate, provider_generation, destination, true)
			elif result.status_code in [0, 408, 504] \
					or err_code in ["REQUEST_TIMEOUT", "RECOVERY_DEADLINE_MISSED", "TELEMETRY_HOST_TIMEOUT"] \
					or failed_elapsed_ms > 2500:
				_set_exit_direct_degraded(separate, provider_generation, destination, true)
		_requeue_or_drop(batch_entries, result, separate)
	_set_route_draining(separate, false)
	_resume_gameplay_waits()
	# Alternate destination preference after completion; both share one budget
	# and one in-flight upload, rather than doubling bursts across hosts.
	if separate:
		_schedule_drain()
		_schedule_separate_drain()
	else:
		_schedule_separate_drain()
		_schedule_drain()
	return result


func _stale_selection(started: int, session_only: bool) -> SdkDataResult:
	# The scheduler or flush loop will select again under the remaining
	# budget. Neither charge a request nor release a replaced entry twice.
	_work.charge(_work.now_usec() - started, session_only)
	return Result.success(_flush_result("queue_changed"))


func _retry_session_preparation(separate: bool, choose_route: bool, session_only: bool, now: int, flush_deadline_ms: int) -> SdkDataResult:
	# Normal preparation may start with a small positive remainder. If it runs
	# out, make exactly one session-only attempt before deferring the route.
	if not session_only and _work.time_remaining(true) > 0:
		var started := _work.now_usec()
		var pending := false
		for route: bool in [separate, not separate] if choose_route else [separate]:
			if _route_queue(route).any(func(entry: QueueEntry) -> bool: return _is_session_entry(entry)):
				pending = true
				break
		_work.charge(_work.now_usec() - started, true)
		if pending: return await _drain_batch(separate, choose_route, true, flush_deadline_ms)
	return _yield_drain_cpu(separate, now)


func _yield_drain_cpu(separate: bool, now: int) -> SdkDataResult:
	if _direct_exit_flushing:
		# The live flush already waits on process_frame. End this frame's
		# dispatch turns without adding a 50 ms timer or touching backoff.
		_dispatches_this_frame = MAX_DISPATCHES_PER_FRAME
	else:
		_set_next_drain(separate, maxi(_route_next_drain_ms(separate), now + 50))
	return Result.success(_flush_result("cpu_budget"))


# Keep the original session FIFO ahead of any accumulated periodic reports.
# Both groups can share the same funded batch. No scan on idle frames.
func _append_session_candidates(queue: Array, candidates: Array[QueueEntry]) -> void:
	var has_periodic := false
	for entry: QueueEntry in queue:
		if entry.periodic: has_periodic = true
		elif entry.session_event: candidates.append(entry)
	if has_periodic:
		for entry: QueueEntry in queue:
			if entry.periodic: candidates.append(entry)


func _is_session_entry(entry: QueueEntry) -> bool:
	return entry.session_event


func _is_exit_critical_entry(entry: QueueEntry) -> bool:
	return entry.exit_critical


func _ordinary_candidates(queue: Array, now: int, session_only: bool, direct_background_expired: bool) -> Array[QueueEntry]:
	# Give sparse session observations an opportunity before startup backlog.
	# After two session batches, serve background work; route preference also
	# rotates under the same physical lease and credit policy.
	var candidates: Array[QueueEntry] = []
	var session_first := session_only or direct_background_expired or _session_batches < 2 or not _has_background(queue)
	if session_first:
		_append_session_candidates(queue, candidates)
	if direct_background_expired and not session_only:
		# All SESSION_EVENT_NAMES (including common_app_gameplay_error and
		# input and gap gamewave.effective_playtime) retain the 12 s exit
		# deadline even when they do not consume the gameplay CPU reserve.
		for entry: QueueEntry in queue:
			if not entry.session_event and entry.exit_critical:
				candidates.append(entry)
	for entry: QueueEntry in queue:
		if session_only or direct_background_expired: break
		if entry.health_event: candidates.append(entry)
	# Give delayed intervals the next ordinary detail turn. Keep health,
	# session FIFO, exit reserves and the small routine batch target intact.
	var suspended_ms := _budget.playtime_suspended_ms(now)
	if not session_only and not direct_background_expired and suspended_ms > 0:
		for entry: QueueEntry in queue:
			if not entry.session_event and entry.playtime_evidence and suspended_ms > entry.admitted_playtime_suspend_ms:
				candidates.append(entry)
	for entry: QueueEntry in queue:
		if session_only or direct_background_expired: break
		if entry.playtime_evidence and suspended_ms > entry.admitted_playtime_suspend_ms: continue
		if entry.event.event_name == BizEvents.EVENT and not _host_exiting and now < _business_wake_ms: continue
		if not entry.health_event and not entry.session_event: candidates.append(entry)
	if not session_first:
		_append_session_candidates(queue, candidates)
	return candidates


func _has_background(queue: Array) -> bool:
	for entry: QueueEntry in queue:
		if not entry.session_event: return true
	return false


func _prepare_entry_encoding(entry: QueueEntry, mobile: bool, metadata: bool) -> void:
	# Retain completed pure conversion even if this attempt later exhausts CPU.
	# One encoding replaces the old one; admission occupancy never changes.
	entry.final_body = PackedByteArray()
	entry.encoded_json = EnvelopeCodec.encode_event(entry.event, mobile, metadata)
	entry.encoded_bytes = entry.encoded_json.to_utf8_buffer().size()
	entry.mobile_log = mobile
	entry.runtime_metadata = metadata


# Selection is global, so a primary-route flush cannot starve the independent
# collector. Cooling destinations never block a currently eligible one.
func _select_route(now: int, fallback := false, session_only := false) -> bool:
	if _startup_ready(now): return true
	var routes: Array[bool] = []
	var configured_routes: Array[bool] = []
	for separate: bool in [_prefer_separate, not _prefer_separate]:
		if _route_queue(separate).is_empty() or not (_supports_separate_batch_provider() if separate else _supports_batch_provider()):
			continue
		if _host_exiting and not _route_has_exit_work(separate, now):
			continue
		if session_only and not _route_queue(separate).any(func(entry: QueueEntry) -> bool: return _is_session_entry(entry)): continue
		if separate and _only_business_waiting(now): continue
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
	# There is no competing destination. In particular a finished worker
	# batch need not search the entire queue for session priority again.
	if routes.size() == 1: return routes[0]
	# A CPU yield or credit wait belongs to one destination. In the
	# immediate path and the short exit flush prefer a ready destination.
	if routes.size() == 2 and (now < _budget.session_exit_deadline_ms or _prompt_uploads()) \
			and (now < _next_drain_ms or now < _separate_next_drain_ms):
		return _separate_next_drain_ms < _next_drain_ms
	if _budget.minimum_pacing_wait_ms(now) > 0 or _budget.wait_ms(EnvelopeCodec.BATCH_ENVELOPE_BYTES, now) > 0:
		for separate: bool in routes:
			if _has_exit_handoff(separate, now) and now >= _route_next_drain_ms(separate):
				return separate
	if _host_exiting and not session_only:
		# Give critical exit observations their first turn, then finish armed
		# local durable handoff routes (~20 ms/batch) before spending exit time
		# on direct-HTTP background diagnostics.
		if _session_batches < 2:
			for separate: bool in routes:
				for entry: QueueEntry in _route_queue(separate):
					if _is_exit_critical_entry(entry): return separate
		for separate: bool in routes:
			if _has_exit_handoff(separate, now) and now >= _route_next_drain_ms(separate):
				return separate
	for separate: bool in routes:
		for entry: QueueEntry in _route_queue(separate):
			if session_only and _is_session_entry(entry): return separate
			if (_session_batches < 2 and _is_session_entry(entry)) or (_session_batches >= 2 and not _is_session_entry(entry)):
				return separate
	return routes[0] if not routes.is_empty() else fallback


func _retire_stale_observation(entry: QueueEntry) -> bool:
	if entry.recovery == null or entry.recovery.current(self): return false
	_budget.release(entry.size)
	_stats.filtered += 1
	return true


func _requeue(entries: Array[QueueEntry], separate: bool) -> void:
	# An older in-flight record can precede the queued expiry deadline.
	if not entries.is_empty(): _next_prune_ms = 0
	var queue := _route_queue(separate)
	var now := Time.get_ticks_msec()
	for index in range(entries.size() - 1, -1, -1):
		var entry := entries[index]
		if _retire_stale_observation(entry): continue
		if _entry_remaining_ms(entry, now) <= 0:
			_drop_entry(entry, "expired_events")
		else:
			# A retry still owns its original slot and bytes, even when
			# newer samples arrived while this request was in flight.
			queue.push_front(entry)


func _requeue_or_drop(entries: Array[QueueEntry], result: SdkDataResult, separate := false) -> void:
	var retryable := _is_retryable(result) and str(result.error.code) != "CONNECTION_CANCELLED"
	var retry_attempt := 0
	var retry_entries: Array[QueueEntry] = []
	for entry: QueueEntry in entries:
		entry.attempts += 1
		retry_attempt = maxi(retry_attempt, entry.attempts)
		if _is_effective_span(entry.event): _effective_diagnostics.send_errors += 1
		if retryable and entry.attempts <= max_retries: retry_entries.append(entry)
		else:
			_budget.release(entry.size)
			if _is_effective_span(entry.event): _effective_diagnostics.failed += 1
			_stats.failed += 1
	_requeue(retry_entries, separate)
	var protect_route := _budget.immediate_upload_enabled and not _host_exiting
	if retryable and retry_attempt > 0 and (protect_route or not _route_queue(separate).is_empty()):
		# A new event cannot jump a failed destination's cooldown, even if
		# its last retry was just dropped. The other route keeps its turn.
		var now := Time.get_ticks_msec()
		var server_retry_after := RetryAfter.from_result(result)
		if separate:
			_separate_retry_backoff = true
			_separate_retry_after_ms = now + server_retry_after if server_retry_after > 0 else 0
		var delay := mini(30000, 1000 << mini(retry_attempt - 1, 5))
		if protect_route:
			delay = maxi(server_retry_after, maxi(RETRY_FLOOR_MS, delay) + _auth_random.randi_range(0, 249))
		else:
			delay += (now + retry_attempt * 17) % 250
		_set_next_drain(separate, now + delay, true)
	else:
		if separate:
			_separate_retry_backoff = false
			_separate_retry_after_ms = 0
		_set_next_drain(separate, 0)


func _route_cooling(separate: bool) -> bool:
	if not _budget.immediate_upload_enabled or _host_exiting: return false
	if (_separate_waiting_for_credit if separate else _primary_waiting_for_credit): return false
	return (_separate_blocked_ms if separate else _primary_blocked_ms) > Time.get_ticks_msec()


func _set_route_draining(separate: bool, value: bool) -> void:
	if separate: _separate_draining = value
	else: _draining = value


func _set_next_drain(separate: bool, value: int, blocked := false, waiting_for_credit := false) -> void:
	# A CPU yield can happen before selection. It must not turn a harder
	# destination cooldown into a replaceable soft timer.
	if not blocked and value > 0 and _route_cooling(separate): return
	_gameplay_waits.erase(separate)
	if waiting_for_credit and (_budget.immediate_upload_enabled or _budget.unmetered_upload_enabled):
		var now := Time.get_ticks_msec()
		if _budget.gameplay_paused(now) or _budget.congested(now) or _budget.defer_diagnostics(now): _gameplay_waits[separate] = true
	if separate:
		_separate_waiting_for_credit = waiting_for_credit
		_separate_next_drain_ms = value
		_separate_blocked_ms = value if blocked else 0
	else:
		_primary_waiting_for_credit = waiting_for_credit
		_next_drain_ms = value
		_primary_blocked_ms = value if blocked else 0


func _drop_entry(entry: QueueEntry, reason: String) -> void:
	if _is_effective_span(entry.event):
		if reason == "expired_events": _effective_diagnostics.expired += 1
		elif reason == "overflow_events": _effective_diagnostics.evicted += 1
	_budget.release(entry.size)
	_budget.counters[reason] += 1
	_stat_dropped += 1
	if reason == "expired_events" and Time.get_ticks_msec() >= _next_expiry_warning_ms:
		_next_expiry_warning_ms = Time.get_ticks_msec() + 30000
		_warn_expired.call_deferred()


func _warn_expired() -> void:
	if _closed: return
	var total := int(_budget.counters.expired_events)
	var delta := total - _reported_expiries
	_reported_expiries = total
	preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd").warn("telemetry",
		"Expired %d queued events since last warning (total %d, pending %d)" % [delta, total, _budget.pending_events])


func _enforce_queue_bounds() -> void:
	while _budget.pending_bytes > _budget.configured_queue_bytes or _budget.pending_events + _legacy_queue.size() > max_queue_events:
		if not _legacy_queue.is_empty():
			_legacy_queue.pop_front()
			_stat_dropped += 1
			_budget.counters.overflow_events += 1
			continue
		var queue: Array = _queue
		for candidate: Array in [_separate_queue, _collect, _separate_collect]:
			if not candidate.is_empty() and (queue.is_empty() or candidate[0].admitted_ms < queue[0].admitted_ms):
				queue = candidate
		if queue.is_empty(): break
		_selection_revision += 1
		_drop_entry(queue.pop_front(), "overflow_events")
	# A previously admitted live request cannot be unsent by lowering a setting.
	# Retain only its occupancy; completion restores the requested queue cap.
	_budget.max_queue_bytes = maxi(_budget.configured_queue_bytes, _budget.pending_bytes)


func _is_bulk_diagnostic(entry: QueueEntry) -> bool:
	return entry.event.event_name == _SNAPSHOT_EVENT or entry.event.event_name == ClientErrorCapture.EVENT


func _mark_snapshot_admission(entry: QueueEntry) -> void:
	entry.admitted_busy_ms = _budget.busy_link_ms(entry.admitted_ms)


func _entry_remaining_ms(entry: QueueEntry, now: int) -> int:
	var lifetime := _budget.interval_age_ms if entry.periodic else _budget.max_age_ms
	return lifetime - _entry_age_ms(entry, now)


func _set_app_background(active: bool, now := -1) -> void:
	if _closed: return
	var at := Time.get_ticks_msec() if now < 0 else now
	var was_background: bool = _budget._app_background
	_budget.set_app_background(active, at)
	_next_prune_ms = 0
	if was_background and not active and not _host_exiting and not _exit_uploads_held:
		# Godot Timers advance on frame delta and freeze while the OS suspends
		# the process. Re-arm active wakes against the current monotonic clock
		# while keeping future Retry-After, auth and pacing deadlines intact.
		if _drain_scheduled: _invalidate_drain(false)
		if _separate_scheduled: _invalidate_drain(true)
		_schedule_drain()
		_schedule_separate_drain()


func _entry_age_ms(entry: QueueEntry, now: int) -> int:
	if entry.playtime_evidence:
		# Subtract gameplay and OS background suspension since this admission,
		# including on retry. Capping keeps the next prune deadline within one hour.
		var paused := maxi(0, _budget.playtime_suspended_ms(now) - entry.admitted_playtime_suspend_ms)
		var lifetime := _budget.interval_age_ms if entry.periodic else _budget.max_age_ms
		return maxi(0, now - entry.admitted_ms - mini(paused, _PLAYTIME_RESIDENCE_MS - lifetime))
	# The admitted payload is detached and immutable. Cache only its shape,
	# never the live pause clock, identity, expiry or provider eligibility.
	if not entry.incidents_checked:
		entry.has_incidents = _has_performance_incidents(entry.event)
		entry.incidents_checked = true
	var suspended := maxi(0, _budget.paused_ms(now) - entry.admitted_pause_ms) if entry.has_incidents else 0
	if entry.event.event_name == _SNAPSHOT_EVENT:
		# Preserve the original timestamp. Never subtract overlapping holds twice.
		var busy_ms := _budget.busy_link_ms(now) - entry.admitted_busy_ms
		suspended = maxi(suspended, mini(busy_ms, _PLAYTIME_RESIDENCE_MS - _budget.max_age_ms))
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
	for queue in [_queue, _separate_queue, _collect, _separate_collect]:
		for index in range(queue.size() - 1, -1, -1):
			if deadline_usec > 0 and _work.now_usec() >= deadline_usec: return
			var entry: QueueEntry = queue[index]
			var remaining := _entry_remaining_ms(entry, now)
			if (entry.owner_bound and entry.playtime_owner != owner) or remaining <= 0:
				_selection_revision += 1
				_drop_entry(queue.pop_at(index), "expired_events")
			else: next_expiry = mini(next_expiry, now + remaining)
	_next_prune_ms = next_expiry

func _playtime_owner() -> String:
	if not is_instance_valid(_client) or not _client.telemetry_identity_generation.is_valid():
		return ""
	return str(_client.telemetry_identity_generation.call())


func _has_performance_incidents(event: Dictionary) -> bool:
	var incidents := _payload_dictionary(_payload_dictionary(event.get("payload")).get("performance_incidents"))
	var records: Variant = incidents.get("records")
	return records is Array and not records.is_empty()


func _session_replacement(size: int, allow_periodic := true) -> QueueReplacement:
	var replacement := QueueReplacement.new()
	if _budget.pending_events + _legacy_queue.size() < max_queue_events \
			and _budget.pending_bytes + size <= _budget.configured_queue_bytes:
		return replacement
	# Exhaust expendable detail before non-session effective playtime spans,
	# and those before periodic intervals. Never replace live leases, health,
	# incidents or the original session FIFO.
	var span_fallback: Array[QueueEntry] = []
	var periodic_fallback: Array[QueueEntry] = []
	for queue in [_queue, _separate_queue, _collect, _separate_collect]:
		for entry: QueueEntry in queue:
			if _budget.pending_events - replacement.entries.size() + _legacy_queue.size() < max_queue_events \
					and _budget.pending_bytes - replacement.bytes + size <= _budget.configured_queue_bytes:
				return replacement
			if allow_periodic and entry.periodic:
				periodic_fallback.append(entry)
				continue
			if _is_session_entry(entry) or entry.health_event or _has_performance_incidents(entry.event):
				continue
			if entry.playtime_evidence:
				span_fallback.append(entry)
				continue
			replacement.entries.append(entry)
			replacement.bytes += entry.size
	for pool: Array[QueueEntry] in [span_fallback, periodic_fallback]:
		for entry: QueueEntry in pool:
			if _budget.pending_events - replacement.entries.size() + _legacy_queue.size() < max_queue_events \
					and _budget.pending_bytes - replacement.bytes + size <= _budget.configured_queue_bytes:
				return replacement
			replacement.entries.append(entry)
			replacement.bytes += entry.size
	return replacement


func _commit_session_replacement(replacement: QueueReplacement) -> void:
	if not replacement.entries.is_empty(): _selection_revision += 1
	for entry: QueueEntry in replacement.entries:
		_queue.erase(entry)
		_separate_queue.erase(entry)
		_collect.erase(entry)
		_separate_collect.erase(entry)
		if _is_effective_span(entry.event): _effective_diagnostics.evicted += 1
		_budget.counters.overflow_events += 1
		_stat_dropped += 1


func _payload_dictionary(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


# SessionMetrics stays optional. A request captures precisely the registration
# that was live at notification, even if a listener starts another session.
func _bind_exit_metrics(metrics: Node) -> void:
	_exit_metrics = weakref(metrics)


func _prepare_exit_snapshot() -> void:
	if _closed or _early_final != null or _exit_metrics == null: return
	var metrics: Node = _exit_metrics.get_ref()
	if is_instance_valid(metrics): metrics.call("_prepare_exit_snapshot", self)


func _confirm_exit_snapshot() -> void:
	if _early_final == null or _early_final.metrics != _exit_metrics: return
	var metrics: Node = _early_final.metrics.get_ref()
	if is_instance_valid(metrics): metrics.call("finish")


func _cancel_exit_snapshot() -> void:
	var ticket := _early_final
	if ticket == null: return
	_early_final = null
	ticket.cancelled = true
	var monitor: Node = ticket.monitor.get_ref()
	if is_instance_valid(monitor):
		var same_owner := ticket.metrics == _exit_metrics and _ticket_owner_current(ticket)
		monitor.call("_cancel_exit_snapshot", ticket.job.summary, self, same_owner)


# Only the lifecycle's post-game cleanup grants permission to publish. A
# completed report can join the very first flush without an extra frame.
func _release_exit_snapshot() -> void:
	_early_final = null
	_reap_ready_final()


func _snapshot_in_progress() -> bool:
	return _snapshot_ticket != null or _early_final != null or _has_pending_final_snapshot()


func _final_snapshot_open() -> bool:
	var now := Time.get_ticks_msec()
	return not _closed and (_final_snapshot_deadline_ms < 0 or now < _final_snapshot_deadline_ms) \
			and (_exit_delivery == null or now < _exit_delivery.deadline_ms) and not _direct_background_exit_expired(now)


func _has_pending_final_snapshot() -> bool:
	return not _final_snapshots.is_empty() and _final_snapshots[0] != _early_final and _final_snapshot_open()


func _can_prepare_snapshot(final := false) -> bool:
	return _background_enabled and (final or _count_limited(_SNAPSHOT_EVENT)) \
			and get_script() == PlatformTelemetry and not _closed and Engine.get_main_loop() is SceneTree \
			and is_event_name_allowed(_SNAPSHOT_EVENT) and (_routes_separately(_SNAPSHOT_EVENT) or _supports_batch_provider())


# Dynamic providers can change accounts without a set_context() call. The
# service owns these labels, and never hands the provider dictionary to a job.
static func _snapshot_attribution(context: Dictionary) -> Dictionary:
	var result := {}
	for key: String in ["session_id", "game_session_id", "player_id", "game_id", "release_id", "channel", "environment", "region", "mode"]:
		var value: Variant = context.get(key)
		if value is String or value is StringName: result[key] = str(value)
	return result


func _start_monitoring_snapshot(monitor: Node, raw: Dictionary, summary: RefCounted, final := false,
		commit := Callable(), early := false) -> bool:
	_work.time_remaining()
	if (not final and _snapshot_ticket != null) or not _can_prepare_snapshot(final) or not _work.has_ordinary_slot() \
			or (final and (not _final_snapshot_open() or _final_snapshots.size() >= max_queue_events)):
		if final: _stat_dropped += 1
		else: monitor.call("_finish_snapshot", summary, true, false, {})
		return false
	_work.finish_staged()
	var ticket := _SnapshotTicket.new()
	if final:
		ticket.job.final = true
		ticket.commit_warmups = commit
		ticket.exit_owner = _exit_delivery
		if early:
			ticket.metrics = _exit_metrics
			ticket.monitor = weakref(monitor)
	else:
		_snapshot_ticket = ticket
		ticket.monitor = weakref(monitor)
	ticket.job.summary = summary
	ticket.separate = _routes_separately(_SNAPSHOT_EVENT)
	ticket.provider_generation = _separate_provider_generation if ticket.separate else _provider_generation
	ticket.destination = _http_destination(_separate_provider if ticket.separate else _provider)
	# The first observation after a channel change belongs to the new
	# route. A later change during capture or preparation still retires it.
	_refresh_launch_channel()
	_update_entry_context_subject()
	ticket.generation = _entry_observation_generation()
	ticket.revision = _context_revision
	ticket.owner = _playtime_owner()
	var context := _current_context()
	ticket.attribution = _snapshot_attribution(context)
	var job := ticket.job
	job.event = _event_envelope(raw, _SNAPSHOT_EVENT, context, {}, null, true, null)
	ticket.entry_generation = _entry_context_generation
	if not job.event.is_empty() and not _closed and (final or not _host_exiting):
		job.codec = _snapshot_codec(ticket.separate)
		job.delivery = _monitoring_delivery_snapshot()
		job.work.byte_limit = _work.payload_bytes
		job.work.remaining = _budget.payload_visit_limit
		var work := job.run_final.bind(_reap_ready_final) if final else job.run
		ticket.task = WorkerThreadPool.add_task(work, false, "GameWave final snapshot" if final else "GameWave monitoring snapshot")
	if ticket.task < 0:
		# Pool shutdown never moves work to the game thread.
		if final:
			_stat_dropped += 1
		else:
			_snapshot_ticket = null
			monitor.call("_finish_snapshot", summary, not job.event.is_empty() and not _closed, false, {})
		return false
	var tree := Engine.get_main_loop() as SceneTree
	if final:
		if early: _early_final = ticket
		_final_snapshots.append(ticket)
		if _final_snapshots.size() == 1 and not tree.process_frame.is_connected(_poll_final_snapshots):
			tree.process_frame.connect(_poll_final_snapshots.bind(self), CONNECT_ONE_SHOT)
	else:
		_snapshot_task = ticket.task
		tree.process_frame.connect(_poll_snapshot.bind(self), CONNECT_ONE_SHOT)
	return true


func _snapshot_owner_current(summary: RefCounted) -> bool:
	var ticket := _snapshot_ticket
	return ticket != null and ticket.job.summary == summary and _ticket_owner_current(ticket)


func _ticket_owner_current(ticket: _SnapshotTicket) -> bool:
	if _closed: return false
	_refresh_launch_channel()
	_update_entry_context_subject()
	var attribution := _snapshot_attribution(_current_context())
	var owner := _playtime_owner()
	# Lifecycle cleanup may clear only the connection labels once. Never
	# relabel the frozen envelope with a successor's account or session.
	var cleared := ticket.job.final and _context_revision == ticket.revision + 1 and _snapshot_clear_revision == _context_revision
	return ticket.owner == owner and (ticket.revision == _context_revision or cleared) \
			and TimerPreparation.same_attribution(ticket.attribution, attribution, false, cleared) \
			and ticket.generation == _entry_observation_generation() and ticket.entry_generation == _entry_context_generation


# Reap in capture order. The service owns terminal receipts even after the
# scene and SessionMetrics have gone. No game object is read by the worker.
func _reap_ready_final() -> void:
	if _final_snapshots.is_empty(): return
	var ticket := _final_snapshots[0]
	if ticket == _early_final or not WorkerThreadPool.is_task_completed(ticket.task): return
	_final_snapshots.pop_front()
	WorkerThreadPool.wait_for_task_completion(ticket.task)
	if not ticket.cancelled: _publish_snapshot(ticket)


func _poll_final_snapshots(_keep_alive: RefCounted) -> void:
	_reap_ready_final()
	if not _final_snapshots.is_empty():
		var tree := Engine.get_main_loop() as SceneTree
		if not tree.process_frame.is_connected(_poll_final_snapshots):
			tree.process_frame.connect(_poll_final_snapshots.bind(self), CONNECT_ONE_SHOT)


func _poll_snapshot(_keep_alive: RefCounted) -> void:
	if not WorkerThreadPool.is_task_completed(_snapshot_task):
		(Engine.get_main_loop() as SceneTree).process_frame.connect(_poll_snapshot.bind(self), CONNECT_ONE_SHOT)
		return
	WorkerThreadPool.wait_for_task_completion(_snapshot_task)
	_snapshot_task = -1
	_publish_snapshot(_snapshot_ticket)


func _publish_snapshot(ticket: _SnapshotTicket) -> void:
	var started := _work.now_usec()
	_work.time_remaining()
	var job := ticket.job
	_stats.snapshot_worker_thread_id = job.thread_id
	if not _closed and not _host_exiting: _prune_for_work(Time.get_ticks_msec(), 0)
	# Pruning can consult the current user. Validate after those callbacks,
	# immediately before the queue takes ownership.
	var current := _ticket_owner_current(ticket)
	var monitor: Object
	if job.final:
		current = current and (ticket.exit_owner == null or ticket.exit_owner == _exit_delivery)
	else:
		monitor = ticket.monitor.get_ref()
		current = current and is_instance_valid(monitor) and monitor.call("_snapshot_current", job.summary, self)
		_snapshot_ticket = null
	var admitted := current and _admit_snapshot(ticket)
	if not admitted: _stat_dropped += 1
	if job.final:
		if admitted:
			_stats.background_final_snapshots += 1
			var records: Variant = job.event.payload.get("shader_warmup")
			if records is Array and ticket.commit_warmups.is_valid(): ticket.commit_warmups.call(records.size())
	elif is_instance_valid(monitor):
		monitor.call("_finish_snapshot", job.summary, current, admitted, job.event.payload)
	_work.charge(_work.now_usec() - started)
	if admitted:
		_schedule_drain()
		_schedule_separate_drain()


func _admit_snapshot(ticket: _SnapshotTicket) -> bool:
	var job := ticket.job
	var separate := ticket.separate
	if job.final:
		if not _final_snapshot_open(): return false
	elif _host_exiting or _exit_delivery != null: return false
	if _closed or not is_event_name_allowed(_SNAPSHOT_EVENT) \
			or separate != _routes_separately(_SNAPSHOT_EVENT) or _has_retired_entry_context(job.event) \
			or ticket.provider_generation != (_separate_provider_generation if separate else _provider_generation) \
			or ticket.destination != _http_destination(_separate_provider if separate else _provider) \
			or job.codec.mobile_log != _uses_mobile_log(separate) or job.codec.runtime_metadata != _uses_runtime_versions(separate):
		return false
	if job.work.truncated or job.work.size_exhausted: _budget.counters.sanitization_truncated_events += 1
	if job.compacted: _budget.counters.compacted_snapshots += 1
	if not job.fits or job.size + EnvelopeCodec.BATCH_ENVELOPE_BYTES > _budget.max_batch_bytes:
		_budget.counters.oversize_events += 1
		return false
	var now := Time.get_ticks_msec()
	if now - int(job.event.monotonic_ms) >= _budget.max_age_ms:
		_budget.counters.expired_events += 1
		return false
	if _budget.pending_events + _legacy_queue.size() >= max_queue_events:
		_budget.counters.overflow_events += 1
		return false
	if not _budget.admit(job.size): return false
	var queued := QueueEntry.new(job.event, job.size, now, job.encoded, job.codec.mobile_log, job.codec.runtime_metadata)
	queued.background_snapshot = true
	queued.final_body = job.final_body
	queued.owner_bound = true
	queued.playtime_owner = ticket.owner
	queued.captured_subject = ticket.attribution.get("player_id", "")
	queued.channel_generation = ticket.generation.y
	queued.entry_context_generation = ticket.entry_generation
	queued.admitted_pause_ms = _budget.paused_ms(now)
	queued.admitted_playtime_suspend_ms = _budget.playtime_suspended_ms(now)
	_mark_snapshot_admission(queued)
	_wake_new_ordinary(queued, separate, now)
	_route_queue(separate).append(queued)
	_budget.monitor_admitted(now)
	_stats.enqueued += 1
	_stats.background_snapshots += 1
	return true


func _snapshot_codec(separate: bool, deadline := 0) -> SnapshotCodec:
	return SnapshotCodec.new(_budget.max_batch_bytes, _uses_mobile_log(separate), _uses_runtime_versions(separate), deadline)


func _compact_snapshot(event: Dictionary) -> void:
	if _admission_expired(): return
	_snapshot_codec(_routes_separately(event.event_name), _admission_deadline_usec).compact(event, _monitoring_delivery_snapshot())
	_budget.counters.compacted_snapshots += 1


func _snapshot_fits(event: Dictionary) -> bool:
	return _snapshot_codec(_routes_separately(event.event_name))._snapshot_fits(event)


func _encoded_event_fits(event: Dictionary, size: int) -> bool:
	return SnapshotCodec.fits(event, size, _budget.max_batch_bytes)


func _begin_gameplay_pressure() -> void:
	if _closed: return
	_budget.begin_gameplay(Time.get_ticks_msec())
	# A new gameplay owner may inherit an existing error backlog. Retire only
	# queued bulk errors, never a live lease, custom event or incident report.
	for queue in [_collect, _queue, _separate_collect, _separate_queue]:
		for index in range(queue.size() - 1, -1, -1):
			if _budget.pending_bytes <= maxi(0, _budget.configured_queue_bytes * 3 / 4 - HEALTH_QUEUE_RESERVE_BYTES) and _budget.pending_events + _legacy_queue.size() < max_queue_events: break
			if queue[index].event.event_name == "gamewave.client_error":
				_selection_revision += 1
				_drop_entry(queue.pop_at(index), "overflow_events")

func _resume_gameplay_waits() -> void:
	if _gameplay_waits.is_empty() or _closed or _host_exiting: return
	var now := Time.get_ticks_msec()
	if _budget.gameplay_paused(now) or _budget.congested(now) or _budget.defer_diagnostics(now): return
	for separate: bool in _gameplay_waits.keys():
		_invalidate_drain(separate)
		_set_next_drain(separate, 0)
	_schedule_drain()
	_schedule_separate_drain()

func _observe_gameplay_pressure(rtt_ms: float, loss: float, buffered: int) -> void:
	if _closed: return
	_budget.observe_pressure(Time.get_ticks_msec(), rtt_ms, loss, buffered)
	_resume_gameplay_waits()

func _observe_gameplay_uplink(rtt_ms: float, loss: float, buffered: int,
		outbound_bytes_per_second: float, backlog_ticks: int, probe_timeout: float) -> void:
	if _closed: return
	_budget.observe_pressure(Time.get_ticks_msec(), rtt_ms, loss, buffered,
		outbound_bytes_per_second, backlog_ticks, probe_timeout)
	_resume_gameplay_waits()

func _retire_gameplay_pressure() -> void:
	_budget.retire_pressure(Time.get_ticks_msec())
	_resume_gameplay_waits()

func _monitoring_report_allowed(final_worker := false) -> bool:
	var full := _budget.pending_events + _legacy_queue.size() >= max_queue_events
	var remaining := _work.health_remaining()
	var can_collect := _work.has_ordinary_slot() if final_worker or _count_limited(_SNAPSHOT_EVENT) else remaining >= 1000
	if final_worker and (not _final_snapshot_open() or _final_snapshots.size() >= max_queue_events): can_collect = false
	var allowed := not _closed and not full and can_collect and _budget.report_allowed(Time.get_ticks_msec(), final_worker)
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
	# Success headers alone do not settle a POST. Only locally observed
	# transfer/decoding failures qualify here, never a wire business refusal.
	if status_code >= 200 and status_code < 300:
		return _exit_delivery == null and (result.error._transport_result >= 0 or result.error._failure_stage == "http_response_decode")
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
	if _encoding != null and not _startup_pending: return
	if _closed or _separate_scheduled or _separate_draining or _budget.busy or not _supports_separate_batch_provider() or (_separate_queue.is_empty() and _separate_collect.is_empty()):
		return
	_arm_drain(true, _route_wake_ms(true, Time.get_ticks_msec(), true))


func _on_separate_retry_timer() -> void:
	_separate_scheduled = false
	_schedule_separate_drain()


func _drain_separate_deferred() -> void:
	_separate_scheduled = false
	if _closed or _separate_draining or (_separate_queue.is_empty() and _separate_collect.is_empty()) or not _supports_separate_batch_provider():
		return
	var result: SdkDataResult = await _drain_batch(true)
	if not _separate_queue.is_empty() or not _separate_collect.is_empty():
		if not _arm_pending_retry(true, result): _schedule_separate_drain()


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
	if value == _SNAPSHOT_EVENT: return true
	var name: String = value if value is String else str(value)
	return name.length() >= _SNAPSHOT_EVENT.length() and name.length() <= 256 and name.strip_edges() == _SNAPSHOT_EVENT


static func _is_terminal_sync_timeout(event: Dictionary) -> bool:
	if event.get("event_name", "") != "gamewave.sync_health": return false
	var payload: Variant = event.get("payload")
	return payload is Dictionary and payload.get("event_type") == "sync_lifecycle_timeout"


func _on_event(event: Dictionary) -> void:
	if _closed: return
	var name: Variant = event.get("type", "")
	if (_work.health_remaining() if _is_health_event_name(name) else _work.remaining()) == 0:
		if not _count_limited_admission_enabled or not _work.has_ordinary_slot(): return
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


# A synchronous host callback can submit other events. Only this call's
# refusal can authorize retrying its observation.
func _refuse_admission_cpu(receipt: AdmissionReceipt) -> void:
	_cpu_preparation_rejected_events += 1
	if receipt != null:
		receipt._retryable_admission = true
		receipt._cpu_refusal = true


# A tiny scalar map can be sanitized as one cooperative operation. Bound
# its entire input before changing the clock granularity. Never resume an
# interrupted traversal, reuse caller data or skip redaction and byte checks.
static func _small_scalar_map(source: Dictionary) -> bool:
	if source.size() > MAX_SCALAR_FIELDS: return false
	var remaining := MAX_SCALAR_CHARS
	for key in source:
		if not key is String or key.length() > 128: return false
		remaining -= key.length()
		var value: Variant = source[key]
		if value is String: remaining -= value.length()
		elif value != null and not (value is bool or value is int): return false
		if remaining < 0: return false
	return true


static func _ordered_snapshot(source: Dictionary, work: SanitizeBudget) -> Dictionary:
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
	for key: String in ["delivery_credit", "presentation", "sync_clock", "link_health", "reporting", "telemetry_delivery", "shader_warmup", "performance_incidents", "connections"]:
		if source.has(key): ordered[key] = source[key]
	for key in source:
		if not ordered.has(key): ordered[key] = source[key]
	return ordered


func _normalize_event(raw: Dictionary, captured_scope: ClientErrorCapture.Scope = null,
		receipt: AdmissionReceipt = null, timer: TimerPreparation = null) -> Dictionary:
	if _admission_expired():
		_refuse_admission_cpu(receipt)
		return {}
	if raw.has("event_id") and not (raw.event_id is String or raw.event_id is StringName): return {}
	for key: String in OPTIONAL_NUMBER_FIELDS:
		if not raw.has(key): continue
		var number: Variant = raw[key]
		if not (number is int or number is float): return {}
		if number is float and (not is_finite(number) or absf(number) > 9007199254740991.0): return {}
	var context := timer.context if timer != null and timer.captured else (
			_current_context() if captured_scope == null else captured_scope.to_context())
	# A later preparation step or capacity check can also defer this event.
	# Preserve the first funded dynamic read before either can happen.
	if timer != null and timer.dynamic_context and not timer.captured: timer.capture(context)
	if timer != null and _admission_expired():
		if not timer.dynamic_context and not timer.captured: timer.capture(context)
		_refuse_admission_cpu(receipt)
		return {}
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
		source = _ordered_snapshot(source, work)
	var small := receipt != null and receipt._allow_small_snapshot and _entry_context == null \
			and _runtime_app.is_empty() and not context.has("entry_context") and _small_scalar_map(source)
	if small: work.deadline_usec = 0
	work.measure_nested = receipt != null and receipt._measure_nested
	var payload: Variant = _sanitize_payload(source, 0, work)
	if receipt != null and not work.truncated and not work.exhausted and payload is Dictionary:
		if _background_enabled and work.flat:
			receipt._flat_worker_payload = true
			receipt._measured_payload_bytes = work.json_bytes - (0 if payload.is_empty() else 1)
		elif work.measure_nested:
			receipt._measured_payload_bytes = work.json_bytes - work.trailing_separators
	if work.exhausted and not (event_name == "gamewave.monitoring_snapshot" and work.size_exhausted):
		_refuse_admission_cpu(receipt)
		return {}
	if work.size_exhausted: work.truncated = true
	if work.truncated: _budget.counters.sanitization_truncated_events += 1
	if not small and _admission_expired():
		_refuse_admission_cpu(receipt)
		return {}
	return _event_envelope(raw, event_name, context, payload, captured_scope, small, receipt)


func _event_envelope(raw: Dictionary, event_name: String, context: Dictionary, payload: Variant,
		captured_scope: ClientErrorCapture.Scope, small: bool, receipt: AdmissionReceipt) -> Dictionary:
	# Resolve optional identity fields once before allocating the envelope. The
	# caller checks the cutoff again before encoding any completed snapshot.
	var sources: Array = [raw, raw.get("tags"), context]
	var game_id := _first_string(sources, "game_id")
	var release_id := _first_string(sources, "release_id")
	var session_id := _first_string(sources, "session_id")
	if session_id.is_empty(): session_id = _first_string(sources, "game_session_id")
	if not small and _admission_expired():
		_refuse_admission_cpu(receipt)
		return {}
	var event_id := str(raw.get("event_id", _next_event_id()))
	# These metadata helpers already return strings. Check their limits before
	# envelope allocation, without a temporary field-name array or reconversion.
	if event_id.length() > 4096 or game_id.length() > 4096 or release_id.length() > 4096 or session_id.length() > 4096:
		return {}
	var tags := _merge_tags(raw, context, event_name == _SNAPSHOT_EVENT)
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
	_refresh_launch_channel()
	_update_entry_context_subject()
	var entry_snapshot: EntryContextSnapshot.Snapshot = _entry_context
	if entry_snapshot != null or not _runtime_app.is_empty():
		var subject := str(_current_context().get("player_id", ""))
		var provenance_ok := true
		if captured_scope != null and captured_scope.provenance_tracked:
			provenance_ok = captured_scope.channel_generation == _channel_generation \
				and captured_scope.entry_context_generation == _entry_context_generation
			if captured_scope.account_bound:
				subject = captured_scope.entry_subject
		if provenance_ok and subject == _entry_context_subject \
				and (_entry_context_game.is_empty() or event.game_id == _entry_context_game) \
				and (_entry_context_release.is_empty() or event.release_id == _entry_context_release):
			if entry_snapshot != null: event["entry_context"] = entry_snapshot.to_wire()
			var tracked_client_error := event_name == ClientErrorCapture.EVENT \
				and captured_scope != null and captured_scope.provenance_tracked
			if not _runtime_app.is_empty() and (event_name in SESSION_EVENT_NAMES or tracked_client_error):
				event["app_context"] = _runtime_app.duplicate()
	return event


func _admission_expired() -> bool:
	return _admission_deadline_usec > 0 and _work.now_usec() >= _admission_deadline_usec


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


func _merge_tags(raw: Dictionary, context: Dictionary, snapshot := false) -> Dictionary:
	var result := {}
	var raw_tags: Variant = raw.get("tags")
	# Resolve the four connection labels before either 16-tag budget. A null
	# masks the inherited value and is omitted by the scalar-only sanitizer.
	if snapshot and raw_tags is Dictionary:
		for key in ["game_id", "session_id", "world_shard_id", "runtime_id"]:
			if raw_tags.has(key): result[key] = raw_tags[key]
	# Context tags are the session-wide baseline (build id, tenant, ...); per-event
	# tags are merged on top so a caller can override a single event.
	var context_tags: Variant = context.get("tags")
	if context_tags is Dictionary:
		var visited := 0
		for key in context_tags:
			if visited >= 16: break
			visited += 1
			if not (key is String or key is StringName): continue
			if not snapshot or not result.has(key): result[str(key)] = context_tags[key]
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
	# Caller tags can fill all 16 slots before the host label is merged.
	# Both normal events and frozen error scopes need these labels first.
	if values.has("client_instance_id"):
		var observer: Variant = values["client_instance_id"]
		if observer is String or observer is StringName or observer is int or observer is float or observer is bool:
			result["client_instance_id"] = str(observer).substr(0, MAX_STRING_LENGTH)
	var environment: Variant = values.get("environment")
	if environment is String or environment is StringName:
		var label := str(environment).substr(0, MAX_STRING_LENGTH)
		if not label.strip_edges().is_empty(): result["environment"] = label
	var visited := 0
	for key in values:
		visited += 1
		if visited > 64: break
		if result.size() >= 16:
			break
		var name := str(key).substr(0, 64)
		if name == "client_instance_id" or (name == "environment" and result.has(name)):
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
	var info := _key_facts(key)
	if not _closed and key.length() <= 128 and _key_info.size() < MAX_CACHED_KEYS:
		_key_info[key] = info
	return info


static func _key_facts(key: String) -> KeyInfo:
	var sensitive := _is_sensitive_key(key)
	return KeyInfo.new(sensitive, 0 if sensitive else EnvelopeCodec.value_bytes(key))


static func _is_sensitive_key(key: String) -> bool:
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


func _record_event(event_name: String, properties: Dictionary, available: int, by_count := false) -> Dictionary:
	if (available == 0 and not by_count) or event_name.length() > 256:
		_cpu_preparation_rejected_events += 1
		return {}
	var started := _work.now_usec()
	var work := SanitizeBudget.new()
	work.deadline_usec = 0 if by_count else started + available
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
	if depth > MAX_PAYLOAD_DEPTH or work.remaining <= 0 or work.json_bytes > work.byte_limit or _work.now_usec() >= work.deadline_usec:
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
