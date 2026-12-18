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
const Selection := preload("res://addons/gamewave_sdk/platform/contracts/common/network_region_selection.gd")
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const WebRTCProbe := preload("res://addons/gamewave_sdk/platform/core/lifecycle/native_region_probe.gd")
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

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

func select(client: PlatformClient, game_id: String, release_id: String, context: Dictionary, cancelled: Callable, initial_profile: Variant = null, realtime_session_id: String = "") -> Outcome:
	var required: bool
	var source := "login"
	var profile_data: Dictionary = {}
	if initial_profile is Dictionary and initial_profile.get("version") == 1 and initial_profile.get("game_id") == game_id and initial_profile.get("release_id") == release_id and initial_profile.get("network_region_selection_required") is bool and (not initial_profile.network_region_selection_required or context.has("network_region_id") or initial_profile.get("player_world_preferred") is bool):
		profile_data = initial_profile
		required = initial_profile.network_region_selection_required
	else:
		source = "profile_http"
		var profile := await client.request(HTTPClient.METHOD_GET, "/v1/games/%s/multiplayer-profile?release_id=%s" % [game_id.uri_encode(), release_id.uri_encode()], null, {"cancelled": cancelled})
		if cancelled.call(): return _failure("NETWORK_REGION_CANCELLED")
		if not profile.ok: return Outcome.new(null, profile.error, profile.status_code)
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
		var directory := await client.read_network_region_directory(game_id, release_id, {"cancelled": cancelled, "include_webrtc_probes": discover_webrtc})
		if cancelled.call(): return _failure("NETWORK_REGION_CANCELLED")
		# Old MPS compatibility is only allowed without an explicit regional launch.
		if directory.status_code == 404: return _failure("NETWORK_REGION_PROTOCOL_UNSUPPORTED")
		if not directory.ok and directory.error != null and directory.error.code == "RECOVERY_DEADLINE_MISSED":
			return Outcome.new(null, directory.error, directory.status_code)
		if not directory.ok: return _failure("NETWORK_REGION_DIRECTORY_FAILED")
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
		# Control reads and measurements retain their independent deadlines.
		var deadline := Time.get_ticks_msec() + (15000 if use_webrtc else 5000)
		for endpoint in endpoints:
			if use_webrtc:
				endpoint.webrtc.run(client, game_id, release_id, data, deadline, cancelled)
			else:
				_probe_udp(endpoint, client.get_tree(), deadline, cancelled)
		while not cancelled.call() and Time.get_ticks_msec() < deadline:
			var complete := true
			for endpoint in endpoints: complete = complete and (endpoint.webrtc.done if use_webrtc else endpoint.done)
			if complete: break
			await client.get_tree().process_frame
		var best := INF
		var probe_error: SdkError
		var probe_status := 503
		for endpoint in endpoints:
			endpoint.udp.close()
			if use_webrtc:
				endpoint.webrtc.close()
				if endpoint.webrtc.error != null:
					probe_error = endpoint.webrtc.error
					probe_status = endpoint.webrtc.status_code
				endpoint.score = endpoint.webrtc.score
			if endpoint.score < best or (endpoint.score == best and endpoint.score != INF and endpoint.region < selected):
				best = endpoint.score
				selected = endpoint.region
		if probe_error != null and not cancelled.call(): return Outcome.new(null, probe_error, probe_status)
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
		if cancelled.call() or Time.get_ticks_msec() >= total: break
		var challenge := crypto.generate_random_bytes(32)
		if challenge.size() != 32: break
		var start := Time.get_ticks_msec()
		var deadline := mini(total, start + 1000)
		if endpoint.udp.put_packet(challenge) != OK: continue
		var received := false
		while not cancelled.call() and Time.get_ticks_msec() < deadline:
			for _packet in mini(endpoint.udp.get_available_packet_count(), 16):
				if endpoint.udp.get_packet() == challenge:
					received = true
					break
			if received:
				if sample > 0 and not cancelled.call() and Time.get_ticks_msec() < deadline:
					endpoint.samples.append(float(Time.get_ticks_msec() - start))
					endpoint.samples.sort()
					endpoint.score = endpoint.samples[0]
				break
			await tree.process_frame
	endpoint.udp.close()
	endpoint.done = true

static func _failure(code: String) -> Outcome:
	return Outcome.new(null, SdkError.new(code, "Regional entry unavailable; retry selection"))
