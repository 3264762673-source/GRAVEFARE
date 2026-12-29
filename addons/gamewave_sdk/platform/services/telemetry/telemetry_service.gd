class_name PlatformTelemetry
extends RefCounted

const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const Requests := preload("res://addons/gamewave_sdk/platform/services/common/provider_requests.gd")
const ClientErrorCapture := preload("res://addons/gamewave_sdk/platform/diagnostics/client_error_capture.gd")
const ClientErrorReporter := preload("res://addons/gamewave_sdk/platform/diagnostics/client_error_reporter.gd")
const EnvelopeCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/telemetry_envelope_codec.gd")
const BizEvents := preload("client_biz_events.gd")
const EventEncoder := preload("event_encoder.gd")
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
	# Only the normalization path needs these, and sets both before each use.
	var _flat_payload_bytes: int
	var _allow_small_snapshot: bool
	# Exact number of shader_warmup records admitted inside a monitoring_snapshot
	# event (-1 when the submission did not admit a monitoring_snapshot).
	var _admitted_shader_warmup_count := -1
	func _init(queued: int) -> void:
		# Native bulk assignment copies scalar counts into this result's map.
		# No result or caller-mutable payload is shared between submissions.
		data.assign(COUNTS)
		data["queued"] = queued

# Only negotiated shutdown creates this tracker. An empty queue or an
# aggregate count cannot prove that a particular tail survived filtering.
class ExitDelivery extends RefCounted:
	var pending: Dictionary[String, bool] = {}
	var stopped := false
	var startup_full_frame := -1
	var waiting_bytes := 0
	var deadline_ms: int

	func _init(deadline: int) -> void:
		deadline_ms = deadline

	func expired() -> bool:
		return Time.get_ticks_msec() >= deadline_ms

	func expect(event: Dictionary) -> void:
		pending[event.event_id] = true
		if event.event_name == "gamewave.client_lifecycle" and event.payload.action == "stopped":
			stopped = true

	func confirm(entries: Array[QueueEntry], counts: Dictionary) -> void:
		# A partial batch receipt cannot identify which IDs were accepted.
		if counts.get("rejected", 0) != 0:
			return
		for entry in entries:
			pending.erase(entry.event.event_id)

	func drained() -> bool:
		return stopped and pending.is_empty()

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
const MAX_EVENT_PAYLOAD_BYTES := 32768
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
## A single SDK-owned failure after the playable draw.
const GAMEPLAY_ERROR := "common_app_gameplay_error"
const _RUNTIME_EVENTS := [START_RESULT, GAMEPLAY_ERROR]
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

## Internal continuation for one SDK timer or mobile startup observation. Never
## retain arbitrary provider dictionaries, credentials or nested payloads.
class TimerPreparation extends RefCounted:
	var context: Dictionary
	var captured := false
	var dynamic_context: bool
	var startup := false
	var waiting_bytes := 0
	var revision: int
	var entry_generation: int

	# A timer may wait behind another observation without a first read.
	func _init(telemetry: PlatformTelemetry, mobile_startup := false) -> void:
		startup = mobile_startup
		dynamic_context = telemetry._context_provider.is_valid()
		revision = telemetry._startup_context_revision if startup else telemetry._context_revision
		entry_generation = telemetry._entry_context_generation

	func current(telemetry: PlatformTelemetry) -> bool:
		var current_revision := telemetry._startup_context_revision if startup else telemetry._context_revision
		return revision == current_revision and entry_generation == telemetry._entry_context_generation \
			and (not dynamic_context or telemetry._context_provider.is_valid())

	# Closing publishes lifecycle metadata even when there is no new
	# connection. Compare the timer's attribution only on a context write.
	static func same_attribution(previous: Dictionary, next: Dictionary, startup_observation := false) -> bool:
		for key: String in ["session_id", "game_session_id", "player_id", "game_id", "release_id", "channel",
				"environment", "region", "mode", "tags", "entry_context", "app_context"]:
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
	var encode_on_main := false
	var encoded_bytes: int
	var mobile_log: bool
	var runtime_metadata: bool
	var session_event: bool
	var periodic: bool
	var exit_critical: bool
	var health_event: bool
	var playtime_evidence: bool
	var startup_event: bool
	var early_startup: bool
	var incidents_checked: bool
	var has_incidents: bool
	var size: int
	var admitted_ms: int
	var attempts: int
	var admitted_pause_ms: int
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

## Internal immutable replacement plan; inspection never removes queued reports.
class QueueReplacement extends RefCounted:
	var entries: Array[QueueEntry] = []
	var bytes: int
	var stale: bool
	var eviction: bool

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
			if depth > 0: flat = false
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
			# Truncated or normalized keys can collide. Fall back to the
			# canonical encoder when traversal and emitted fields differ.
			if result.size() != count: flat = false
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
# Keep each selected prefix stable across multiple worker segments.
var _sealed := [false, false]
var _encoded_off_thread := 0
var _encoder_fallbacks := 0

## Internal main-thread references. The worker only receives the immutable events.
class EncodingJob extends RefCounted:
	var entries: Array[QueueEntry] = []
	var separate: bool
	var generation: int
	var destination: String
	var frame := Engine.get_process_frames()
	var parts := PackedStringArray()
	var cursor := 0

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
# One host exit may flush before and after a deferred admission. A terminal
# route rejection applies across both calls, unlike a rejected single body.
var _exit_route_failures: Dictionary[bool, SdkDataResult] = {}
var _primary_blocked_ms := 0
var _separate_blocked_ms := 0
var _primary_waiting_for_credit := false
var _separate_waiting_for_credit := false
var _gameplay_waits: Dictionary[bool, bool] = {}
var _context: Dictionary = {}
var _context_provider: Callable
var _context_revision := 0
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
var _stats := {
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
	var policy_changed := _budget.configure(options, Time.get_ticks_msec())
	if options.get("deferred_admission_enabled") is bool and not _closed:
		_deferred_admission_enabled = options.deferred_admission_enabled
	if options.get("background_upload_enabled") is bool and not _closed:
		_background_upload_enabled = options.background_upload_enabled and OS.has_feature("threads") and not OS.has_feature("web")
	if options.get("background_encoding_enabled") is bool and not _closed:
		_background_enabled = options.background_encoding_enabled and OS.has_feature("threads")
		if not _background_enabled:
			if _encoding != null: _stop_encoder()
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
	if policy_changed and not _closed:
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
	if not TimerPreparation.same_attribution(_context, context):
		_context_revision += 1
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


func emit(event_name: String, properties: Dictionary = {}) -> SdkDataResult:
	if _closed:
		return Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409)
	# Count once before notifying observers, which may synchronously emit again.
	var health := _is_health_event_name(event_name)
	var available := _work.health_remaining() if health else _work.remaining()
	var forecast_capture := false
	if available == 0 and not health and _deferred_admission_enabled and not _host_exiting \
			and _budget.pending_events + _legacy_queue.size() < max_queue_events \
			and event_name.length() <= 256 and properties.size() <= MAX_CAPTURE_FIELDS \
			and event_name.strip_edges() not in PRIORITY_EVENT_NAMES \
			and _supports_batch_provider():
		available = _work.take_capture_time()
		forecast_capture = available > 0
	var event := _record_event(event_name, properties, available)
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
func _can_capture_forecast(event: Dictionary, frame: int) -> bool:
	if not _deferred_admission_enabled or _host_exiting or not _work.can_capture(frame): return false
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
	var started := Time.get_ticks_usec()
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
		var late := Time.get_ticks_usec() - started >= _work.preparation_limit(available)
		if forecast or late or available < _work.MIN_CAPTURE_USEC:
			_deferred_admissions += 1
			_deferred_frame[int(header.separate)] = frame
		if forecast or late: _invalidate_burst()
		else:
			header.frame = frame
			header.busy = false
		if header.separate: _schedule_separate_drain()
		else: _schedule_drain()
	var elapsed := Time.get_ticks_usec() - started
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
	entry.admitted_pause_ms = _budget.paused_ms(now)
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


# Only the SDK's low-frequency timer and exit boundary use session delivery.
# Input history and other potentially bursty boundaries remain ordinary.
static func _is_periodic_interval(event: Dictionary) -> bool:
	if event.get("event_name") != EFFECTIVE_EVENT: return false
	var payload: Variant = event.get("payload")
	return payload is Dictionary and payload.get("reason") is String and payload.reason == "interval"


static func _uses_session_delivery(event: Dictionary) -> bool:
	var name: Variant = event.get("event_name", "")
	if name == GAMEPLAY_ERROR: return false
	if name != EFFECTIVE_EVENT: return name in SESSION_EVENT_NAMES
	var payload: Variant = event.get("payload")
	return payload is Dictionary and payload.get("reason") is String and payload.reason in ["interval", "stopped"]


# A dynamic adapter can change its labels on the next call. Read only
# at observation time, using the same session allowance as admission.
func _capture_waiting_draw(preparation: TimerPreparation) -> void:
	if _work.remaining(true) <= 0: return
	var started := Time.get_ticks_usec()
	preparation.capture(_current_context())
	_work.finish(started, true)


func _submit(events: Variant, captured_scope: ClientErrorCapture.Scope = null,
		single_emit_counted := false, recovery: ObservationRoute = null, early_startup := false,
		defer_interval_overflow := false, forecast_capture := false, timer: TimerPreparation = null) -> SdkDataResult:
	var admission_started := Time.get_ticks_usec()
	if defer_interval_overflow: _deferred_interval_bytes = 0
	if _closed:
		return Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409)
	if not is_instance_valid(_provider) and not _supports_separate_batch_provider():
		var count: int = events.size() if events is Array else 1
		return Result.failure("TELEMETRY_UNSUPPORTED", "This multiplayer-service does not provide the client Telemetry endpoint", 501, {"events": count})
	_work.time_remaining()
	var spent_before := _work.used_usec()
	var single_health: bool = events is Dictionary and (_is_health_event_name(events.get("event_name", events.get("type", events.get("name", "")))) or _is_terminal_sync_timeout(events))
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
		if full or (_work.remaining() == 0 and not _can_capture_forecast(events, Engine.get_process_frames())):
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
		if not is_event_name_allowed(str(raw_name)) or (str(raw_name).strip_edges() == EFFECTIVE_EVENT and not _accepts_effective_playtime()):
			filtered += 1
			continue
		var name := str(raw_name).strip_edges()
		# Only the validated, bounded game API may admit the reserved name.
		var business := name == BizEvents.EVENT
		if business and (recovery == null or not recovery.business_valid.is_valid()):
			filtered += 1
			continue
		if name in _RUNTIME_EVENTS and (not _routes_separately(name) or not _supports_session_capability("client_runtime_events")):
			filtered += 1
			continue
		var session_event := _uses_session_delivery(event)
		var terminal_sync := _is_terminal_sync_timeout(event)
		var health_event: bool = _is_health_event_name(raw_name) or terminal_sync
		if not session_event and not health_event and _budget.pending_events + _legacy_queue.size() >= max_queue_events:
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
		var available_usec: int
		if single_emit_counted: available_usec = _work.time_remaining(reserve_cpu)
		elif reserve_cpu: available_usec = _work.remaining(true)
		elif health_event or periodic: available_usec = _work.health_remaining()
		else: available_usec = _work.remaining(false)
		if available_usec == 0 and retain_ready and _can_capture_forecast(event, Engine.get_process_frames()):
			available_usec = _work.take_capture_time()
			forecast_capture = available_usec > 0
		if available_usec == 0:
			_refuse_admission_cpu(result)
			rejected += 1
			continue
		var event_started := Time.get_ticks_usec()
		var preparation_usec := available_usec
		if not session_event and not health_event:
			preparation_usec = _work.preparation_limit(available_usec)
		_admission_deadline_usec = event_started + preparation_usec
		if captured_scope != null and _diagnostic_provenance_retired(captured_scope):
			_stat_dropped += 1
			rejected += 1
			continue
		result._flat_payload_bytes = -1
		result._allow_small_snapshot = retain_ready and _background_enabled \
				and preparation_usec >= _work.MIN_CAPTURE_USEC and event.size() <= 32
		var staging_revision := _staging_revision
		var static_source: bool = retain_ready and _background_enabled and not batch_input and not single_emit_counted and not _context_provider.is_valid() \
				and raw_name == name and _plain_input(event)
		var normalized := _normalize_event(event, captured_scope, result, timer)
		if single_emit_counted: _work.charge(Time.get_ticks_usec() - event_started, reserve_cpu)
		else: _work.finish(event_started, reserve_cpu)
		if normalized.is_empty():
			rejected += 1
			continue
		# The last normalization primitive may have crossed the cutoff.
		# Only an already sanitized, precisely measurable standard snapshot
		# may continue. Never start a full payload encoding on that path.
		var late_snapshot := _admission_expired()
		var measured_payload := result._flat_payload_bytes
		if late_snapshot and (not retain_ready or measured_payload < 0 or measured_payload > MAX_DEFERRED_BYTES \
				or normalized.has("entry_context") or normalized.has("app_context")):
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
		var bind_ordinary_owner := not session_event and not health_event and (_background_enabled or _budget.unbounded_batch_target_enabled or retain_ready)
		var effective_owner := owner
		if effective_owner.is_empty():
			if tracked_provenance and not captured_scope.playtime_owner.is_empty():
				effective_owner = captured_scope.playtime_owner
			elif not effective_play_session.is_empty() or (bind_ordinary_owner and not retain_ready):
				effective_owner = _playtime_owner()
		var effective_channel := captured_scope.channel_generation if tracked_provenance else (
			_channel_generation if (business or normalized.event_name in _RUNTIME_EVENTS or normalized.has("app_context") or not effective_play_session.is_empty()) else -1)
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
		var encoding_started := Time.get_ticks_usec()
		var mobile_log := _uses_mobile_log(routed_separately)
		var runtime_metadata := _uses_runtime_versions(routed_separately)
		# Only an isolated timer may start a worker turn. When other records
		# are waiting, leave the shared worker free for their batch. Exit
		# boundaries and bursty input history still encode synchronously.
		var timer_ready := timer != null and not early_startup and _budget.pending_events == 0 and _encoding == null
		var deferred := _background_enabled and measured_payload >= 0 and not mobile_log \
				and (timer_ready or (name not in SESSION_EVENT_NAMES and recovery == null)) \
				and not health_event and not _host_exiting \
				and not normalized.has("entry_context") and not normalized.has("app_context")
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
		if deferred and size > EventEncoder.MAX_BYTES:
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
		_work.charge(Time.get_ticks_usec() - encoding_started, reserve_cpu)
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
		if delay_dispatch and (not retain_ready or size > MAX_DEFERRED_BYTES):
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
		if normalized.event_name == "gamewave.monitoring_snapshot": replacement = _snapshot_replacement(normalized)
		elif _uses_session_delivery(normalized) or _is_terminal_sync_timeout(normalized):
			replacement = _session_replacement(size, not _is_periodic_interval(normalized))
		if replacement != null and replacement.stale:
			_budget.counters.coalesced_events += 1
			_stat_dropped += 1
			rejected += 1
			continue
		var replacement_count := replacement.entries.size() if replacement != null else 0
		var replacement_bytes := replacement.bytes if replacement != null else 0
		# Only bounded SDK continuations can wait for transient capacity.
		# No partial eviction, extra queue credit or loss per retry.
		var mobile_startup := early_startup and timer != null and timer.startup
		# A recovered launch can use the last slot ahead of a negotiated
		# tail. Keep that exact tail eligible for the existing exit FIFO.
		var mobile_tail: bool = _exit_delivery != null and _exit_delivery.pending.has(normalized.event_id) \
				and normalized.payload is Dictionary and normalized.payload.get("platform") in ["android", "ios"]
		if ((defer_interval_overflow and periodic) or ((mobile_startup or mobile_tail) and size <= _budget.configured_queue_bytes)) \
				and not batch_input and (_budget.pending_events - replacement_count + _legacy_queue.size() >= max_queue_events \
				or _budget.pending_bytes - replacement_bytes + size > _budget.configured_queue_bytes):
			if mobile_startup: timer.waiting_bytes = size
			elif mobile_tail: _exit_delivery.waiting_bytes = size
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
		if replacement != null: _commit_queue_replacement(replacement, false)
		if mobile_startup and _exit_delivery != null and _budget.pending_events + _legacy_queue.size() >= max_queue_events:
			_exit_delivery.startup_full_frame = Engine.get_process_frames()
		var queued := QueueEntry.new(normalized, size, now, encoded_json, mobile_log, runtime_metadata, deferred)
		if delay_dispatch:
			_deferred_admissions += 1
			_deferred_frame[int(routed_separately)] = Engine.get_process_frames()
		queued.recovery = recovery
		queued.playtime_owner = effective_owner
		queued.owner_bound = not effective_owner.is_empty() or bind_ordinary_owner
		queued.channel_generation = effective_channel
		queued.entry_context_generation = effective_entry_gen
		queued.captured_subject = effective_subject
		queued.play_session_id = effective_play_session
		queued.admitted_pause_ms = _budget.paused_ms(now)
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
	# Count rejected/dropped normalization too: overload must remain visible.
	_work.charge_scope(admission_started, spent_before)
	_admission_deadline_usec = 0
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
	var elapsed := Time.get_ticks_usec() - admission_started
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


func _accepts_effective_playtime() -> bool:
	if not _routes_separately(EFFECTIVE_EVENT) or not is_event_name_allowed(EFFECTIVE_EVENT): return false
	return _supports_session_capability("effective_playtime")


func _supports_session_capability(capability: String) -> bool:
	var generation := _separate_provider_generation
	var supported := false
	if _separate_provider.has_method("get_lifecycle_context"):
		var metadata: Variant = _separate_provider.get_lifecycle_context()
		supported = metadata is Dictionary and metadata.get(capability) == true
	elif _session_route_supported.is_valid():
		supported = _session_route_supported.call(_separate_provider, capability)
	if capability == "client_runtime_events":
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


func stats() -> Dictionary:
	var result := _stats.duplicate(true)
	result["dropped"] = _stat_dropped + _capacity_refused_events + _ordinary_cpu_refused_events
	result["queued"] = _queue.size() + _legacy_queue.size() + _separate_queue.size() + _collect.size() + _separate_collect.size()
	result["separate_queued"] = _separate_queue.size() + _separate_collect.size()
	result["encoded_off_thread"] = _encoded_off_thread
	result["encoder_fallbacks"] = _encoder_fallbacks
	result["worker_http_requests"] = _worker_http_requests
	result["deferred_admissions"] = _deferred_admissions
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
	_invalidate_burst()
	if is_instance_valid(_client_errors):
		_client_errors.stop()
		_client_errors.queue_free()
		_client_errors = null
	_closed = true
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
		if result == null or not result.ok or not _has_deferred_client_errors():
			break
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
	if _encoder != null:
		_encoder.close()
		_encoder = null
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.process_frame.is_connected(_poll_encoding):
		tree.process_frame.disconnect(_poll_encoding)


func _encoder_failed() -> void:
	_invalidate_burst()
	_encoder_fallbacks += 1
	_background_enabled = false
	_background_upload_enabled = false
	_stop_encoder()
	_publish_captures(true)


func _can_encode_async() -> bool:
	if not _background_enabled or _host_exiting or _flush_operation != null: return false
	return _worker_frame_ready()


func _worker_frame_ready() -> bool:
	if Engine.get_process_frames() <= _creation_frame: return false
	return _encoding_frame_ready.is_null() or (_encoding_frame_ready.is_valid() and _encoding_frame_ready.call() == true)


func _ensure_worker() -> bool:
	if _encoder != null: return true
	_encoder = EventEncoder.new()
	if _encoder.start(): return true
	_encoder_failed()
	return false


func _offer_upload(job: PlatformClient.Upload) -> bool:
	if _closed or _host_exiting or not _background_upload_enabled or not _worker_frame_ready(): return false
	if not _ensure_worker() or not _encoder.offer_http(job): return false
	_worker_http_requests += 1
	return true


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
		if not entry.encoded_json.is_empty() or entry.encode_on_main: continue
		if snapshots.size() >= EventEncoder.MAX_EVENTS or bytes + entry.size > EventEncoder.MAX_BYTES: break
		bytes += entry.size
		job.entries.append(entry)
		snapshots.append(EnvelopeCodec.standard_snapshot(entry.event, entry.runtime_metadata))
	if snapshots.is_empty() or not _ensure_worker(): return false
	if not _encoder.offer(snapshots):
		_encoder_failed()
		return false
	_encoding = job
	_sealed[int(separate)] = true
	tree.process_frame.connect(_poll_encoding, CONNECT_ONE_SHOT)
	return true


func _poll_encoding() -> void:
	var job := _encoding
	if _closed or job == null: return
	var started := Time.get_ticks_usec()
	var deadline := started + mini(_work.time_remaining(), EventEncoder.APPLY_USEC)
	if job.parts.is_empty(): job.parts = _encoder.take()
	if job.parts.is_empty():
		if Engine.get_process_frames() - job.frame >= EventEncoder.MAX_WAIT_FRAMES:
			_encoder_failed()
	elif job.generation != (_separate_provider_generation if job.separate else _provider_generation) \
			or job.destination != _http_destination(_separate_provider if job.separate else _provider):
		_encoding = null
	else:
		var owner := _playtime_owner()
		var metadata := _uses_runtime_versions(job.separate)
		var mobile := _uses_mobile_log(job.separate)
		if _closed or _encoding != job: return
		var queue := _route_queue(job.separate)
		var previous := job.cursor
		var end := mini(job.entries.size(), job.cursor + EventEncoder.APPLY_EVENTS)
		while job.cursor < end and Time.get_ticks_usec() < deadline:
			var entry := job.entries[job.cursor]
			var encoded := job.parts[job.cursor]
			job.cursor += 1
			if not queue.has(entry) or entry.mobile_log or not entry.encoded_json.is_empty(): continue
			if mobile or entry.runtime_metadata != metadata or (entry.owner_bound and entry.playtime_owner != owner): continue
			if encoded.to_utf8_buffer().size() != entry.size:
				_encoder_failed()
				break
			entry.encoded_json = encoded
			_encoded_off_thread += 1
		if job.cursor == job.entries.size(): _encoding = null
		elif job.cursor != previous: job.frame = Engine.get_process_frames()
		elif Engine.get_process_frames() - job.frame >= EventEncoder.MAX_WAIT_FRAMES:
			# A ready result can be starved of ordinary CPU. Free the shared
			# slot and let normal selection fund these entries on a later turn.
			# The worker is healthy and may still serve unrelated batches.
			for index in range(job.cursor, job.entries.size()):
				job.entries[index].encode_on_main = true
			_encoding = null
	_work.charge(Time.get_ticks_usec() - started)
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

func _route_wake_ms(separate: bool, now: int, automatic := false) -> int:
	if separate and _next_startup() != null: return _separate_next_drain_ms
	# Derive an effective wake without rewriting the destination's auth or
	# retry deadline. The upload policy remains the sole shared pacing owner.
	if _has_exit_handoff(separate, now): return _route_next_drain_ms(separate)
	var wake := maxi(_route_next_drain_ms(separate), now + _budget.minimum_pacing_wait_ms(now))
	if separate and _only_business_waiting(now): wake = maxi(wake, _business_wake_ms)
	return maxi(wake, _ordinary_wake_ms) if automatic else wake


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
	if not (_budget.immediate_upload_enabled or _budget.unmetered_upload_enabled) or _host_exiting: return
	if not _fresh_ordinary(entry) or _budget.wait_ms(entry.encoded_bytes + EnvelopeCodec.BATCH_ENVELOPE_BYTES, now) > 0: return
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


# Called only after game shutdown. Replace ordinary scheduled wakes with
# the explicit flush, retaining identity, auth and server retry deadlines.
func _begin_host_exit() -> void:
	_invalidate_burst()
	if _encoding != null: _stop_encoder()
	_publish_captures(true)
	if _closed or _host_exiting: return
	var now := Time.get_ticks_msec()
	_host_exiting = true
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
	_set_next_drain(false, 0 if _primary_waiting_for_credit else _primary_blocked_ms, true)
	_set_next_drain(true, 0 if _separate_waiting_for_credit else _separate_blocked_ms, true)
	_session_batches = 0
	# Always prefer the separate Collector route first on host_exit when one is
	# configured (even if errors are still buffered in ClientErrorReporter and
	# enqueued at flush() start) so an un-armed local durable spool arms
	# handoff (~20 ms) before direct primary traffic.
	if _supports_separate_batch_provider():
		_prefer_separate = true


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


func _drain_deferred() -> void:
	_drain_scheduled = false
	if _closed or _draining or (_queue.is_empty() and _collect.is_empty()) or not _supports_batch_provider():
		return
	var result: SdkDataResult = await _drain_batch()
	if not _queue.is_empty() or not _collect.is_empty():
		if not result.ok and result.error.code == "TELEMETRY_RETRY_PENDING":
			_arm_drain(false, maxi(Time.get_ticks_msec() + 1, int(result.error.details.get("retry_at_ms", Time.get_ticks_msec() + 10))))
		else: _schedule_drain()


# Match PlatformClient._dispatch. An HTTP provider can change address without
# changing identity. Other providers retain their object-generation boundary.
func _http_destination(provider: Variant) -> String:
	if provider is PlaywaveTelemetryClient and is_instance_valid(provider):
		return provider._target_url().trim_suffix("/") + provider.endpoint
	return ""


func _drain_batch(separate := false, choose_route := true, force_session := false, flush_deadline_ms := 0) -> SdkDataResult:
	if _closed: return Result.failure("TELEMETRY_CLOSED", "Telemetry is closed", 409)
	if _budget.busy or _route_draining(separate): return Result.success(_flush_result("draining"))
	var gate_started := Time.get_ticks_usec()
	var now := Time.get_ticks_msec()
	if _exit_delivery != null and now >= _exit_delivery.deadline_ms:
		return Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Host exit deadline reached", 408)
	var remaining := _work.time_remaining()
	var early := (choose_route or separate) and _startup_ready(now)
	if _encoding != null and not early: return Result.success(_flush_result("encoding"))
	if _encoding == null: _publish_captures()
	var minimum_wait := 0 if early or _has_ready_exit_handoff(now) else _budget.minimum_pacing_wait_ms(now)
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
	if now < _route_next_drain_ms(separate):
		_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
		return Result.failure("TELEMETRY_RETRY_PENDING", "Telemetry retry is cooling down", 429, {"retry_at_ms": _route_next_drain_ms(separate)})
	var handoff_active := _has_exit_handoff(separate, now)
	var early_startup := early and separate and _next_startup() != null
	if _budget.upload_paused(now, early_startup):
		_budget.counters.paused_upload_attempts += 1
		_set_next_drain(separate, maxi(_route_next_drain_ms(separate), now + _budget.GAMEPLAY_POLL_MS),
			false, _budget.immediate_upload_enabled or _budget.unmetered_upload_enabled)
		_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
		return Result.success(_flush_result("paused"))
	# If even the framing and request allowance are unfunded, no record can
	# send. Recheck at most one second later so changed queues/policy can
	# still expose a smaller eligible batch. No authorization is cached.
	var minimum_body_wait := 0 if handoff_active else _budget.wait_ms(EnvelopeCodec.BATCH_ENVELOPE_BYTES, now, early_startup)
	if minimum_body_wait > 0:
		var deadline := now + mini(minimum_body_wait, 1000)
		_set_next_drain(separate, maxi(_route_next_drain_ms(separate), deadline), _host_exiting, true)
		_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
		return Result.success(_flush_result("paced"))
	_refresh_launch_channel()
	_update_entry_context_subject()
	var queue := _route_queue(separate)
	if queue.is_empty():
		_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
		return Result.success(_flush_result("empty"))
	if not (_supports_separate_batch_provider() if separate else _supports_batch_provider()):
		_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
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
	var separate_protected := not _host_exiting and (_budget.immediate_upload_enabled \
		or _budget.unmetered_upload_enabled or _budget.unbounded_batch_target_enabled)
	var waiting_for_credit := false
	var waiting_for_identity := false
	var direct_background_expired := _host_exiting and not handoff_active and _direct_background_exit_expired(now)
	# A nested flush may filter records without ever taking a lease.
	# Starting its selection invalidates the outer plan in either case.
	_selection_revision += 1
	var selection := _selection_revision
	var candidates: Array[QueueEntry] = []
	if early_startup:
		var startup := _next_startup()
		if startup == null:
			_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
			return Result.success(_flush_result("filtered"))
		candidates.append(startup)
	else:
		candidates = _ordinary_candidates(queue, now, session_only, direct_background_expired)
	if (session_only or direct_background_expired) and candidates.is_empty():
		_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
		if direct_background_expired and not session_only:
			return Result.success(_flush_result("background_capped"))
		_set_next_drain(separate, maxi(_route_next_drain_ms(separate), now + 50))
		return Result.success(_flush_result("cpu_budget"))
	var provider: Variant = _separate_provider if separate else _provider
	var provider_generation := _separate_provider_generation if separate else _provider_generation
	var destination := _http_destination(provider)
	var fast_until := _separate_fast_until_ms if separate else _fast_until_ms
	if destination != (_separate_fast_destination if separate else _fast_destination): fast_until = 0
	var routine_target := _budget.routine_target(now, fast_until)
	var exit_body_capped := _is_exit_direct_body_capped(separate, provider_generation, destination)
	var exit_degraded := exit_body_capped or _is_exit_direct_degraded(separate, provider_generation, destination)
	var exit_target := _budget.target_batch_bytes if exit_degraded else mini(_budget.HOST_EXIT_DIRECT_INITIAL_TARGET_BYTES, _budget.max_batch_bytes)
	var exit_receipt := _separate_exit_receipt if separate else _exit_receipt
	if not exit_body_capped and exit_receipt != null and exit_receipt.destination == destination and now < exit_receipt.valid_until_ms:
		exit_target = mini(exit_receipt.target_bytes, _budget.HOST_EXIT_DIRECT_TARGET_BYTES)
	var current_playtime_owner := _playtime_owner()
	if _closed or (separate and provider_generation != _separate_provider_generation):
		_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
		return Result.failure("CONNECTION_CANCELLED", "Telemetry provider changed", 409)
	if selection != _selection_revision: return _stale_selection(preparation_started, session_only)
	var check_owner := false
	var check_lifecycle := separate and not _lifecycle_route_supported.is_null()
	var allow_lifecycle := true
	var check_runtime := true
	var allow_runtime := false
	var check_effective := true
	var check_business := true
	var allow_business := false
	var allow_effective := false
	var scanned := 0
	# An immediate backlog can outgrow one frame during a short CPU stall.
	# Leave part of this turn for encoding, provider copies and final checks.
	# Only the already validated prefix can advance. The suffix stays queued.
	var slice_ordinary := _budget.immediate_upload_enabled and not _host_exiting and not handoff_active
	var selection_deadline := preparation_started + (preparation_deadline - preparation_started) * 3 / 5
	for entry: QueueEntry in candidates:
		# Keep the business envelope isolated. A refused batch can never
		# take a diagnostic, playtime or another SDK record down with it.
		var business: bool = entry.event.event_name == BizEvents.EVENT
		if not batch_entries.is_empty() and (business != (batch_entries[0].event.event_name == BizEvents.EVENT) \
				or (business and batch_entries.size() >= BizEvents.BURST)):
			break
		# A retry or a restored observation must also travel alone.
		if entry.startup_event and not batch_entries.is_empty(): break
		var selection_now := Time.get_ticks_usec()
		if selection_now >= preparation_deadline:
			if (handoff_active or _host_exiting) and not batch_entries.is_empty():
				break
			if not ((handoff_active or _host_exiting) and scanned == 0):
				_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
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
			if check_runtime:
				check_runtime = false
				var generation_before := _separate_provider_generation
				allow_runtime = separate and _supports_separate_batch_provider() and _supports_session_capability("client_runtime_events")
				if _closed or generation_before != _separate_provider_generation:
					_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
					return Result.failure("CONNECTION_CANCELLED", "Telemetry provider changed", 409)
				if selection != _selection_revision: return _stale_selection(preparation_started, session_only)
			if not allow_runtime or not _routes_separately(entry.event.event_name) or not is_event_name_allowed(entry.event.event_name) or not _has_runtime_attempt(entry.event):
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
			if check_effective:
				check_effective = false
				var generation_before := _separate_provider_generation
				allow_effective = _accepts_effective_playtime()
				if _closed or generation_before != _separate_provider_generation:
					_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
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
					_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
					return Result.failure("CONNECTION_CANCELLED", "Telemetry provider changed", 409)
				if selection != _selection_revision: return _stale_selection(preparation_started, session_only)
			if not allow_lifecycle:
				queue.erase(entry)
				_budget.release(entry.size)
				_stats.filtered += 1
				continue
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
		if not batch_entries.is_empty() and not _host_exiting:
			if separate_protected and ordinary_batch != ordinary_entry: break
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
		var entry_wait := 0 if handoff_active else _budget.wait_ms(body_bytes + addition, now, early_startup, ordinary_entry)
		if entry_wait > 0:
			# A standalone launch costs one extra request. During an explicit
			# flush, let a short refill keep the session tail together instead
			# of stranding its last record behind the next ordinary interval.
			if session_batch and not batch_entries.is_empty() and not _host_exiting \
					and now < _ordinary_wake_ms and entry_wait < _budget.GAMEPLAY_POLL_MS \
					and now + entry_wait < flush_deadline_ms:
				_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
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
		if entry.owner_bound: check_owner = true
		encoded_parts.append(encoded)
		body_bytes += addition
		retry = retry or entry.attempts > 0
		if entry.startup_event: break
	if batch_entries.is_empty():
		_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
		if not allow_lifecycle:
			if queue.is_empty(): return Result.success(_flush_result("filtered"))
		if waiting_for_identity:
			_set_next_drain(separate, now + 1000, true)
			return Result.success(_flush_result("identity_pending"))
		if waiting_for_credit:
			# Re-evaluate bounded credit waits when the queue changes. An unfunded
			# large event must not pin small reports behind a multi-minute timer.
			_set_next_drain(separate, now + 1000, _host_exiting or _budget.pacing_wait_ms(now) == 0, true)
		return Result.success(_flush_result("paced" if waiting_for_credit else "oversize"))
	var wait := 0 if handoff_active else _budget.wait_ms(body_bytes, now, early_startup, ordinary_batch)
	if wait > 0:
		_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
		_set_next_drain(separate, maxi(_route_next_drain_ms(separate), now + mini(wait, 1000)))
		return Result.success(_flush_result("paced"))
	if needs_encoding:
		var background := not synchronous and _can_encode_async()
		if _closed or selection != _selection_revision: return _stale_selection(preparation_started, session_only)
		if background and _encode_async(batch_entries, separate, provider_generation, destination):
			_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
			return Result.success(_flush_result("encoding"))
		# No worker, foreground flush or time-bound fallback. Materialize
		# individual entries once; retain progress across frame boundaries.
		for index in batch_entries.size():
			if not encoded_parts[index].is_empty(): continue
			var pending := batch_entries[index]
			_prepare_entry_encoding(pending, mobile_log, runtime_metadata)
			if pending.encoded_bytes != pending.size:
				queue.erase(pending)
				_drop_entry(pending, "oversize_events")
				_encoder_failed()
				return _stale_selection(preparation_started, session_only)
			encoded_parts[index] = pending.encoded_json
			if Time.get_ticks_usec() >= preparation_deadline:
				_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
				return await _retry_session_preparation(separate, choose_route, session_only, now, flush_deadline_ms)
	var body_only: bool = provider is PlaywaveTelemetryClient and provider.get_script() == PlaywaveTelemetryClient and provider._accepts_body_only()
	var batch: Array[Dictionary] = []
	if not body_only:
		for index in batch_entries.size():
			if (handoff_active or _host_exiting) and not batch.is_empty() and Time.get_ticks_usec() >= preparation_deadline:
				batch_entries.resize(index)
				encoded_parts.resize(index)
				body_bytes = EnvelopeCodec.BATCH_ENVELOPE_BYTES
				retry = false
				for part_index in batch_entries.size():
					body_bytes += batch_entries[part_index].encoded_bytes + (EnvelopeCodec.EVENT_SEPARATOR_BYTES if part_index > 0 else 0)
					retry = retry or batch_entries[part_index].attempts > 0
				break
			batch.append(batch_entries[index].event.duplicate(true))
	var encoded_batch := EnvelopeCodec.encode_batch(encoded_parts)
	if (check_owner and _playtime_owner() != current_playtime_owner) or selection != _selection_revision:
		return _stale_selection(preparation_started, session_only)
	_work.charge(Time.get_ticks_usec() - preparation_started, session_only)
	if not handoff_active and not _host_exiting and _work.time_remaining(session_only) == 0:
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
	var lease_started := _budget.begin_handoff(body_bytes, retry) if handoff_active else _budget.begin(body_bytes, retry, now, early_startup, ordinary_batch)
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
	if _exit_delivery != null and _exit_delivery.expired():
		result = Result.failure("TELEMETRY_FLUSH_TIMEOUT", "Host exit deadline reached", 408)
	else:
		if not handoff_active and not early_startup:
			# Measure pacing at dispatch, excluding preparation and queue removal.
			# A truncated millisecond could otherwise shorten the shared minimum.
			_budget.mark_attempt(ceili(Time.get_ticks_usec() / 1000.0), ordinary_batch and not retry)
		if batch_entries[0].event.event_name == BizEvents.EVENT:
			_business_wake_ms = ceili(Time.get_ticks_usec() / 1000.0) + BizEvents.BATCH_GAP_MS
		if body_only:
			var offer := _offer_upload if _background_upload_enabled and not early_startup else Callable()
			result = await provider._submit_prepared(batch_entries.size(), encoded_batch, offer, batch_entries[0].event.event_name == BizEvents.EVENT)
			if _encoder != null and not _background_upload_enabled and not _background_enabled: _stop_encoder()
		elif provider.has_method("submit_encoded_batch"):
			result = Result.normalize(await provider.call("submit_encoded_batch", batch, encoded_batch))
		else:
			result = Result.normalize(await provider.call("submit_batch", batch))
	if _closed or generation != _closed_generation: return result
	if separate: _separate_in_flight_events = 0
	else: _in_flight_events = 0
	_in_flight_critical = false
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
		if separate and _exit_delivery != null:
			_exit_delivery.confirm(batch_entries, result.data)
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
	_work.charge(Time.get_ticks_usec() - started, session_only)
	return Result.success(_flush_result("queue_changed"))


func _retry_session_preparation(separate: bool, choose_route: bool, session_only: bool, now: int, flush_deadline_ms: int) -> SdkDataResult:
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
		if pending: return await _drain_batch(separate, choose_route, true, flush_deadline_ms)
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
	var paused_ms := _budget.paused_ms(now)
	if not session_only and not direct_background_expired and paused_ms > 0:
		for entry: QueueEntry in queue:
			if not entry.session_event and entry.playtime_evidence and paused_ms > entry.admitted_pause_ms:
				candidates.append(entry)
	for entry: QueueEntry in queue:
		if session_only or direct_background_expired: break
		if entry.playtime_evidence and paused_ms > entry.admitted_pause_ms: continue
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
	var protect_route := _budget.immediate_upload_enabled and not _host_exiting
	if retryable and retry_attempt > 0 and (protect_route or not _route_queue(separate).is_empty()):
		# A new event cannot jump a failed destination's cooldown, even if
		# its last retry was just dropped. The other route keeps its turn.
		var now := Time.get_ticks_msec()
		var delay := mini(30000, 1000 << mini(retry_attempt - 1, 5))
		if protect_route:
			delay = maxi(RetryAfter.from_result(result), maxi(RETRY_FLOOR_MS, delay) + _auth_random.randi_range(0, 249))
		else:
			delay += (now + retry_attempt * 17) % 250
		_set_next_drain(separate, now + delay, true)
	else: _set_next_drain(separate, 0)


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
		if _budget.gameplay_paused(now) or _budget.congested(now): _gameplay_waits[separate] = true
	if separate:
		_separate_waiting_for_credit = waiting_for_credit
		_separate_next_drain_ms = value
		_separate_blocked_ms = value if blocked else 0
	else:
		_primary_waiting_for_credit = waiting_for_credit
		_next_drain_ms = value
		_primary_blocked_ms = value if blocked else 0


func _drop_entry(entry: QueueEntry, reason: String) -> void:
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


func _entry_remaining_ms(entry: QueueEntry, now: int) -> int:
	var lifetime := _budget.interval_age_ms if entry.periodic else _budget.max_age_ms
	return lifetime - _entry_age_ms(entry, now)


func _entry_age_ms(entry: QueueEntry, now: int) -> int:
	if entry.playtime_evidence:
		# Subtract only suspension since this admission, including on retry.
		# Capping the deduction keeps the next prune deadline within one hour.
		var paused := maxi(0, _budget.paused_ms(now) - entry.admitted_pause_ms)
		var lifetime := _budget.interval_age_ms if entry.periodic else _budget.max_age_ms
		return maxi(0, now - entry.admitted_ms - mini(paused, _PLAYTIME_RESIDENCE_MS - lifetime))
	# The admitted payload is detached and immutable. Cache only its shape,
	# never the live pause clock, identity, expiry or provider eligibility.
	if not entry.incidents_checked:
		entry.has_incidents = _has_performance_incidents(entry.event)
		entry.incidents_checked = true
	var suspended := maxi(0, _budget.paused_ms(now) - entry.admitted_pause_ms) if entry.has_incidents else 0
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
			if deadline_usec > 0 and Time.get_ticks_usec() >= deadline_usec: return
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


func _has_shader_warmup(event: Dictionary) -> bool:
	var records: Variant = _payload_dictionary(event.get("payload")).get("shader_warmup")
	return records is Array and not (records as Array).is_empty()


func _same_snapshot_scope(previous: Dictionary, event: Dictionary) -> bool:
	# A sparse incident report is evidence, not replaceable latest-state health.
	# It still owns the same bounded queue occupancy, retries and expiration.
	if _has_performance_incidents(previous) or _has_performance_incidents(event): return false
	# One-shot shader warmup summaries are drained from Platform on snapshot admission
	# and must not be silently replaced by later periodic snapshots.
	if _has_shader_warmup(previous) or _has_shader_warmup(event): return false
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


func _session_replacement(size: int, allow_periodic := true) -> QueueReplacement:
	var replacement := QueueReplacement.new()
	replacement.eviction = true
	if _budget.pending_events + _legacy_queue.size() < max_queue_events \
			and _budget.pending_bytes + size <= _budget.configured_queue_bytes:
		return replacement
	# Exhaust expendable detail before considering periodic intervals.
	# Never replace live leases, health, incidents or the original session FIFO.
	var fallback: Array[QueueEntry] = []
	for queue in [_queue, _separate_queue, _collect, _separate_collect]:
		for entry: QueueEntry in queue:
			if _budget.pending_events - replacement.entries.size() + _legacy_queue.size() < max_queue_events \
					and _budget.pending_bytes - replacement.bytes + size <= _budget.configured_queue_bytes:
				return replacement
			if allow_periodic and entry.periodic:
				fallback.append(entry)
				continue
			if _is_session_entry(entry) or entry.health_event or _has_performance_incidents(entry.event):
				continue
			replacement.entries.append(entry)
			replacement.bytes += entry.size
	for entry: QueueEntry in fallback:
		if _budget.pending_events - replacement.entries.size() + _legacy_queue.size() < max_queue_events \
				and _budget.pending_bytes - replacement.bytes + size <= _budget.configured_queue_bytes:
			break
		replacement.entries.append(entry)
		replacement.bytes += entry.size
	return replacement


func _commit_queue_replacement(replacement: QueueReplacement, release_occupancy: bool) -> void:
	if not replacement.entries.is_empty(): _selection_revision += 1
	for entry: QueueEntry in replacement.entries:
		_queue.erase(entry)
		_separate_queue.erase(entry)
		_collect.erase(entry)
		_separate_collect.erase(entry)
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
		"retry_batches", "overflow_events", "cpu_rejected_events", "oversize_events", "expired_events", "coalesced_events", "suppressed_reports", "gameplay_paused_ms"])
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
	var raw_warmups: Variant = original.get("shader_warmup")
	if raw_warmups is Array and not (raw_warmups as Array).is_empty():
		var warmups := raw_warmups as Array
		var separate := _routes_separately(str(event.event_name))
		var mobile_log := _uses_mobile_log(separate)
		var runtime_metadata := _uses_runtime_versions(separate)
		var base_size := EnvelopeCodec.event_bytes(event, mobile_log, runtime_metadata)
		var max_bytes := _budget.max_batch_bytes - EnvelopeCodec.BATCH_ENVELOPE_BYTES
		var used := base_size + 19 # ,"shader_warmup":[]
		var kept := 0
		var rec_sizes: PackedInt32Array = PackedInt32Array()
		for idx: int in range(warmups.size()):
			var rec_bytes := EnvelopeCodec.value_bytes(warmups[idx]) + (1 if idx > 0 else 0)
			if used + rec_bytes > max_bytes:
				break
			used += rec_bytes
			rec_sizes.append(rec_bytes)
			kept = idx + 1
		if kept < warmups.size() and compact.has("reporting"):
			compact.reporting.omitted_sections.append("shader_warmup")
			used += 16 # ,"shader_warmup"
			while kept > 0 and used > max_bytes:
				kept -= 1
				used -= rec_sizes[kept]
		if kept > 0:
			compact["shader_warmup"] = warmups.slice(0, kept) if kept < warmups.size() else warmups
			while kept > 0 and not _snapshot_fits(event):
				if kept == warmups.size() and compact.has("reporting"):
					compact.reporting.omitted_sections.append("shader_warmup")
				kept -= 1
				if kept > 0:
					compact["shader_warmup"] = warmups.slice(0, kept)
				else:
					compact.erase("shader_warmup")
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
	return _encoded_event_fits(event, EnvelopeCodec.event_bytes(event, mobile_log, runtime_metadata))


# A collector escape expands one input byte to at most six. When even
# that bound fits for the entire envelope, skip encoding the payload
# a second time. Larger envelopes retain the exact collector check.
func _encoded_event_fits(event: Dictionary, size: int) -> bool:
	return size + EnvelopeCodec.BATCH_ENVELOPE_BYTES <= _budget.max_batch_bytes and (
			size * 6 <= MAX_EVENT_PAYLOAD_BYTES or EnvelopeCodec.collector_payload_bytes(event.payload) <= MAX_EVENT_PAYLOAD_BYTES)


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
	for queue in [_collect, _queue, _separate_collect, _separate_queue]:
		for index in range(queue.size() - 1, -1, -1):
			if _budget.pending_bytes <= maxi(0, _budget.configured_queue_bytes * 3 / 4 - HEALTH_QUEUE_RESERVE_BYTES) and _budget.pending_events + _legacy_queue.size() < max_queue_events: break
			if queue[index].event.event_name == "gamewave.client_error":
				_selection_revision += 1
				_drop_entry(queue.pop_at(index), "overflow_events")

func _resume_gameplay_waits() -> void:
	if _gameplay_waits.is_empty() or _closed or _host_exiting: return
	var now := Time.get_ticks_msec()
	if _budget.gameplay_paused(now) or _budget.congested(now): return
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


# A synchronous host callback can submit other events. Only this call's
# refusal can authorize retrying its observation.
func _refuse_admission_cpu(receipt: AdmissionReceipt) -> void:
	_cpu_preparation_rejected_events += 1
	if receipt != null: receipt._retryable_admission = true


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
		source = ordered
	var small := receipt != null and receipt._allow_small_snapshot and _entry_context == null \
			and _runtime_app.is_empty() and not context.has("entry_context") and _small_scalar_map(source)
	if small: work.deadline_usec = 0
	var payload: Variant = _sanitize_payload(source, 0, work)
	if _background_enabled and receipt != null and work.flat and not work.truncated and payload is Dictionary:
		# The sanitizer counts one separator per pair, including the last.
		receipt._flat_payload_bytes = work.json_bytes - (0 if payload.is_empty() else 1)
	if work.exhausted and not (event_name == "gamewave.monitoring_snapshot" and work.size_exhausted):
		_refuse_admission_cpu(receipt)
		return {}
	if work.size_exhausted: work.truncated = true
	if work.truncated: _budget.counters.sanitization_truncated_events += 1
	if not small and _admission_expired():
		_refuse_admission_cpu(receipt)
		return {}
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


func _record_event(event_name: String, properties: Dictionary, available: int) -> Dictionary:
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
