# Acquisition for scoped clients. The port is already connecting to the
# endpoint the Runtime Host authorized from its own ticket observation.
extends RefCounted

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")

var host: Object
var generation: Variant

func open(connection_ref: String) -> Object:
	host = Launch.host()
	generation = Launch.context().get("generation")
	if not is_instance_valid(host) or not host.has_method("create_websocket_peer"):
		return null
	var peer: Object = host.call("create_websocket_peer", "realtime", connection_ref) as Object
	if not is_instance_valid(peer):
		return null
	for method: StringName in [&"poll", &"get_ready_state", &"get_close_code", &"get_available_packet_count",
			&"get_packet", &"was_string_packet", &"send", &"send_text", &"close"]:
		if not peer.has_method(method):
			if peer.has_method("close"): peer.call("close")
			return null
	if not is_current():
		peer.call("close")
		return null
	return peer

func is_current() -> bool:
	return Launch.matches(host, generation)
