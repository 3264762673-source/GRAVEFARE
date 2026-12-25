extends WebRTCPeerConnectionExtension
## Internal compatibility peer for Godot's legacy channel lifetime option.
## The transport still owns one connection; channels and all operations delegate
## to the engine-selected implementation with SDK-owned unreliable expiry policy.
const LinkProbe := preload("./webrtc_link_probe.gd")
const InputAck := preload("./webrtc_input_ack.gd")
# Internal observation only: never drain channels or drive their polling here.
class ChannelObservation extends RefCounted:
	var channel: WebRTCDataChannel
	var label: String
	var peak_pending := 0
	var peak_buffered := 0

var _channel_observations: Array[ChannelObservation] = []
const MAX_OBSERVED_CHANNELS := 32

var _probe: RefCounted
var _inner: WebRTCPeerConnection
var _client := false
var _description_callback: Callable
var _candidate_callback: Callable
var _input_ack_callback: Callable
var _input_ack: InputAck
var _input_ack_offered := false
var _window_delivery := bool(ProjectSettings.get_setting("gamewave_sdk/delivery/enabled", true))

# Clients keep channel counters even when their local provider has the method.
# -1 means not selected/unsupported; -2 means a server query is unavailable.
func _native_send_queue_bytes() -> int:
	if _client: return -1
	if _inner == null: return -2
	if not _inner.has_method("get_sctp_pending_send_bytes"): return -1
	var inner := _inner
	var sample: Variant = inner.call("get_sctp_pending_send_bytes")
	return sample if _inner == inner and sample is int and sample >= 0 else -2

# Capability only; sampling and unavailable-query behavior remain in the byte query.
func _uses_native_send_queue() -> bool:
	return not _client and _inner != null and _inner.has_method("get_sctp_pending_send_bytes")

static func _connection_uses_native_queue(provider: WebRTCPeerConnection, server := false) -> bool:
	if not server or provider == null: return false
	if provider.has_method("_uses_native_send_queue"):
		return provider.call("_uses_native_send_queue") == true
	return provider.has_method("get_sctp_pending_send_bytes")

# Shared by admission and passive diagnostics on the connection's current owner.
static func _connection_send_queue_bytes(provider: WebRTCPeerConnection, server := false) -> int:
	if not server: return -1
	if provider == null: return -2
	if provider.has_method("_native_send_queue_bytes"):
		var sample: Variant = provider.call("_native_send_queue_bytes")
		if not sample is int: return -2
		return sample if sample >= 0 or sample == -1 else -2
	if provider.has_method("get_sctp_pending_send_bytes"):
		var sample: Variant = provider.call("get_sctp_pending_send_bytes")
		return sample if sample is int and sample >= 0 else -2
	return -1

# Wire observation, not a second queue or a cached admission decision.
static func _native_send_queue_snapshot(provider: WebRTCPeerConnection, server := false) -> Dictionary:
	var pending := _connection_send_queue_bytes(provider, server)
	var result := {
		"availability": "available" if pending >= 0 else ("unsupported" if pending == -1 else "unavailable"),
		"source": "get_sctp_pending_send_bytes",
		"scope": "connection_provider_staging_and_sctp_pending_excludes_current_flight",
		"pending_bytes": pending if pending >= 0 else null,
	}
	if not server: result["reason"] = "server_only"
	return result

# Query once per association on its current owner, after channel readiness.
# Stock providers retain their channel counters; supported failures block sends.
static func _send_buffered_bytes(rtc: WebRTCMultiplayerPeer, id: int) -> int:
	if not rtc.has_peer(id): return -2
	var view := rtc.get_peer(id)
	if not view.connected or view.channels.is_empty(): return -2
	for channel: WebRTCDataChannel in view.channels:
		if channel == null or channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN: return -2
	var pending := _connection_send_queue_bytes(view.connection, rtc.get_unique_id() == 1)
	if pending != -1: return pending
	var total := 0
	for channel: WebRTCDataChannel in view.channels:
		if channel.get_script() != null and not channel.has_method("_get_buffered_amount"): return -1
		var amount := channel.get_buffered_amount()
		if amount < 0: return -1
		total += amount
	return total

func _init(inner: WebRTCPeerConnection = null, client := false) -> void:
	_inner = inner
	_client = client
	if _inner == null: return
	# Static callbacks hold a weak owner, so the inner peer cannot retain us.
	_description_callback = _forward_description.bind(weakref(self))
	_candidate_callback = _forward_candidate.bind(weakref(self))
	_inner.session_description_created.connect(_description_callback)
	_inner.ice_candidate_created.connect(_candidate_callback)
	if _client:
		_input_ack_callback = _accept_input_ack_channel.bind(weakref(self))
		_inner.data_channel_received.connect(_input_ack_callback)

static func _accept_input_ack_channel(channel: WebRTCDataChannel, owner: WeakRef) -> void:
	var peer: Variant = owner.get_ref()
	if peer == null or peer._inner == null or peer._input_ack != null or channel == null:
		return
	if channel.get_label() == InputAck.LABEL:
		peer._input_ack = InputAck.new(channel)

func _input_ack_endpoint() -> InputAck:
	var inner := _inner
	if _client or _input_ack_offered or inner == null:
		return _input_ack
	_input_ack_offered = true
	# Called for a connected MoveSync recipient after the engine installs the
	# gameplay channels. The provider selects an unused stream for the ACKs.
	var channel := inner.create_data_channel(InputAck.LABEL, {"ordered": false, "maxRetransmits": 0})
	if channel != null:
		if _inner == inner:
			_input_ack = InputAck.new(channel)
		else:
			channel.close()
	return _input_ack

static func normalize_options(options: Dictionary) -> Dictionary:
	var normalized := options.duplicate(true)
	if normalized.has("maxPacketLifetime"):
		if not normalized.has("maxPacketLifeTime"):
			normalized["maxPacketLifeTime"] = normalized["maxPacketLifetime"]
		normalized.erase("maxPacketLifetime")
	return normalized

static func delivery_options(options: Dictionary, enabled: bool = false) -> Dictionary:
	var normalized := normalize_options(options)
	# Godot uses a 1 ms sentinel for its unordered unreliable channel. The SDK
	# owns expiration; disable retransmissions instead of imposing that deadline.
	if enabled and normalized.get("ordered") == false and normalized.get("maxPacketLifeTime") == 1:
		normalized.erase("maxPacketLifeTime")
		normalized["maxRetransmits"] = 0
	return normalized

# Godot reads this when the DataChannel object is constructed, then drops the
# newest browser message once the ring is full. The engine default is 64 KiB.
const INBOUND_BUFFER_SETTING := "network/limits/webrtc/max_channel_in_buffer_kb"
const MIN_INBOUND_BUFFER_KB := 1024

static func ensure_inbound_buffer() -> void:
	# Isolated desktop settings are frozen; its trusted runtime configures buffers.
	if preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")._is_isolated_desktop(): return
	# Open channels keep the effective value captured at construction.
	if int(ProjectSettings.get_setting_with_override(INBOUND_BUFFER_SETTING)) >= MIN_INBOUND_BUFFER_KB:
		return
	if int(ProjectSettings.get_setting(INBOUND_BUFFER_SETTING, 64)) < MIN_INBOUND_BUFFER_KB:
		ProjectSettings.set_setting(INBOUND_BUFFER_SETTING, MIN_INBOUND_BUFFER_KB)
	# Godot matches any dot-separated feature and retains its own precedence.
	# Raise only low, currently matching overrides; never save project settings.
	var prefix := INBOUND_BUFFER_SETTING + "."
	for property: Dictionary in ProjectSettings.get_property_list():
		var name := str(property.name)
		if not name.begins_with(prefix) or int(ProjectSettings.get_setting(name)) >= MIN_INBOUND_BUFFER_KB:
			continue
		for feature: String in name.trim_prefix(prefix).split("."):
			if OS.has_feature(feature.strip_edges()):
				ProjectSettings.set_setting(name, MIN_INBOUND_BUFFER_KB)
				break

static func _forward_description(kind: String, sdp: String, owner: WeakRef) -> void:
	var peer: Variant = owner.get_ref()
	if peer != null and peer._inner != null:
		peer.session_description_created.emit(kind, sdp)

static func _forward_candidate(media: String, index: int, candidate: String, owner: WeakRef) -> void:
	var peer: Variant = owner.get_ref()
	if peer != null and peer._inner != null:
		peer.ice_candidate_created.emit(media, index, candidate)

func _get_connection_state() -> WebRTCPeerConnection.ConnectionState:
	return _inner.get_connection_state() if _inner != null else WebRTCPeerConnection.STATE_CLOSED

func _get_gathering_state() -> WebRTCPeerConnection.GatheringState:
	return _inner.get_gathering_state() if _inner != null else WebRTCPeerConnection.GATHERING_STATE_NEW

func _get_signaling_state() -> WebRTCPeerConnection.SignalingState:
	return _inner.get_signaling_state() if _inner != null else WebRTCPeerConnection.SIGNALING_STATE_CLOSED

func _initialize(configuration: Dictionary) -> Error:
	if _inner == null: return ERR_UNCONFIGURED
	_channel_observations.clear()
	_close_input_ack()
	_input_ack_offered = false
	ensure_inbound_buffer()
	if _probe != null: _probe.close()
	_probe = null
	var error := _inner.initialize(configuration)
	if error == OK and bool(ProjectSettings.get_setting("gamewave_sdk/monitoring", true)):
		_probe = LinkProbe.new()
		_probe.start(_inner, _client)
	return error

func _create_data_channel(label: String, options: Dictionary) -> WebRTCDataChannel:
	if _inner == null: return null
	ensure_inbound_buffer()
	var channel := _inner.create_data_channel(label, delivery_options(options, _window_delivery))
	if channel != null and bool(ProjectSettings.get_setting("gamewave_sdk/monitoring", true)) and _channel_observations.size() < MAX_OBSERVED_CHANNELS:
		var observation := ChannelObservation.new()
		observation.channel = channel
		observation.label = label.left(64)
		_channel_observations.append(observation)
	return channel

func _create_offer() -> Error:
	return _inner.create_offer() if _inner != null else ERR_UNCONFIGURED

func _set_local_description(kind: String, sdp: String) -> Error:
	return _inner.set_local_description(kind, sdp) if _inner != null else ERR_UNCONFIGURED

func _set_remote_description(kind: String, sdp: String) -> Error:
	return _inner.set_remote_description(kind, sdp) if _inner != null else ERR_UNCONFIGURED

func _add_ice_candidate(media: String, index: int, candidate: String) -> Error:
	return _inner.add_ice_candidate(media, index, candidate) if _inner != null else ERR_UNCONFIGURED

func _poll() -> Error:
	var inner := _inner
	if inner == null: return ERR_UNCONFIGURED
	var error := inner.poll()
	if _inner != inner: return error
	if _probe != null: _probe.poll()
	if not _client and _input_ack != null:
		_input_ack._receive_ready()
	# Observe before WebRTCMultiplayerPeer drains game channels. Constant bound,
	# no dictionaries/packet copies, and no channel get_packet()/poll() calls.
	for observation: ChannelObservation in _channel_observations:
		if observation.channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN: continue
		observation.peak_pending = maxi(observation.peak_pending, observation.channel.get_available_packet_count())
		observation.peak_buffered = maxi(observation.peak_buffered, observation.channel.get_buffered_amount())
	return error

func _close() -> void:
	_retire_inner()

func _lag_snapshot() -> Dictionary:
	var result: Dictionary = _probe.snapshot() if _probe != null else {"coverage": "unavailable", "reason": "connection_closed" if _inner == null else "monitoring_disabled"}
	var channels: Array[Dictionary] = []
	for observation: ChannelObservation in _channel_observations:
		var channel := observation.channel
		var opened := channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN
		channels.append({"id": channel.get_id() if opened else -1, "label": observation.label,
			"open": opened, "ordered": channel.is_ordered() if opened else null,
			"max_retransmits": channel.get_max_retransmits() if opened else -1,
			"max_packet_lifetime_ms": channel.get_max_packet_life_time() if opened else -1,
			"pending_packets": channel.get_available_packet_count() if opened else -1,
			"buffered_bytes": channel.get_buffered_amount() if opened else -1,
			"peak_pending_packets_before_drain": observation.peak_pending,
			"peak_buffered_bytes": observation.peak_buffered})
	result["game_channels"] = channels
	result["game_channels_coverage"] = "local_engine_queue_not_sctp_or_remote_queue"
	result["channel_peaks_scope"] = "connection_lifetime"
	return result

func _retire_inner() -> void:
	_channel_observations.clear()
	if _probe != null: _probe.close()
	_probe = null
	if _inner == null: return
	var retired := _inner
	_inner = null
	_close_input_ack()
	_disconnect_inner(retired, _description_callback, _candidate_callback, _input_ack_callback)
	_description_callback = Callable()
	_candidate_callback = Callable()
	_input_ack_callback = Callable()

func _close_input_ack() -> void:
	var retired := _input_ack
	_input_ack = null
	if retired != null:
		retired._close()

static func _disconnect_inner(retired: WebRTCPeerConnection, description: Callable, candidate: Callable, input_ack: Callable) -> void:
	if retired.session_description_created.is_connected(description):
		retired.session_description_created.disconnect(description)
	if retired.ice_candidate_created.is_connected(candidate):
		retired.ice_candidate_created.disconnect(candidate)
	if input_ack.is_valid() and retired.data_channel_received.is_connected(input_ack):
		retired.data_channel_received.disconnect(input_ack)
	retired.close()

func _notification(what: int) -> void:
	# During RefCounted PREDELETE, calling an instance helper through self is
	# already invalid in Godot; detach directly and use a static cleanup helper.
	if what == NOTIFICATION_PREDELETE and _inner != null:
		if _probe != null: _probe.close()
		_probe = null
		var retired := _inner
		_inner = null
		if _input_ack != null:
			_input_ack._close()
		_disconnect_inner(retired, _description_callback, _candidate_callback, _input_ack_callback)
