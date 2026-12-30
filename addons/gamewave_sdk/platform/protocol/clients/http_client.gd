class_name PlatformClient
extends Node

const NativeSession := preload("res://addons/gamewave_sdk/platform/transport/http/native_http_session.gd")
const HttpTransport := preload("res://addons/gamewave_sdk/platform/transport/http/http_transport.gd")
const CapabilityHttpTransport := preload("res://addons/gamewave_sdk/platform/transport/http/capability_http_transport.gd")
const ControlledHttpTransport := preload("res://addons/gamewave_sdk/platform/transport/http/controlled_http_transport.gd")
const CapabilityLaunch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const RetryAfter := preload("res://addons/gamewave_sdk/platform/contracts/common/retry_after.gd")
const Codec := preload("res://addons/gamewave_sdk/platform/protocol/codec/http_response_codec.gd")
const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const Pending := preload("res://addons/gamewave_sdk/platform/contracts/common/pending_request.gd")
const EntryProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd")
const ALL_NETWORK_REGIONS := -1
const LEGACY_REGION_CAPACITY := 2147483647

# Match UTF-8 bytes represented losslessly as Latin-1, before decoding can log
# or replace invalid sequences. Disjoint, possessive branches keep long bodies linear.
static var _response_utf8 := RegEx.create_from_string(
	r"\A(?:[\x01-\x7f]++|[\xc2-\xdf][\x80-\xbf]"
	+ r"|\xe0[\xa0-\xbf][\x80-\xbf]|[\xe1-\xec\xee-\xef][\x80-\xbf]{2}|\xed[\x80-\x9f][\x80-\xbf]"
	+ r"|\xf0[\x90-\xbf][\x80-\xbf]{2}|[\xf1-\xf3][\x80-\xbf]{3}|\xf4[\x80-\x8f][\x80-\xbf]{2})*+\z")

signal request_finished(result: SdkDataResult)
## Identity-bound control results; HTTP callers retain their own auth-generation checks.
signal control_command_finished(result: SdkDataResult)

var base_url := "http://127.0.0.1:9900"
var telemetry_base_url := ""
var realtime_access_token := ""
## Internal validated session state when the Host retains its bearer.
var _host_authenticated := false
var network_region: NetworkRegionSelection
## Dedicated client-telemetry ingest credential (purpose=telemetry). Issued with
## the realtime session so telemetry can be limited or rotated independently of
## gameplay access; telemetry uploads prefer it over the realtime token.
var telemetry_ingest_token := ""
## True when telemetry_ingest_token came from the host (configure_realtime_session
## option) rather than from the session exchange, so the SDK knows it cannot
## refresh or replace it by rotating the session.
var telemetry_ingest_token_host_supplied := false
## The identity credential the host handed over (the launch/login token). A
## separate telemetry host validates this one: the standalone telemetry service
## introspects it at the account service, while the control-plane ingest token is
## only valid at the control plane's own endpoint. Kept on the client, not on the
## provider, so a session renewal that rebuilds the provider cannot drop it.
var identity_access_token := ""
## Default per-request budget; explicit timeouts and earlier deadlines still win.
var request_timeout_seconds := 15.0
## Lifecycle supplies auth policy; the byte transport never owns identity.
var realtime_auth_recovery: Callable
var realtime_auth_generation: Callable
## Internal queue fence: identity incarnation, unchanged by token renewal.
var telemetry_identity_generation: Callable
## Internal credential handoff supplied by Auth through bootstrap. The HTTP
## client neither stores nor validates the one-shot material.
var _initial_socket_ticket_provider: Callable
## Bootstrap supplies an advisory Web-only endpoint owner. Auth requests stay
## on base_url; neither this client nor the transport owns routing policy.
var _lobby_gateway_base_url: Callable
var _lobby_gateway_retire: Callable
var entry_telemetry: WeakRef
var pre_entry_diagnostics: RefCounted
var _transport: Variant
var _owns_transport := false
var _managed_bound := false
var _managed_host: Variant = null
var _managed_generation: Variant = null
var _managed_base_url := ""
var _managed_telemetry_base_url := ""
var _pending: Dictionary = {}
var _sequence := 0
var _closed := false

# Single-use detached packet. Only the cancellation semaphore crosses threads
# while the worker owns it. No node, user callback or auth provider is invoked.
class Upload extends RefCounted:
	signal finished(response: Dictionary)
	var destination: Dictionary
	var headers: PackedStringArray
	var body: PackedByteArray
	var deadline_ms: int
	var cancelled := Semaphore.new()
	var cancel_requested := false # Main thread only.
	var response: Dictionary

	func cancel_request(_request_id: String) -> void:
		cancel_requested = true
		cancelled.post()

	func execute(session: RefCounted) -> RefCounted:
		if session == null: session = NativeSession.new()
		response = session.post(destination, headers, body, deadline_ms, cancelled)
		headers = PackedStringArray()
		body = PackedByteArray()
		if response.get("ok", false):
			response["parsed"] = PlatformClient._decode_json(response.body)
			response.erase("body")
		return session

	func complete() -> void:
		if response.is_empty(): response = {"ok": false, "error": "REQUEST_CANCELLED"}
		finished.emit(response)


func _init(url: String = "http://127.0.0.1:9900", transport: Variant = null) -> void:
	base_url = url.trim_suffix("/")
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_transport(transport)

func set_transport(transport: Variant = null) -> void:
	cancel_all()
	if _owns_transport and is_instance_valid(_transport):
		_transport.close()
		_transport.queue_free()
	_managed_bound = false
	_managed_host = null
	_managed_generation = null
	_managed_base_url = ""
	_managed_telemetry_base_url = ""
	_owns_transport = transport == null
	if _owns_transport and CapabilityLaunch.view() != null:
		_managed_bound = true
	_transport = HttpTransport.new() if _owns_transport else transport
	if _owns_transport:
		_transport.entry_observer = _observe_entry_request
		add_child(_transport)

func _reset_managed_transport() -> void:
	if _managed_host == null and not (_transport is CapabilityHttpTransport):
		return
	cancel_all()
	if is_instance_valid(_transport):
		_transport.close()
		_transport.queue_free()
	_transport = null
	_managed_host = null
	_managed_generation = null
	_managed_base_url = ""
	_managed_telemetry_base_url = ""

func _select_owned_transport() -> SdkDataResult:
	if not _owns_transport:
		return null
	if CapabilityLaunch.view() != null:
		_managed_bound = true
	if CapabilityLaunch.is_unsupported_host():
		_reset_managed_transport()
		return Result.failure(CapabilityLaunch.unsupported_host_code(), CapabilityLaunch.unsupported_host_message(), 400)
	if CapabilityLaunch.is_configured():
		var host: Variant = CapabilityLaunch.host()
		var launch := CapabilityLaunch.context()
		var generation: Variant = launch.get("generation")
		var effective_base := base_url.trim_suffix("/")
		var launch_telemetry: Variant = launch.get("telemetry_base_url")
		var effective_telemetry: String = telemetry_base_url.trim_suffix("/") if not telemetry_base_url.is_empty() else (String(launch_telemetry).trim_suffix("/") if launch_telemetry is String else "")
		if not ControlledHttpTransport.supported(host):
			_reset_managed_transport()
			return Result.failure("NATIVE_COMMERCE_HTTP_UNAVAILABLE", "The managed GameWave host does not provide an HTTP capability stream", 503)
		var current_port: bool = is_instance_valid(_transport) and _transport is CapabilityHttpTransport \
			and is_instance_valid(_managed_host) and is_same(_managed_host, host) \
			and _managed_generation == generation \
			and _managed_base_url == effective_base \
			and _managed_telemetry_base_url == effective_telemetry
		if not current_port:
			cancel_all()
			if is_instance_valid(_transport):
				_transport.close()
				_transport.queue_free()
			var port := CapabilityHttpTransport.new()
			port.configure(effective_base, effective_telemetry)
			add_child(port)
			_transport = port
			_managed_host = host
			_managed_generation = generation
			_managed_base_url = effective_base
			_managed_telemetry_base_url = effective_telemetry
		return null
	if _managed_bound:
		_reset_managed_transport()
		return Result.failure("HOST_CLOSED", "The managed GameWave host is no longer available", 503)
	if not is_instance_valid(_transport) or not (_transport is HttpTransport):
		cancel_all()
		if is_instance_valid(_transport):
			_transport.close()
			_transport.queue_free()
		_transport = HttpTransport.new()
		_transport.entry_observer = _observe_entry_request
		add_child(_transport)
		_managed_host = null
		_managed_generation = null
		_managed_base_url = ""
		_managed_telemetry_base_url = ""
	return null

func set_realtime_access_token(token: String) -> void:
	realtime_access_token = token

## Whether the current session can use the selected authenticated transport.
func has_realtime_auth() -> bool:
	return not realtime_access_token.is_empty() or _host_authenticated

# A tokenless single-player launch may have a Host-owned telemetry port
# without any multiplayer authentication. It must never use general HTTP.
func _has_host_telemetry_port() -> bool:
	return _transport is CapabilityHttpTransport and is_instance_valid(_transport) \
		and CapabilityLaunch.is_configured() and not telemetry_base_url.is_empty() and telemetry_base_url != base_url

func clear_realtime_access_token() -> void:
	realtime_access_token = ""
	_host_authenticated = false

func set_telemetry_ingest_token(token: String, host_supplied: bool = false) -> void:
	telemetry_ingest_token = token
	telemetry_ingest_token_host_supplied = host_supplied and not token.strip_edges().is_empty()

func clear_telemetry_ingest_token() -> void:
	telemetry_ingest_token = ""
	telemetry_ingest_token_host_supplied = false

func set_identity_access_token(token: String) -> void:
	identity_access_token = token

func clear_identity_access_token() -> void:
	identity_access_token = ""

func set_telemetry_base_url(url: String) -> void:
	telemetry_base_url = url.trim_suffix("/")

func request(method: HTTPClient.Method, path: String, payload: Variant = null, options: Dictionary = {}) -> SdkDataResult:
	return await _request(method, path, payload, options, Callable())

func _request(method: HTTPClient.Method, path: String, payload: Variant, options: Dictionary, offer: Callable) -> SdkDataResult:
	if _closed:
		return Result.failure("CLIENT_CLOSED", "HTTP protocol client is closed", 409)
	var transport_error := _select_owned_transport()
	if transport_error != null:
		return transport_error
	var timeout := _option_float(options, "timeout_seconds", request_timeout_seconds)
	var deadline := Time.get_ticks_msec() + int(timeout * 1000)
	var explicit_deadline := _option_int(options, "deadline_msec", 0)
	if explicit_deadline > 0:
		deadline = mini(explicit_deadline, deadline)
	var request_options := options.duplicate(true)
	request_options.deadline_msec = deadline
	var headers := PackedStringArray(["Content-Type: application/json"])
	if network_region != null and method == HTTPClient.METHOD_GET and path.begins_with("/v1/games/%s/" % network_region.game_id.uri_encode()) and ("/multiplayer-profile?" in path or "/lobbies" in path or "/game-servers" in path):
		await refresh_network_region(request_options)
		if network_region == null: return Result.failure("NETWORK_REGION_CANCELLED", "Regional identity changed", 409)
		path += ("&" if "?" in path else "?") + network_region.read_query()
		if not "release_id=" in path: path += "&release_id=" + network_region.release_id.uri_encode()
		headers.append("X-Network-Region-Token: " + network_region.token)
	var auth_token := str(options.get("auth_token", ""))
	if auth_token == "" and _option_bool(options, "use_realtime_auth", true):
		auth_token = realtime_access_token
	if auth_token != "":
		headers.append("Authorization: Bearer %s" % auth_token)
	for key in {"idempotency_key": "Idempotency-Key", "request_id": "X-Request-Id"}:
		if str(options.get(key, "")) != "":
			headers.append("%s: %s" % [{"idempotency_key": "Idempotency-Key", "request_id": "X-Request-Id"}[key], options[key]])
	var extra_headers: Variant = options.get("headers", [])
	if extra_headers is Array or extra_headers is PackedStringArray:
		for header in extra_headers:
			headers.append(str(header))
	var body := PackedByteArray()
	if options.has("encoded_body") and options.encoded_body is PackedByteArray:
		body = options.encoded_body
	elif options.has("encoded_json"):
		body = String(options.encoded_json).to_utf8_buffer()
	elif payload != null:
		body = JSON.stringify(payload).to_utf8_buffer()
	var own_auth: bool = _option_bool(options, "use_realtime_auth", true) and str(options.get("auth_token", "")).is_empty() and str(options.get("base_url", base_url)).trim_suffix("/") == base_url
	if extra_headers is Array or extra_headers is PackedStringArray:
		for header in extra_headers:
			if str(header).to_lower().begins_with("authorization:"):
				own_auth = false
	var generation := int(realtime_auth_generation.call()) if own_auth and realtime_auth_generation.is_valid() else -1
	var result: SdkDataResult = await _dispatch(method, path, headers, body, request_options, offer)
	if generation >= 0 and generation != int(realtime_auth_generation.call()):
		return Result.failure("AUTH_CANCELLED", "Request identity changed", 409)
	# Only a definitive pre-handler realtime authentication rejection is replayed.
	# Transport failures and unknown business outcomes retain caller ownership.
	if own_auth and _option_bool(options, "retry_realtime_auth", true) and result.status_code == 401 and result.error != null and result.error.code == "AUTH_INVALID" and realtime_auth_recovery.is_valid():
		var renewed: SdkDataResult = await realtime_auth_recovery.call(auth_token, request_options)
		if generation >= 0 and generation != int(realtime_auth_generation.call()):
			return Result.failure("AUTH_CANCELLED", "Request identity changed during renewal", 409)
		if not renewed.ok:
			return renewed
		if _closed or Time.get_ticks_msec() >= deadline:
			var expired := Result.failure("RECOVERY_DEADLINE_MISSED", "Authentication recovery exhausted request budget", 504)
			expired.error._deadline_msec = deadline
			expired.error._local_deadline_missed = true
			return expired
		for i in headers.size():
			if headers[i].begins_with("Authorization: Bearer "):
				headers[i] = "Authorization: Bearer %s" % realtime_access_token
		result = await _dispatch(method, path, headers, body, request_options)
		if generation >= 0 and generation != int(realtime_auth_generation.call()):
			return Result.failure("AUTH_CANCELLED", "Retried request identity changed", 409)
	return result

func read_network_region_directory(game_id: String, release_id: String, options: Dictionary = {}) -> SdkDataResult:
	var include_webrtc := "true" if options.get("include_webrtc_probes", false) == true else "false"
	var path := "/v1/network/regions?game_id=%s&release_id=%s&include_webrtc_probes=%s&max_regions=" % [game_id.uri_encode(), release_id.uri_encode(), include_webrtc]
	var directory_options := options.duplicate()
	var deadline := Time.get_ticks_msec() + int(_option_float(options, "timeout_seconds", request_timeout_seconds) * 1000)
	var explicit_deadline := _option_int(options, "deadline_msec", 0)
	if explicit_deadline > 0:
		deadline = mini(deadline, explicit_deadline)
	directory_options.deadline_msec = deadline
	var result := await request(HTTPClient.METHOD_GET, path + str(ALL_NETWORK_REGIONS), null, directory_options)
	# The platform-policy MPS accepts any positive capacity of at least two.
	# Use the largest portable signed integer so a rollback cannot cut off
	# eligible regions. Earlier servers restricted both capacity and policy to
	# three regions. All attempts retain the original request deadline.
	if result.status_code == 400:
		result = await request(HTTPClient.METHOD_GET, path + str(LEGACY_REGION_CAPACITY), null, directory_options)
	if result.status_code == 400:
		return await request(HTTPClient.METHOD_GET, path + "3", null, directory_options)
	return result

func refresh_network_region(options: Dictionary = {}) -> void:
	var current := network_region
	if current == null or (not options.get("force", false) and Time.get_ticks_msec() < current.expires_msec - current._refresh_margin_msec): return
	# Renewal keeps its own control-plane route and identity, bounded by the
	# caller's remaining deadline and cancellation when part of an HTTP read.
	var renewal_options := {"deadline_msec": _option_int(options, "deadline_msec", 0), "cancelled": options.get("cancelled", Callable())}
	var requested_at := Time.get_ticks_msec()
	var result := await read_network_region_directory(current.game_id, current.release_id, renewal_options)
	if network_region != current or not result.ok: return
	var cancelled: Callable = renewal_options.cancelled
	if (int(renewal_options.deadline_msec) > 0 and Time.get_ticks_msec() >= int(renewal_options.deadline_msec)) or (cancelled.is_valid() and cancelled.call()): return
	var data: Dictionary = result.data
	var lifetime := NetworkRegionSelection._lifetime_msec(data)
	if data.get("enabled") != true or data.get("protocol_version") != 1 or not data.get("directory_version") is String or not data.get("directory_token") is String or lifetime == 0 or not data.get("regions") is Array: return
	if requested_at + lifetime <= Time.get_ticks_msec(): return
	for region: Variant in data.regions:
		if region is Dictionary and region.get("id") == current.id:
			current.version = data.directory_version
			current.token = data.directory_token
			current._set_expiry(requested_at + lifetime, lifetime)
			return

func _dispatch(method: HTTPClient.Method, path: String, headers: PackedStringArray, body: PackedByteArray, options: Dictionary, offer := Callable()) -> SdkDataResult:
	if _closed:
		return Result.failure("CLIENT_CLOSED", "HTTP client is closed", 409)
	var transport_error := _select_owned_transport()
	if transport_error != null:
		return transport_error
	var cancelled: Callable = options.get("cancelled", Callable())
	var remaining := int(options.deadline_msec) - Time.get_ticks_msec()
	if remaining <= 0 or (cancelled.is_valid() and cancelled.call()):
		var expired := Result.failure("RECOVERY_DEADLINE_MISSED", "HTTP request budget expired or was cancelled", 504)
		expired.error._deadline_msec = int(options.deadline_msec)
		expired.error._local_deadline_missed = true
		return expired
	_sequence += 1
	var request_id := "%d-%d" % [get_instance_id(), _sequence]
	var operation := Pending.new()
	_pending[request_id] = {"operation": operation, "transport": _transport}
	var diagnostic := _entry_probe(path)
	if diagnostic != null:
		_pending[request_id]["entry_probe"] = diagnostic
		diagnostic.mark("dispatch", {"http_request_id": request_id})
	var request_base_url := str(options.get("base_url", base_url)).trim_suffix("/")
	if pre_entry_diagnostics != null:
		_pending[request_id]["pre_entry"] = pre_entry_diagnostics.begin_request(path, request_base_url + path, request_id)
	var on_dispatch: Variant = options.get("on_dispatch")
	if on_dispatch is Callable and on_dispatch.is_valid():
		on_dispatch.call()
	var url := request_base_url + path
	if not (offer.is_valid() and _try_upload(offer, method, url, headers, body, request_id, options)):
		_perform_request(method, url, headers, body, float(remaining) / 1000.0, request_id, options)
		_watch_request(weakref(self), get_tree(), request_id, options)
	if operation.result == null:
		await operation.finished
	return operation.result

# Resolve the managed-host policy first. Only our own unrestricted native
# transport can hand off, and only before a single byte has been submitted.
func _try_upload(offer: Callable, method: int, url: String, headers: PackedStringArray,
		body: PackedByteArray, request_id: String, options: Dictionary) -> bool:
	if not _owns_transport or _managed_bound or OS.has_feature("web") or _transport.get_script() != HttpTransport \
			or not _transport.is_inside_tree() or _transport._closed or _transport.response_body_limit != -1 \
			or method != HTTPClient.METHOD_POST or options.get("max_redirects") != 0 or options.has("cancelled"):
		return false
	var job := Upload.new()
	job.destination = NativeSession.target(url)
	if job.destination.is_empty(): return false
	job.headers = headers
	job.body = body
	job.deadline_ms = options.deadline_msec
	if not offer.call(job):
		# A supported direct upload was declined before any network I/O.
		# Only the telemetry queue may reschedule this body.
		var declined := Result.failure("REQUEST_CANCELLED", "Background upload slot unavailable", 409)
		declined.error._failure_stage = "upload_not_started"
		_finish(request_id, declined)
		return true
	_pending[request_id].transport = job
	job.finished.connect(_receive_upload.bind(request_id, job.deadline_ms), CONNECT_ONE_SHOT)
	return true

func _receive_upload(response: Dictionary, request_id: String, deadline: int) -> void:
	if not _pending.has(request_id): return
	if _pending[request_id].transport.cancel_requested:
		_finish(request_id, Result.failure("REQUEST_CANCELLED", "HTTP request was cancelled", 409))
		return
	# The worker enforces the deadline even during a stalled frame. Recheck at
	# delivery so a late success cannot win the race with the protocol deadline.
	if Time.get_ticks_msec() >= deadline:
		_watch_request(weakref(self), get_tree(), request_id, {"deadline_msec": deadline})
		return
	_receive_response(response, request_id, {"deadline_msec": deadline}, true)

static func _watch_request(source: WeakRef, tree: SceneTree, request_id: String, options: Dictionary) -> void:
	var cancelled: Callable = options.get("cancelled", Callable())
	var deadline := _option_int(options, "deadline_msec", 0)
	var previous_check := Time.get_ticks_msec()
	var max_processing_gap := 0
	while source.get_ref() != null:
		var client: PlatformClient = source.get_ref()
		if not client._pending.has(request_id):
			return
		var cancelled_raw: Variant = cancelled.call() if cancelled.is_valid() else false
		var caller_cancelled: bool = cancelled_raw is bool and cancelled_raw
		var now := Time.get_ticks_msec()
		var processing_gap := now - previous_check
		max_processing_gap = maxi(max_processing_gap, processing_gap)
		previous_check = now
		var expired := deadline > 0 and now >= deadline
		if caller_cancelled or expired:
			var transport: Variant = client._pending[request_id].transport
			var details: Dictionary = {}
			# This is local scheduler evidence, independent of remote status and
			# logging. The lifecycle/read owner alone decides whether to restart.
			if expired and not caller_cancelled:
				details["local_processing_gap_msec"] = max_processing_gap
			if expired and not caller_cancelled and transport.has_method("is_web_request_undispatched") and transport.is_web_request_undispatched(request_id):
				details["web_request_not_dispatched"] = true
			if transport.has_method("set_cancel_reason"):
				transport.set_cancel_reason(request_id, "caller_cancelled" if caller_cancelled else "deadline_exceeded")
			var timed_out := Result.failure("REQUEST_CANCELLED" if caller_cancelled else "RECOVERY_DEADLINE_MISSED", "HTTP request was cancelled or exceeded its recovery window", 504, details)
			timed_out.error._deadline_msec = deadline
			timed_out.error._local_deadline_missed = not caller_cancelled
			client._finish(request_id, timed_out)
			transport.cancel_request(request_id)
			return
		await tree.process_frame

func _perform_request(method: int, url: String, headers: PackedStringArray, body: PackedByteArray, timeout: float, request_id: String, options: Dictionary) -> void:
	var response: Dictionary
	if options.has("max_redirects") and _transport is HttpTransport:
		response = await _transport.request(method, url, headers, body, timeout, request_id, clampi(int(options.max_redirects), 0, 8))
	else:
		# Existing external byte adapters retain their six-argument contract.
		response = await _transport.request(method, url, headers, body, timeout, request_id)
	if not _pending.has(request_id):
		return
	# The protocol watchdog owns caller deadline/cancellation results. A transport
	# callback can arrive before that frame's watchdog and must not replace them
	# with a transport error (or publish a late success).
	var cancelled: Callable = options.get("cancelled", Callable())
	if Time.get_ticks_msec() >= int(options.deadline_msec) or (cancelled.is_valid() and cancelled.call()):
		return
	_receive_response(response, request_id, options, false)

func _receive_response(response: Dictionary, request_id: String, options: Dictionary, decoded: bool) -> void:
	var diagnostic: RefCounted = _pending[request_id].get("entry_probe")
	var pre_entry: RefCounted = _pending[request_id].get("pre_entry")
	var diagnostic_decode_started := Time.get_ticks_usec()
	if pre_entry != null: pre_entry.probe.mark("transport_callback", {"http_status": int(response.get("status_code", 0))})
	if diagnostic != null: diagnostic.mark("transport_callback", {"http_status": int(response.get("status_code", 0))})
	var result: SdkDataResult
	if not response.get("ok", false):
		var details: Dictionary = {}
		if response.has("transport_result"):
			details["transport_result"] = response.transport_result
		result = Result.failure(str(response.get("error", "HTTP_REQUEST_FAILED")), "HTTP request failed or was cancelled", int(response.get("status_code", 0)), details)
	else:
		var parsed: Variant = response.get("parsed") if decoded else _decode_json(response.get("body", PackedByteArray()))
		if pre_entry != null: pre_entry_diagnostics.decoded(pre_entry, parsed)
		if parsed is Dictionary:
			result = Codec.normalize_response(parsed, int(response.get("status_code", 0)))
		else:
			result = Result.failure("INVALID_RESPONSE", "Server returned invalid JSON", int(response.get("status_code", 0)))
			# A wire error may have the same code. Only a local decoder can set this stage.
			result.error._failure_stage = "http_response_decode"
		# Unwrapped responses can fail later during domain validation.
		if result.trace_id.is_empty() and parsed is Dictionary:
			var trace: Variant = parsed.get("trace_id")
			if SdkError._valid_response_trace(trace):
				result._origin_trace_id = trace
	if result.error != null:
		var delay := RetryAfter.from_headers(response.get("headers", []))
		if delay > 0:
			result.error._http_retry_after_ms = delay
			result.error.details["retry_after_ms"] = delay
		var observed_status := int(response.get("status_code", 0))
		if observed_status > 0:
			result.error._origin_http_status = observed_status
		result.error._deadline_msec = _option_int(options, "deadline_msec", 0)
		if not response.get("ok", false) and response.has("transport_result") and response.transport_result is int:
			result.error._transport_result = int(response.transport_result)
	# Only the local watchdog/transport may attest that nothing was submitted.
	if result.error != null:
		result.error.details.erase("web_request_not_dispatched")
		result.error.details.erase("local_processing_gap_msec")
	if diagnostic != null:
		diagnostic.bind(result.data)
		diagnostic.mark("decoded", {"http_status": result.status_code, "decode_us": Time.get_ticks_usec()-diagnostic_decode_started})
	if pre_entry != null: pre_entry.probe.mark("decoded", {"http_status": result.status_code, "decode_us": Time.get_ticks_usec()-diagnostic_decode_started})
	var on_response_headers: Variant = options.get("on_response_headers")
	if on_response_headers is Callable and on_response_headers.is_valid():
		on_response_headers.call(response.get("headers", []) if response.get("ok", false) else [])
	_finish(request_id, result)

static func _option_bool(options: Dictionary, key: String, fallback: bool) -> bool:
	var raw: Variant = options.get(key, fallback)
	return raw if raw is bool else fallback

static func _option_int(options: Dictionary, key: String, fallback: int = 0) -> int:
	var raw: Variant = options.get(key, fallback)
	return int(raw) if raw is int else fallback

static func _option_float(options: Dictionary, key: String, fallback: float) -> float:
	var raw: Variant = options.get(key, fallback)
	if (raw is int or raw is float) and is_finite(float(raw)):
		return float(raw)
	return fallback

# Fail malformed JSON without engine parser errors. Raw NUL could truncate
# byte-to-string conversion before the parser sees the remaining bytes.
static func _decode_json(bytes: PackedByteArray) -> Variant:
	if not _valid_response_utf8(bytes): return null
	var decoder := JSON.new()
	return decoder.data if decoder.parse(bytes.get_string_from_utf8()) == OK else null

static func _valid_response_utf8(bytes: PackedByteArray) -> bool:
	if bytes.has(0): return false
	var offset := 0
	while offset < bytes.size():
		# Bounded matches avoid regex engine limits for large valid responses.
		# Include up to three continuation bytes so a scalar never straddles chunks.
		var end := mini(offset + 16384, bytes.size())
		var continued := 0
		while end < bytes.size() and bytes[end] >= 0x80 and bytes[end] <= 0xbf and continued < 3:
			end += 1
			continued += 1
		if _response_utf8.search(bytes.slice(offset, end).get_string_from_ascii()) == null:
			return false
		offset = end
	return true

func _finish(request_id: String, result: SdkDataResult) -> void:
	if not _pending.has(request_id):
		return
	var operation: RefCounted = _pending[request_id].operation
	var diagnostic: RefCounted = _pending[request_id].get("entry_probe")
	if diagnostic != null: diagnostic.finish("ok" if result.ok else "failed", EntryProbe.result_metrics(result))
	if pre_entry_diagnostics != null:
		pre_entry_diagnostics.finish_request(_pending[request_id].get("pre_entry"), "ok" if result.ok else EntryProbe.result_failure_reason(result), result.status_code)
	_pending.erase(request_id)
	operation.complete(result)
	request_finished.emit(result.copy())

func _entry_probe(path: String) -> RefCounted:
	var pattern := RegEx.new()
	pattern.compile("^/v1/game-sessions/([^/?]+)(?:/(connection-grants|signaling-capabilities))?$")
	var found := pattern.search(path.get_slice("?", 0))
	if found == null: return null
	var operation: String = {"": "runtime_status", "connection-grants": "connection_grant", "signaling-capabilities": "signaling_capability"}[found.get_string(2)]
	return EntryProbe.new(operation, {"game_session_id": found.get_string(1).uri_decode()}, entry_telemetry.get_ref() if entry_telemetry != null else null)

func _observe_entry_request(request_id: String, request: HTTPRequest) -> void:
	var diagnostic: RefCounted = _pending.get(request_id, {}).get("entry_probe")
	if diagnostic != null: diagnostic.attach(request)
	var pre_entry: RefCounted = _pending.get(request_id, {}).get("pre_entry")
	if pre_entry != null: pre_entry.probe.attach(request)

func cancel_all() -> void:
	for request_id in _pending.keys():
		if not _pending.has(request_id):
			continue
		var transport: Variant = _pending[request_id].transport
		# Keep the single upload lease until the socket has actually stopped.
		# A closing node must settle its awaiters before it leaves the tree.
		if transport is Upload:
			transport.cancel_request(request_id)
			if _closed: _finish(request_id, Result.failure("REQUEST_CANCELLED", "HTTP request was cancelled", 409))
			continue
		if transport.has_method("set_cancel_reason"):
			transport.set_cancel_reason(request_id, "client_cancelled")
		_finish(request_id, Result.failure("REQUEST_CANCELLED", "HTTP request was cancelled", 409))
		transport.cancel_request(request_id)

func close() -> void:
	_closed = true
	if pre_entry_diagnostics != null: pre_entry_diagnostics.cancel_current()
	cancel_all()
	if _owns_transport and is_instance_valid(_transport):
		_transport.close()

func _exit_tree() -> void:
	close()

func websocket_url(path: String, query: Dictionary = {}, endpoint_base_url: String = "") -> String:
	var endpoint := base_url if endpoint_base_url.is_empty() else endpoint_base_url
	var scheme := "wss" if endpoint.begins_with("https://") else "ws"
	var url := "%s://%s%s" % [scheme, endpoint.trim_prefix("http://").trim_prefix("https://"), path]
	var pairs: Array[String] = []
	for key in query:
		if str(query[key]) != "":
			pairs.append("%s=%s" % [str(key).uri_encode(), str(query[key]).uri_encode()])
	return url if pairs.is_empty() else "%s?%s" % [url, "&".join(pairs)]
