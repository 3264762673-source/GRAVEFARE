extends RefCounted

## One bounded selection per initialization generation. Native clients prefer
## isolated WebRTC echoes or Agones UDP; HTTPS RTT is not a fallback.
## Authenticated returning-account affinity requires current directory membership.
## NETWORK_REGION_DIRECTORY_INVALID rejects malformed affinity metadata;
## NETWORK_REGION_UNAVAILABLE rejects a saved region absent from the directory.
## NETWORK_REGION_CANCELLED retires this initialization without selecting a World.
## NETWORK_REGION_PROTOCOL_UNSUPPORTED requires a supported regional backend;
## never replace its failure with an unqualified entry into another World.
## NETWORK_REGION_DIRECTORY_FAILED permits retrying the authenticated lookup.
## NETWORK_REGION_DIRECTORY_STALE rejects a proof exhausted before selection.
const LobbyCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/lobby_codec.gd")
const RetryAfter := preload("res://addons/gamewave_sdk/platform/contracts/common/retry_after.gd")
const Selection := preload("res://addons/gamewave_sdk/platform/contracts/common/network_region_selection.gd")
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const WebRTCProbe := preload("res://addons/gamewave_sdk/platform/core/lifecycle/native_region_probe.gd")
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const _UDP_STRAGGLER_GRACE_MSEC := 1500
const _WEBRTC_STRAGGLER_GRACE_MSEC := 2000
const _PROBE_CACHE_TTL_MSEC := 45000
const _PROBE_CACHE_MAX_ENTRIES := 16
const _LOCAL_SYNTHETIC_ERROR_CODES := [
	"CLIENT_CLOSED", "REQUEST_CANCELLED", "AUTH_CANCELLED",
	"RECOVERY_DEADLINE_MISSED", "TRANSPORT_CLOSED", "REQUEST_START_FAILED",
]

## Internal short-TTL observation cache entry for automatic region selection.
## Never stores directory_token or reusable authorization proofs.
class _ProbeCacheEntry extends RefCounted:
	var client_id: int
	var region_id: String
	var version: String
	var expires_msec: int
	var expires_unix: float

static var _probe_cache: Dictionary = {}
static var _tracked_clients: Dictionary = {}

## Internal helper that clears cached automatic probe observations for one client or all clients.
static func clear_probe_cache(client: PlatformClient = null) -> void:
	if client == null:
		_probe_cache.clear()
		_tracked_clients.clear()
		return
	_evict_client_cache(client.get_instance_id())

static func _evict_client_cache(client_id: int) -> void:
	for key: String in _probe_cache.keys():
		var entry: _ProbeCacheEntry = _probe_cache.get(key)
		if entry == null or entry.client_id == client_id or not is_instance_id_valid(entry.client_id):
			_probe_cache.erase(key)

static func _prune_probe_cache(now_msec: int, now_unix: float) -> void:
	for key: String in _probe_cache.keys():
		var entry: _ProbeCacheEntry = _probe_cache.get(key)
		if entry == null or not is_instance_id_valid(entry.client_id) or now_msec >= entry.expires_msec or now_unix >= entry.expires_unix:
			_probe_cache.erase(key)

static func _probe_cache_key(client: PlatformClient, game_id: String, release_id: String, use_webrtc: bool, directory_version: String) -> String:
	var auth_gen := int(client.realtime_auth_generation.call()) if client.realtime_auth_generation.is_valid() else -1
	var identity_gen := str(client.telemetry_identity_generation.call()) if client.telemetry_identity_generation.is_valid() else ""
	var origin := client.base_url.trim_suffix("/")
	var transport := "webrtc" if use_webrtc else "udp"
	return JSON.stringify([client.get_instance_id(), origin, auth_gen, identity_gen, game_id, release_id, transport, directory_version])

static func _read_probe_cache(key: String, directory_version: String, proof_expires: int, ids: Array[String], endpoints: Array[Endpoint]) -> String:
	var now_msec := Time.get_ticks_msec()
	var now_unix := Time.get_unix_time_from_system()
	_prune_probe_cache(now_msec, now_unix)
	var entry: _ProbeCacheEntry = _probe_cache.get(key)
	if entry == null: return ""
	if entry.version != directory_version or now_msec >= proof_expires or entry.region_id not in ids:
		_probe_cache.erase(key)
		return ""
	var has_endpoint := false
	for endpoint in endpoints:
		if endpoint.region == entry.region_id:
			has_endpoint = true
			break
	if not has_endpoint:
		_probe_cache.erase(key)
		return ""
	return entry.region_id

static func _write_probe_cache(client: PlatformClient, key: String, directory_version: String, region_id: String, proof_expires: int) -> void:
	var now_msec := Time.get_ticks_msec()
	var now_unix := Time.get_unix_time_from_system()
	_prune_probe_cache(now_msec, now_unix)
	var expires_msec := mini(now_msec + _PROBE_CACHE_TTL_MSEC, proof_expires)
	if expires_msec <= now_msec: return
	if _probe_cache.size() >= _PROBE_CACHE_MAX_ENTRIES and not _probe_cache.has(key):
		var oldest_key := ""
		var oldest_expiry := 9223372036854775807
		for existing_key: String in _probe_cache.keys():
			var existing: _ProbeCacheEntry = _probe_cache[existing_key]
			if existing.expires_msec < oldest_expiry:
				oldest_expiry = existing.expires_msec
				oldest_key = existing_key
		if not oldest_key.is_empty():
			_probe_cache.erase(oldest_key)
	var client_id := client.get_instance_id()
	var entry := _ProbeCacheEntry.new()
	entry.client_id = client_id
	entry.region_id = region_id
	entry.version = directory_version
	entry.expires_msec = expires_msec
	entry.expires_unix = now_unix + float(expires_msec - now_msec) / 1000.0
	_probe_cache[key] = entry
	if client.is_inside_tree() and not _tracked_clients.has(client_id):
		_tracked_clients[client_id] = true
		client.tree_exiting.connect(func() -> void:
			_tracked_clients.erase(client_id)
			_evict_client_cache(client_id)
		, CONNECT_ONE_SHOT)

static func _is_terminal_probe_error(issue: SdkError, status_code: int) -> bool:
	if issue == null: return false
	return status_code in [401, 403] or issue.code == "NETWORK_REGION_DIRECTORY_INVALID"

class Outcome extends SdkResult:
	var selection: NetworkRegionSelection
	func _init(value: NetworkRegionSelection = null, issue: SdkError = null, failure_status: int = 503) -> void:
		super(200 if issue == null else failure_status, issue)
		selection = value

class Endpoint extends RefCounted:
	var region: String
	var udp := PacketPeerUDP.new()
	var address := ""
	var port := 0
	var samples: Array[float] = []
	var done := false
	var score := INF
	var webrtc: WebRTCProbe.Point

func select(client: PlatformClient, game_id: String, release_id: String, context: Dictionary, cancelled: Callable, initial_profile: Variant = null, realtime_session_id: String = "", deadline_msec: int = 0) -> Outcome:
	var required: bool
	var source := "login"
	var profile_data: Dictionary = {}
	if initial_profile is Dictionary and initial_profile.get("version") == 1 and initial_profile.get("game_id") == game_id and initial_profile.get("release_id") == release_id and initial_profile.get("network_region_selection_required") is bool and (not initial_profile.network_region_selection_required or context.has("network_region_id") or initial_profile.get("player_world_preferred") is bool):
		profile_data = initial_profile
		required = initial_profile.network_region_selection_required
	else:
		source = "profile_http"
		var profile_requested_at := Time.get_ticks_msec()
		var profile_deadline := profile_requested_at + int(client.request_timeout_seconds * 1000.0)
		if deadline_msec > 0:
			profile_deadline = mini(profile_deadline, deadline_msec)
		var profile_options := {"cancelled": cancelled}
		if deadline_msec > 0:
			profile_options["deadline_msec"] = profile_deadline
		var profile := await client.request(HTTPClient.METHOD_GET, "/v1/games/%s/multiplayer-profile?release_id=%s" % [game_id.uri_encode(), release_id.uri_encode()], null, profile_options)
		if cancelled.call(): return _failure("NETWORK_REGION_CANCELLED", "network_region_profile")
		if not profile.ok:
			var profile_error := LobbyCodec.profile_result(profile).error.copy()
			profile_error._failure_stage = "network_region_profile"
			var profile_status := _observed_http_status(profile)
			if profile_status > 0:
				profile_error._origin_http_status = profile_status
			if profile_error._deadline_msec <= 0:
				profile_error._deadline_msec = profile_deadline
			return Outcome.new(null, profile_error, profile.status_code)
		profile_data = profile.data
		required = profile_data.get("network_region_selection_required", false) == true
	if cancelled.call(): return _failure("NETWORK_REGION_CANCELLED")
	SdkLog.event(SdkLog.Level.INFO, "entry", {"event": "world_region_profile_source", "game_id": game_id, "release_id": release_id, "source": source, "selection_required": required})
	if not required:
		return _failure("NETWORK_REGION_PROTOCOL_UNSUPPORTED") if context.has("network_region_id") else Outcome.new()
	# Returning accounts keep the authenticated World's region. Latency selection
	# is only for a new account; an explicit trusted host launch stays authoritative.
	var has_host_region := context.has("network_region_id")
	var preferred_region := ""
	if not has_host_region and profile_data.get("player_world_preferred", false) == true:
		if profile_data.get("game_id") != game_id or profile_data.get("release_id") != release_id or not profile_data.get("default_network_region_id") is String or profile_data.default_network_region_id.is_empty():
			return _failure("NETWORK_REGION_DIRECTORY_INVALID")
		preferred_region = profile_data.default_network_region_id
	var data: Dictionary = {}
	var selected := str(context.get("network_region_id", ""))
	var proof_expires := 0
	var directory_source := "directory_http"
	var discover_webrtc := not has_host_region and preferred_region.is_empty() and WebRTCProbe.available()
	if (source == "login" and not realtime_session_id.is_empty()
		and initial_profile.get("realtime_session_id") == realtime_session_id
		and initial_profile.get("_directory_expires_msec") is int
		and initial_profile._directory_expires_msec > Time.get_ticks_msec() + 5000
		and initial_profile.get("_directory_expires_unix") is float
		and initial_profile._directory_expires_unix > Time.get_unix_time_from_system() + 5.0
		and initial_profile.get("network_region_directory") is Dictionary):
		var inline: Dictionary = initial_profile.network_region_directory
		# Older MPS may silently truncate the inline response. Automatic
		# selection needs the full candidate set; a bound target only needs
		# its own region (and the same directory version for a host launch).
		var target_region := selected if has_host_region else preferred_region
		var use_inline: bool = initial_profile.get("network_region_directory_complete", false) == true
		# Login hints from older servers omit WebRTC discovery. Only a fresh
		# directory can distinguish a legacy service from an offered WebRTC path.
		if discover_webrtc and inline.get("web_probe_transport") != "webrtc": use_inline = false
		if not target_region.is_empty() or has_host_region:
			use_inline = inline.get("regions") is Array and inline.regions.any(func(region: Variant) -> bool:
				return region is Dictionary and region.get("id") == target_region)
			if has_host_region:
				use_inline = use_inline and context.get("directory_version") == inline.get("directory_version")
		if use_inline:
			data = inline
			proof_expires = mini(initial_profile._directory_expires_msec, Time.get_ticks_msec() + int((initial_profile._directory_expires_unix - Time.get_unix_time_from_system()) * 1000.0))
			directory_source = "login"
	if data.is_empty():
		var requested_at := Time.get_ticks_msec()
		var directory_deadline := requested_at + int(client.request_timeout_seconds * 1000.0)
		if deadline_msec > 0:
			directory_deadline = mini(directory_deadline, deadline_msec)
		var directory_options := {"cancelled": cancelled, "include_webrtc_probes": discover_webrtc}
		if deadline_msec > 0:
			directory_options["deadline_msec"] = directory_deadline
		var directory := await client.read_network_region_directory(game_id, release_id, directory_options)
		if cancelled.call(): return _failure("NETWORK_REGION_CANCELLED", "network_region_directory")
		var observed_status := _observed_http_status(directory)
		# Old MPS compatibility is only allowed without an explicit regional launch.
		if observed_status == 404:
			return _directory_protocol_unsupported(directory, directory_deadline)
		var local_deadline_missed := not directory.ok and directory.error != null \
			and directory.error.code == "RECOVERY_DEADLINE_MISSED" \
			and directory.error._origin_http_status <= 0 \
			and (directory.error._local_deadline_missed or directory.status_code == 504)
		if local_deadline_missed:
			var timeout_error := directory.error.copy()
			timeout_error._failure_stage = "network_region_directory"
			if timeout_error._deadline_msec <= 0:
				timeout_error._deadline_msec = directory_deadline
			return Outcome.new(null, timeout_error, directory.status_code)
		if not directory.ok:
			return _directory_failure(game_id, release_id, directory, directory_deadline)
		data = directory.data
		proof_expires = requested_at + Selection._lifetime_msec(data)
	SdkLog.event(SdkLog.Level.INFO, "entry", {"event": "world_region_directory_source", "game_id": game_id, "release_id": release_id, "source": directory_source})
	if data.get("protocol_version") != 1 or not data.get("enabled") is bool: return _failure("NETWORK_REGION_DIRECTORY_INVALID")
	if not data.enabled:
		return _failure("NETWORK_REGION_UNAVAILABLE") if context.has("network_region_id") or not preferred_region.is_empty() else Outcome.new()
	var lifetime := Selection._lifetime_msec(data)
	if not data.get("directory_version") is String or data.directory_version.is_empty() or not data.get("directory_token") is String or data.directory_token.is_empty() or lifetime == 0 or not data.get("regions") is Array:
		return _failure("NETWORK_REGION_DIRECTORY_INVALID")
	if proof_expires <= Time.get_ticks_msec(): return _failure("NETWORK_REGION_DIRECTORY_STALE")
	var measure := not has_host_region and preferred_region.is_empty() and not OS.has_feature("web")
	var endpoints: Array[Endpoint] = []
	var ids: Array[String] = []
	var use_webrtc: bool = discover_webrtc and data.get("web_probe_transport") == "webrtc"
	for region: Variant in data.regions:
		if not region is Dictionary or not region.get("id") is String or region.id.is_empty() or region.id in ids:
			return _failure("NETWORK_REGION_DIRECTORY_INVALID")
		ids.append(region.id)
		if not measure: continue
		var use_udp: bool = not use_webrtc and not OS.has_feature("web") and region.has("udp_probe_endpoints")
		if use_webrtc:
			var points: Variant = region.get("webrtc_probe_endpoints", [])
			if not points is Array: return _failure("NETWORK_REGION_DIRECTORY_INVALID")
			var seen: Array[String] = []
			for target: Variant in points:
				if not target is Dictionary or not target.get("uid") is String or target.uid.is_empty() or target.uid.length() > 64 or target.uid in seen or not target.get("address") is String or not target.address.is_valid_ip_address() or not Fields.unsigned(target.get("udp_port"), 1024) or target.udp_port > 65535:
					return _failure("NETWORK_REGION_DIRECTORY_INVALID")
				seen.append(target.uid)
				var endpoint := Endpoint.new()
				endpoint.region = region.id
				endpoint.webrtc = WebRTCProbe.Point.new()
				endpoint.webrtc.region = region.id
				endpoint.webrtc.uid = target.uid
				endpoint.webrtc.address = target.address
				endpoint.webrtc.port = int(target.udp_port)
				endpoints.append(endpoint)
		if use_udp:
			if not region.udp_probe_endpoints is Array or region.udp_probe_endpoints.is_empty():
				return _failure("NETWORK_REGION_DIRECTORY_INVALID")
			for target: Variant in region.udp_probe_endpoints:
				if not target is Dictionary or not target.get("address") is String or not target.address.is_valid_ip_address():
					return _failure("NETWORK_REGION_DIRECTORY_INVALID")
				var port: Variant = target.get("port")
				if not (port is int or port is float) or port < 1 or port > 65535 or float(int(port)) != float(port):
					return _failure("NETWORK_REGION_DIRECTORY_INVALID")
				var endpoint := Endpoint.new()
				endpoint.region = region.id
				endpoint.address = target.address
				endpoint.port = int(port)
				endpoints.append(endpoint)
	if not selected.is_empty():
		# The fresh proof comes from SDK login or its authenticated directory GET;
		# host and game never share realtime credentials.
		if context.get("network_region_protocol_version") != 1 or context.get("directory_version") != data.directory_version or selected not in ids:
			return _failure("NETWORK_REGION_DIRECTORY_STALE")
	elif not preferred_region.is_empty():
		if preferred_region not in ids: return _failure("NETWORK_REGION_UNAVAILABLE")
		selected = preferred_region
	elif OS.has_feature("web"):
		return _failure("NETWORK_REGION_HOST_REQUIRED")
	else:
		if endpoints.is_empty(): return _failure("NETWORK_REGION_UNAVAILABLE")
		var cache_key := _probe_cache_key(client, game_id, release_id, use_webrtc, data.directory_version)
		var cached_region := _read_probe_cache(cache_key, data.directory_version, proof_expires, ids, endpoints)
		if not cached_region.is_empty():
			selected = cached_region
		else:
			# Control reads and measurements retain their independent deadlines.
			var deadline := Time.get_ticks_msec() + (15000 if use_webrtc else 5000)
			var grace_deadline := deadline
			var has_score := false
			for endpoint in endpoints:
				if use_webrtc:
					endpoint.webrtc.run(client, game_id, release_id, data, deadline, cancelled)
				else:
					_probe_udp(endpoint, client.get_tree(), deadline, cancelled)
			while not cancelled.call() and Time.get_ticks_msec() < grace_deadline:
				var complete := true
				for endpoint in endpoints:
					var endpoint_done: bool = endpoint.webrtc.done if use_webrtc else endpoint.done
					complete = complete and endpoint_done
					if not has_score:
						var current_score: float = endpoint.webrtc.score if use_webrtc else endpoint.score
						if current_score < INF:
							has_score = true
							var grace_msec := _WEBRTC_STRAGGLER_GRACE_MSEC if use_webrtc else _UDP_STRAGGLER_GRACE_MSEC
							grace_deadline = mini(deadline, Time.get_ticks_msec() + grace_msec)
				if complete: break
				await client.get_tree().process_frame
			var best := INF
			var terminal_error: SdkError
			var terminal_status := 503
			var probe_error: SdkError
			var probe_status := 503
			for endpoint in endpoints:
				endpoint.done = true
				endpoint.udp.close()
				if use_webrtc:
					endpoint.webrtc.close()
					if endpoint.webrtc.error != null:
						if _is_terminal_probe_error(endpoint.webrtc.error, endpoint.webrtc.status_code):
							if terminal_error == null:
								terminal_error = endpoint.webrtc.error
								terminal_status = endpoint.webrtc.status_code
						elif probe_error == null:
							probe_error = endpoint.webrtc.error
							probe_status = endpoint.webrtc.status_code
					endpoint.score = endpoint.webrtc.score
				if endpoint.score < best or (endpoint.score == best and endpoint.score != INF and endpoint.region < selected):
					best = endpoint.score
					selected = endpoint.region
			if not cancelled.call():
				if terminal_error != null:
					return Outcome.new(null, terminal_error, terminal_status)
				if selected.is_empty() and probe_error != null:
					return Outcome.new(null, probe_error, probe_status)
			if not cancelled.call() and not selected.is_empty() and best < INF and proof_expires > Time.get_ticks_msec():
				_write_probe_cache(client, cache_key, data.directory_version, selected, proof_expires)
	if cancelled.call(): return _failure("NETWORK_REGION_CANCELLED")
	if selected.is_empty(): return _failure("NETWORK_REGION_UNAVAILABLE")
	if proof_expires <= Time.get_ticks_msec(): return _failure("NETWORK_REGION_DIRECTORY_STALE")
	var selection := Selection.new()
	selection.game_id = game_id
	selection.release_id = release_id
	selection.id = selected
	selection.version = data.directory_version
	selection.token = data.directory_token
	selection._set_expiry(proof_expires, lifetime)
	return Outcome.new(selection)

static func _probe_udp(endpoint: Endpoint, tree: SceneTree, total: int, cancelled: Callable) -> void:
	# A connected socket filters the source. Each attempt has a fresh, bounded
	# random challenge: stale, truncated or unrelated echoes cannot score.
	if endpoint.udp.connect_to_host(endpoint.address, endpoint.port) != OK:
		endpoint.done = true
		return
	var crypto := Crypto.new()
	for sample in 3:
		if sample == 2 and not endpoint.samples.is_empty(): break
		if endpoint.done or cancelled.call() or Time.get_ticks_msec() >= total: break
		var challenge := crypto.generate_random_bytes(32)
		if challenge.size() != 32: break
		var start := Time.get_ticks_msec()
		var deadline := mini(total, start + 1000)
		if endpoint.udp.put_packet(challenge) != OK: continue
		var received := false
		while not endpoint.done and not cancelled.call() and Time.get_ticks_msec() < deadline:
			for _packet in mini(endpoint.udp.get_available_packet_count(), 16):
				if endpoint.udp.get_packet() == challenge:
					received = true
					break
			if received:
				if sample > 0 and not endpoint.done and not cancelled.call() and Time.get_ticks_msec() < deadline:
					endpoint.samples.append(float(Time.get_ticks_msec() - start))
					endpoint.samples.sort()
					endpoint.score = endpoint.samples[0]
				break
			await tree.process_frame
	endpoint.udp.close()
	endpoint.done = true

static func _observed_http_status(result: SdkResult) -> int:
	if result == null: return 0
	if result.error != null and result.error._origin_http_status > 0:
		return result.error._origin_http_status
	if result.error != null and result.error.code in _LOCAL_SYNTHETIC_ERROR_CODES:
		return 0
	if result.status_code > 0:
		return result.status_code
	if result.error != null and result.error.http_status > 0:
		return result.error.http_status
	return 0

static func _directory_failure_kind(http_status: int, transport_result: int) -> String:
	if http_status in [401, 403]: return "denied"
	if http_status == 429: return "rate_limited"
	if http_status >= 500: return "service_unavailable"
	if http_status >= 400: return "client_error"
	if transport_result > 0 or http_status <= 0: return "transport_error"
	return "invalid_response"

static func _directory_protocol_unsupported(directory: SdkDataResult, directory_deadline: int) -> Outcome:
	var issue := SdkError.new("NETWORK_REGION_PROTOCOL_UNSUPPORTED", "Regional entry unavailable; retry selection")
	issue._failure_stage = "network_region_directory"
	issue._origin_http_status = 404
	issue._deadline_msec = directory.error._deadline_msec if directory.error != null and directory.error._deadline_msec > 0 else directory_deadline
	return Outcome.new(null, issue, 503)

static func _directory_failure(game_id: String, release_id: String, directory: SdkDataResult, directory_deadline: int) -> Outcome:
	var upstream_status := _observed_http_status(directory)
	var retry_after_ms := RetryAfter.from_result(directory)
	var details: Dictionary = {}
	if retry_after_ms > 0:
		details["retry_after_ms"] = retry_after_ms
	var issue := SdkError.new("NETWORK_REGION_DIRECTORY_FAILED", "Regional entry unavailable; retry selection", details)
	issue.http_status = upstream_status
	issue._failure_stage = "network_region_directory"
	issue._origin_http_status = upstream_status
	issue._http_retry_after_ms = retry_after_ms
	issue._deadline_msec = directory.error._deadline_msec if directory.error != null and directory.error._deadline_msec > 0 else directory_deadline
	if directory.error != null:
		if directory.error._transport_result >= 0:
			issue._transport_result = directory.error._transport_result
		elif directory.error.details.get("transport_result") is int:
			issue._transport_result = int(directory.error.details.transport_result)
	SdkLog.event(SdkLog.Level.WARN, "entry", {
		"event": "world_region_directory_failed",
		"game_id": game_id,
		"release_id": release_id,
		"stage": "network_region_directory",
		"failure_kind": _directory_failure_kind(upstream_status, issue._transport_result),
		"http_status": upstream_status,
		"retry_after_ms": retry_after_ms,
		"transport_result": issue._transport_result,
	})
	return Outcome.new(null, issue, upstream_status)

static func _deadline_failure(deadline_msec: int, stage := "network_region_directory") -> Outcome:
	var issue := SdkError.new("RECOVERY_DEADLINE_MISSED", "Regional selection budget expired")
	issue._failure_stage = stage
	issue._deadline_msec = deadline_msec
	issue._local_deadline_missed = true
	return Outcome.new(null, issue, 504)

static func _failure(code: String, stage := "") -> Outcome:
	var issue := SdkError.new(code, "Regional entry unavailable; retry selection")
	issue._failure_stage = stage
	return Outcome.new(null, issue)
