extends RefCounted
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
## Local observations only: never send diagnostics through the HTTP client being observed.

const Diagnostics := preload("res://addons/gamewave_sdk/platform/diagnostics/http_diagnostics.gd")

const PREFIX := "[GameWave HTTP] "
const VERBOSE_REQUEST_LIMIT := 32
const STATE_EVENT_LIMIT := 12
const STATES := ["DISCONNECTED", "RESOLVING", "CANT_RESOLVE", "CONNECTING", "CANT_CONNECT", "CONNECTED", "REQUESTING", "BODY", "CONNECTION_ERROR", "TLS_HANDSHAKE_ERROR"]
const METHODS := ["GET", "HEAD", "POST", "PUT", "DELETE", "OPTIONS", "TRACE", "CONNECT", "PATCH"]
# Only protocol vocabulary survives. Dynamic IDs, storage keys and unknown paths do not.
const PATH_WORDS := ["multiplayer", "telemetry", "internal", "v1", "v2", "realtime", "sessions", "renew", "socket-tickets", "batch", "games", "game-config", "game-sessions", "connection-grants", "connection-attempts", "signaling-capabilities", "join-ticket", "worlds", "default", "join", "activate", "leave", "world-transfers", "grant", "cancel", "storage", "leaderboards", "entries", "runtime", "world-control", "multiplayer-profile", "network", "regions"]
static var verbose_requests := 0

var enabled := false
var verbose := false
var request_id := ""
var method := ""
var route := ""
var started_ms := 0
var started_wall_ms := 0
var started_frame := 0
var budget_ms := 0
var last_sample_ms := 0
var max_frame_gap_ms := 0
var last_status := -1
var observed_requesting := false
var observed_body := false
var state_events := 0
var cancel_reason := "cancelled"

func _init(verb: int, url: String, timeout: float, id: String) -> void:
	enabled = Diagnostics.is_enabled()
	if not enabled: return
	verbose = verbose_requests < VERBOSE_REQUEST_LIMIT
	verbose_requests += 1
	request_id = id
	method = METHODS[verb] if verb >= 0 and verb < METHODS.size() else "OTHER"
	route = safe_route(url)
	started_ms = Time.get_ticks_msec()
	started_wall_ms = int(Time.get_unix_time_from_system() * 1000)
	started_frame = Engine.get_process_frames()
	last_sample_ms = started_ms
	budget_ms = int(timeout * 1000)
	write("created")

static func safe_route(url: String) -> String:
	var path := url.split("?", true, 1)[0].split("#", true, 1)[0]
	var scheme := path.find("://")
	if scheme >= 0:
		var slash := path.find("/", scheme + 3)
		path = path.substr(slash) if slash >= 0 else "/"
	var parts := PackedStringArray()
	for part: String in path.split("/", false):
		parts.append(part if part in PATH_WORDS else ":redacted")
	return "/" + "/".join(parts)

func sample(http: HTTPRequest) -> void:
	if not enabled: return
	var now := Time.get_ticks_msec()
	max_frame_gap_ms = maxi(max_frame_gap_ms, now - last_sample_ms)
	last_sample_ms = now
	var status := http.get_http_client_status()
	observed_requesting = observed_requesting or status == HTTPClient.STATUS_REQUESTING
	observed_body = observed_body or status == HTTPClient.STATUS_BODY
	if status != last_status:
		last_status = status
		state_events += 1
		if state_events <= STATE_EVENT_LIMIT: write("state")

func write(phase: String, fields: Dictionary = {}, force: bool = false) -> void:
	if not enabled or (not verbose and not force): return
	var record := {
		"phase": phase, "request_id": request_id, "method": method, "route": route,
		"started_wall_ms": started_wall_ms, "started_monotonic_ms": started_ms,
		"elapsed_ms": Time.get_ticks_msec() - started_ms, "budget_ms": budget_ms,
		"engine_timeout_ms": 0, "transport_timeout_ms": maxi(budget_ms, 100),
		"process_frames": Engine.get_process_frames() - started_frame,
		"max_frame_gap_ms": max_frame_gap_ms,
		"http_state": STATES[last_status] if last_status >= 0 and last_status < STATES.size() else "UNOBSERVED",
		"state_changes": state_events, "visibility": visibility(),
		"observed_requesting": observed_requesting, "observed_body": observed_body,
	}
	record.merge(fields)
	# The explicit HTTP diagnostic switch retains release-visible evidence.
	SdkLog.event(SdkLog.Level.TRACE, "http", record, PREFIX, true)

static func visibility() -> String:
	return preload("res://addons/gamewave_sdk/platform/adapters/godot/web_visibility.gd").visibility()
