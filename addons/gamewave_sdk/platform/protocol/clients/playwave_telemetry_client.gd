class_name PlaywaveTelemetryClient
extends RefCounted

const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
# Default ingest request limit; the wrapper and all event separators count.
const _MAX_BATCH_JSON_BYTES := 1024 * 1024
const EnvelopeCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/telemetry_envelope_codec.gd")

var _client: PlatformClient
## The host this provider uploads to. Empty means the control plane (`base_url`),
## and the host also selects the credential order: a separate telemetry host is
## authenticated with the host's identity credential, the control plane with its
## own ingest token. Two providers can therefore share one client and still talk
## to different hosts with different credentials.
var host_url := ""
var endpoint := "/v1/telemetry/batch"
var request_timeout_seconds := 5.0
## Explicit credential override. Empty means "use whatever the client holds".
var token_override := ""
## Set when the separate telemetry host rejected the host's identity credential:
## the next attempt falls back to the control-plane credentials instead of
## stalling the queue behind a credential that host will never accept. It lives on
## the provider, so a session renewal that rebuilds the provider retries the
## identity credential once.
var _identity_credential_rejected := false
var _mobile_log := false
var _include_runtime_versions := false
# Single-use request timeout cap supplied by PlatformTelemetry for best-effort
# direct background uploads during host_exit. Always consumed before awaiting.
var _next_timeout_override_seconds := 0.0


func _init(client: PlatformClient = null) -> void:
	_client = client


func configure(options: Dictionary = {}) -> void:
	if options.has("mobile_log"):
		_mobile_log = options["mobile_log"] == true
	if options.has("include_runtime_versions"):
		_include_runtime_versions = options["include_runtime_versions"] == true
	if _mobile_log or _include_runtime_versions: EnvelopeCodec.prepare_mobile_log()
	if options.has("host_url"):
		host_url = str(options["host_url"]).trim_suffix("/")
	if options.has("endpoint"):
		endpoint = str(options["endpoint"])
	if options.has("request_timeout_seconds"):
		request_timeout_seconds = maxf(0.1, float(options["request_timeout_seconds"]))
	if options.has("token"):
		token_override = str(options["token"]).strip_edges()


## Internal format selection for the separate Collector HTTP destination.
func uses_mobile_log() -> bool:
	return _mobile_log and is_instance_valid(_client) and _uses_separate_host()


## Internal optional metadata stays separate from extensible game payloads.
func uses_runtime_versions() -> bool:
	return _include_runtime_versions and is_instance_valid(_client) and _uses_separate_host()


## Preference order: explicit override, the dedicated ingest token, then the
## realtime token — the ingest endpoint accepts the latter when it carries
## telemetry:write, so a host-provided realtime session still uploads.
##
## A separate telemetry host (`telemetry_base_url`) is a different service with a
## different trust root: it introspects the host's identity credential at the
## account service and rejects the control-plane ingest token. There the host's
## identity token comes before the control-plane credentials.
func resolve_token() -> String:
	if not token_override.is_empty():
		return token_override
	if not is_instance_valid(_client):
		return ""
	var ingest := _client.telemetry_ingest_token.strip_edges()
	if not _uses_separate_host():
		return ingest if not ingest.is_empty() else _client.realtime_access_token.strip_edges()
	if _client.telemetry_ingest_token_host_supplied and not ingest.is_empty():
		return ingest
	if _uses_identity_credential():
		return _client.identity_access_token.strip_edges()
	return ingest if not ingest.is_empty() else _client.realtime_access_token.strip_edges()


## A separate telemetry host is a different service: the control-plane ingest
## token is only valid at the control plane's own endpoint. A provider pointed at
## the platform URL itself therefore keeps the control-plane credential order.
func _uses_separate_host() -> bool:
	var target := _target_url()
	return target != "" and target != _client.base_url


## The host this provider targets: the explicitly configured one, otherwise the
## client's telemetry host, otherwise the control plane. An explicit host is what
## lets two providers share one client and still split the destinations.
func _target_url() -> String:
	if not is_instance_valid(_client):
		return host_url
	if host_url != "":
		return host_url
	return _client.telemetry_base_url if _client.telemetry_base_url != "" else _client.base_url


func _uses_identity_credential() -> bool:
	if _identity_credential_rejected or not _uses_separate_host():
		return false
	return not _client.identity_access_token.strip_edges().is_empty()


## True when uploads authenticate with a credential the host owns instead of the
## session credentials the SDK rotates: an explicit override, a host-injected
## ingest credential, or the host's identity credential on a separate telemetry
## host. Re-issuing the realtime session cannot refresh any of them, so a 401 must
## not be read as "the session expired" (see
## lifecycle_manager._on_telemetry_auth_required).
func uses_host_supplied_credential() -> bool:
	if not token_override.is_empty():
		return true
	if not is_instance_valid(_client):
		return false
	# A host that mints the session itself can hand the ingest credential over the
	# same way; that credential is host-owned too.
	if _client.telemetry_ingest_token_host_supplied and not _client.telemetry_ingest_token.strip_edges().is_empty():
		return true
	# A separate telemetry host is authenticated with the host's identity
	# credential whenever the host did not inject an ingest credential of its own.
	return _uses_identity_credential()


# Internal wire-size planning. Queue ownership and retries stay in the service.
static func _bounded_batch_prefix_count(events: Array[Dictionary]) -> int:
	var count := 0
	var size := 13 # {"events":[]}
	for event: Dictionary in events:
		var added := JSON.stringify(event).to_utf8_buffer().size() + (1 if count > 0 else 0)
		if count > 0 and size + added > _MAX_BATCH_JSON_BYTES: break
		count += 1
		size += added
		# Isolate an already oversized event so it cannot poison its neighbours.
		if size > _MAX_BATCH_JSON_BYTES: break
	return count


func submit_batch(events: Array) -> SdkDataResult:
	return await _submit_batch(events)


## Internal prepared-envelope path. Ownership and size admission stay with Telemetry.
func submit_encoded_batch(events: Array, encoded_json: String) -> SdkDataResult:
	return await _submit_batch(events, encoded_json)


# Only the built-in provider and client consume the prepared body exclusively.
# Subclasses and custom adapters can inspect or mutate their detached payload.
func _accepts_body_only() -> bool:
	return get_script() == PlaywaveTelemetryClient and is_instance_valid(_client) and _client.get_script() == PlatformClient


func _submit_prepared(count: int, body: PackedByteArray, offer := Callable(), business := false) -> SdkDataResult:
	if count <= 0 or body.is_empty():
		return Result.failure("INVALID_ARGUMENT", "Missing prepared telemetry body", 400)
	return await _send_telemetry([], "", count, offer, business, body)


func _submit_batch(events: Array, encoded_json := "") -> SdkDataResult:
	var business: bool = not events.is_empty() and events[0] is Dictionary and events[0].get("event_name") == "gamewave.biz_event_v1"
	return await _send_telemetry(events, encoded_json, 0, Callable(), business)


func _send_telemetry(events: Array, encoded_json: String, prepared_count: int, offer := Callable(), business := false,
		prepared_body := PackedByteArray()) -> SdkDataResult:
	var timeout_override := _next_timeout_override_seconds
	_next_timeout_override_seconds = 0.0
	if not is_instance_valid(_client):
		return Result.failure("TELEMETRY_CLIENT_UNAVAILABLE", "Telemetry HTTP client is unavailable", 503)
	if events.is_empty() and prepared_count == 0:
		return Result.success({"accepted": 0, "rejected": 0, "duplicates": 0})
	var identity_used := _uses_identity_credential()
	var token := resolve_token()
	var host_business := business and _client._has_host_telemetry_port() and _target_url() == _client.telemetry_base_url
	if token.is_empty() and not _client.has_realtime_auth() and not host_business:
		# Temporary while the game authenticates: callers keep the batch queued.
		return Result.failure("TELEMETRY_AUTH_REQUIRED", "Telemetry upload credentials are not ready yet", 401)
	var effective_timeout := minf(request_timeout_seconds, maxf(0.1, timeout_override)) if timeout_override > 0.0 else request_timeout_seconds
	var request_options := {
		"base_url": _target_url(), "auth_token": token, "use_realtime_auth": false,
		"max_redirects": 0, "timeout_seconds": effective_timeout,
	}
	if prepared_count > 0:
		request_options["encoded_body"] = prepared_body
	elif encoded_json.is_empty() and (uses_mobile_log() or uses_runtime_versions()):
		var parts := PackedStringArray()
		for event: Dictionary in events:
			parts.append(EnvelopeCodec.encode_event(event, uses_mobile_log(), uses_runtime_versions()))
		encoded_json = EnvelopeCodec.encode_batch(parts)
	if not encoded_json.is_empty(): request_options["encoded_json"] = encoded_json
	var result: SdkDataResult
	if prepared_count > 0 and offer.is_valid() and _accepts_body_only():
		result = await _client._request(HTTPClient.METHOD_POST, endpoint, null, request_options, offer)
	else:
		result = await _client.request(HTTPClient.METHOD_POST, endpoint,
			null if prepared_count > 0 else {"events": events}, request_options)
	var status := int(result.status_code)
	var redirect_limit := not result.ok and int(result.error.details.get("transport_result", -1)) == HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED
	if (status >= 300 and status < 400) or redirect_limit:
		return Result.failure("TELEMETRY_REDIRECT_REJECTED", "Telemetry requires a final endpoint; redirects are not followed", status)
	if not business and identity_used and int(result.status_code) == 401:
		# The separate host does not accept the host's identity credential: fall
		# back to the control-plane credentials on the next attempt rather than
		# retrying a credential that this host will keep rejecting.
		_identity_credential_rejected = true
	if not result.ok:
		return result
	var data: Dictionary = result.data
	if not data.has("accepted") or not data.has("rejected") or not data.has("duplicates"):
		return Result.failure("INVALID_RESPONSE", "Telemetry batch response is missing the accepted/rejected/duplicates counts", 502)
	if not EnvelopeCodec.valid_batch_counts(data, prepared_count if prepared_count > 0 else events.size()):
		return Result.failure("INVALID_RESPONSE", "Invalid telemetry batch counts", 502)
	var receipt := {
		"accepted": int(data.get("accepted", 0)),
		"rejected": int(data.get("rejected", 0)),
		"duplicates": int(data.get("duplicates", 0)),
	}
	if data.get("handoff") is String and str(data.get("handoff")) == "persisted" and int(receipt.get("accepted", 0)) > 0:
		receipt["handoff"] = "persisted"
	return Result.success(receipt)
