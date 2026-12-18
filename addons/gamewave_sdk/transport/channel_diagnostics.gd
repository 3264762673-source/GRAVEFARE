extends RefCounted

## Stateless, payload-free WebRTC channel getter serialization. It deliberately
## records sentinel availability instead of inventing a numeric configuration.
const MAX_CHANNELS := 32
const ChannelPeer := preload("./webrtc_channel_peer.gd")

static func limit_view(raw: int, web: bool) -> Dictionary:
	if web and raw == 0:
		return {"availability": "ambiguous", "reason": "web_bridge_zero_cannot_distinguish_unset"}
	if not web and raw == -1:
		return {"availability": "unset"}
	if raw < 0:
		return {"availability": "unsupported", "reason": "unrecognized_getter_sentinel"}
	return {"availability": "available", "value": raw}


static func configuration(channel: WebRTCDataChannel, id: int, web: bool) -> Dictionary:
	var result := {"availability": "available", "source": "godot_channel_getters",
		"runtime": "web" if web else "native", "raw_getters": {"get_id": id}}
	# Scripted extensions can inherit engine fallback methods that return zero.
	# Only treat virtual getters as evidence when the extension actually provides them.
	if channel.get_script() != null:
		var missing: Array[String] = []
		for method: StringName in [&"_is_ordered", &"_is_negotiated", &"_get_max_retransmits", &"_get_max_packet_life_time"]:
			if not channel.has_method(method):
				missing.append(String(method))
		if not missing.is_empty():
			result["availability"] = "unsupported"
			result["reason"] = "scripted_channel_missing_getter"
			result["unsupported_getters"] = missing
			return result
	var ordered := channel.is_ordered()
	var negotiated := channel.is_negotiated()
	var retransmits := channel.get_max_retransmits()
	var lifetime := channel.get_max_packet_life_time()
	result.merge({"ordered": ordered, "negotiated": negotiated,
		"max_retransmits": limit_view(retransmits, web),
		"max_packet_life_time": limit_view(lifetime, web)})
	result.raw_getters.merge({"is_ordered": ordered, "is_negotiated": negotiated,
		"get_max_retransmits": retransmits, "get_max_packet_life_time": lifetime})
	return result


static func same_channels(expected: Array, actual: Array) -> bool:
	if expected.size() != actual.size():
		return false
	for index: int in range(mini(expected.size(), MAX_CHANNELS)):
		if expected[index] != actual[index]:
			return false
	return true


static func collect(connection: WebRTCPeerConnection, channels: Array, current: Callable, server := false) -> Dictionary:
	var now := Time.get_ticks_usec()
	var identity := str(connection.get_instance_id()) if connection != null else ""
	var unavailable := {"availability": "unavailable", "reason": "owner_changed",
		"incarnation": identity, "clock": "monotonic_usec", "sampled_at_usec": now}
	if not current.is_valid() or not current.call():
		return unavailable
	if connection == null:
		unavailable["reason"] = "connection_absent"
		return unavailable
	var result := {"availability": "available", "incarnation": identity,
		"clock": "monotonic_usec", "sampled_at_usec": now,
		"connection_state": connection.get_connection_state(),
		"gathering_state": connection.get_gathering_state(),
		"signaling_state": connection.get_signaling_state()}
	var values: Array[Dictionary] = []
	for index: int in range(mini(channels.size(), MAX_CHANNELS)):
		var channel := channels[index] as WebRTCDataChannel
		if channel == null:
			values.append({"index": index, "availability": "unavailable", "reason": "channel_absent"})
			continue
		var id := channel.get_id()
		values.append({"index": index, "id": id, "incarnation": str(channel.get_instance_id()),
			"clock": "monotonic_usec", "sampled_at_usec": now,
			"ready_state": channel.get_ready_state(), "buffered_bytes": channel.get_buffered_amount(),
			"available_packets": channel.get_available_packet_count(),
			"configuration": configuration(channel, id, OS.has_feature("web"))})
	result["native_send_queue"] = ChannelPeer._native_send_queue_snapshot(connection, server)
	if not current.call():
		return unavailable
	result["channels"] = values
	result["omitted_channels"] = maxi(0, channels.size() - values.size())
	return result
