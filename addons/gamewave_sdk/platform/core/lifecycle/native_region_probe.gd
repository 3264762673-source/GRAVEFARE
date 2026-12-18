extends RefCounted
## Internal lifecycle coordinator for the Web host's isolated native echo peer.
## Each point owns one peer/channel; no gameplay transport or credential is shared.

static func available() -> bool:
	return not OS.has_feature("web") and ClassDB.class_exists("WebRTCLibPeerConnection")

## Internal bounded point observation. A closed point cannot publish a late score.
class Point extends RefCounted:
	var region: String
	var uid: String
	var address: String
	var port: int
	var done := false
	var score := INF
	var error: SdkError
	var status_code := 503
	var _peer: WebRTCPeerConnection
	var _channel: WebRTCDataChannel
	var _offer := ""

	func close() -> void:
		done = true
		if _channel != null: _channel.close()
		if _peer != null: _peer.close()
		_channel = null
		_peer = null

	func _description(kind: String, sdp: String) -> void:
		if done or kind != "offer": return
		if _peer.set_local_description(kind, sdp) == OK: _offer = sdp

	func _poll(tree: SceneTree, deadline: int, cancelled: Callable) -> void:
		while not done and Time.get_ticks_msec() < deadline and not cancelled.call():
			if _peer.poll() != OK or _peer.get_connection_state() in [WebRTCPeerConnection.STATE_FAILED, WebRTCPeerConnection.STATE_CLOSED]:
				break
			await tree.process_frame
		close()

	func run(client: PlatformClient, game_id: String, release_id: String, directory: Dictionary, deadline: int, cancelled: Callable) -> void:
		var tree := client.get_tree()
		var connect_deadline := mini(deadline, Time.get_ticks_msec() + 9000)
		# Instantiate our peer without changing the game's global default extension.
		_peer = ClassDB.instantiate(&"WebRTCLibPeerConnection") as WebRTCPeerConnection
		if _peer == null or _peer.initialize({"iceServers": []}) != OK:
			close()
			return
		_channel = _peer.create_data_channel("probe", {"ordered": false, "maxRetransmits": 0})
		if _channel == null:
			close()
			return
		_peer.session_description_created.connect(_description)
		if _peer.create_offer() != OK:
			close()
			return
		_poll(tree, deadline, cancelled)
		while not done and _offer.is_empty() and Time.get_ticks_msec() < connect_deadline:
			await tree.process_frame
		if done or _offer.is_empty():
			close()
			return
		var result := await client.request(HTTPClient.METHOD_POST,
			"/v1/network/probes/webrtc?game_id=%s&release_id=%s" % [game_id.uri_encode(), release_id.uri_encode()],
			{"network_region_id": region, "network_region_protocol_version": 1,
			"directory_version": directory.directory_version, "directory_token": directory.directory_token,
			"target_uid": uid, "sdp": _offer},
			{"deadline_msec": connect_deadline, "cancelled": func() -> bool: return done or cancelled.call()})
		if done: return
		if not result.ok:
			# Authorization/invalid targets are not latency observations. Transient
			# service failures may leave another independently measured point usable.
			if result.status_code >= 400 and result.status_code < 500 and result.status_code != 429:
				error = result.error
				status_code = result.status_code
			close()
			return
		var answer := result.data
		if answer.get("uid") != uid or answer.get("address") != address or answer.get("udp_port") != port or not answer.get("sdp") is String or not answer.sdp.begins_with("v=0") or answer.sdp.to_utf8_buffer().size() > 32768:
			error = SdkError.new("NETWORK_REGION_DIRECTORY_INVALID", "Regional probe answer does not match its target")
			close()
			return
		if Time.get_ticks_msec() >= connect_deadline or _peer.set_remote_description("answer", answer.sdp) != OK:
			close()
			return
		while not done and _channel.get_ready_state() == WebRTCDataChannel.STATE_CONNECTING and Time.get_ticks_msec() < connect_deadline:
			await tree.process_frame
		if done or Time.get_ticks_msec() >= connect_deadline or _channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN:
			close()
			return
		# Match the Web host: discard one warm-up, then measure one fresh echo.
		await _sample(tree, deadline)
		if done: return
		var measured := await _sample(tree, deadline)
		if measured == -1.0 and not done and _channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN:
			# A single measured timeout may retry on this same connection/budget.
			measured = await _sample(tree, deadline)
		if not done and measured >= 0.0: score = measured
		close()

	func _sample(tree: SceneTree, total: int) -> float:
		if done or _channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN: return -2.0
		var challenge := Crypto.new().generate_random_bytes(32)
		var started := Time.get_ticks_usec()
		var deadline := mini(total, Time.get_ticks_msec() + 2000)
		if challenge.size() != 32 or _channel.put_packet(challenge) != OK: return -2.0
		while not done and Time.get_ticks_msec() < deadline:
			for _packet in mini(_channel.get_available_packet_count(), 16):
				if _channel.get_packet() == challenge and Time.get_ticks_msec() < deadline:
					return float(Time.get_ticks_usec() - started) / 1000.0
			if _channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN: return -2.0
			await tree.process_frame
		return -1.0 if not done else -2.0
