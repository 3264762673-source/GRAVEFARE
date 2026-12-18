class_name ConnectionEndpoint
extends RefCounted

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const TransportKind := preload("res://addons/gamewave_sdk/platform/contracts/common/transport_kind.gd")
var endpoint_id: String = ""
var delivery: String = ""
var priority: int = 0
var ready: bool = false
var container_port: int = 0
var external_port: int = 0
var transport: String = ""
var transport_kind: String = ""
var capability: String = ""
var url: String = ""
var address: String = ""
var protocol_version: String = ""
var signaling: Dictionary = {}
var signaling_token: String = ""
var signaling_version: String = ""
var ice_servers: Array = []

static func from_wire(value: Variant) -> ConnectionEndpoint:
	if not value is Dictionary or value.is_empty() or not Fields.strings(value,
		["endpoint_id", "delivery", "transport", "transport_kind", "capability", "url", "address", "protocol_version", "signaling_token", "signaling_version"]):
		return null
	if (value.has("signaling") and not value.signaling is Dictionary) or (value.has("ice_servers") and not value.ice_servers is Array):
		return null
	if value.has("priority") and not Fields.integer(value.priority): return null
	for field: String in ["container_port", "external_port"]:
		if value.has(field) and not Fields.unsigned(value[field]): return null
	if value.has("ready") and not value.ready is bool: return null
	# Declarations are aliases for one gameplay capability, not independent
	# overrides. URL schemes validate coordinates; they never select a transport.
	var declared_kind := ""
	for field: String in ["capability", "transport_kind", "transport"]:
		var normalized := TransportKind.normalize(value.get(field, ""))
		if normalized.is_empty(): continue
		if not declared_kind.is_empty() and normalized != declared_kind: return null
		declared_kind = normalized
	var coordinate: String = value.get("url", "").strip_edges().to_lower()
	if not coordinate.is_empty():
		match declared_kind:
			"webrtc": return null
			"enet":
				if not coordinate.begins_with("udp://"): return null
			"raw_websocket":
				if not coordinate.begins_with("ws://") and not coordinate.begins_with("wss://"): return null
	var signaling: Dictionary = value.get("signaling", {})
	if signaling.has("transport_kind"):
		if not signaling.transport_kind is String or TransportKind.normalize(signaling.transport_kind) != declared_kind: return null
	var endpoint := ConnectionEndpoint.new()
	endpoint.endpoint_id = value.get("endpoint_id", "")
	endpoint.delivery = value.get("delivery", "")
	endpoint.priority = int(value.get("priority", 0))
	endpoint.ready = value.get("ready", false)
	endpoint.container_port = int(value.get("container_port", 0))
	endpoint.external_port = int(value.get("external_port", 0))
	endpoint.transport = value.get("transport", "").strip_edges().to_lower()
	if endpoint.transport.is_empty():
		match declared_kind:
			"enet": endpoint.transport = "udp"
			"raw_websocket": endpoint.transport = "wss" if coordinate.begins_with("wss://") else "ws"
			_: endpoint.transport = declared_kind
	endpoint.transport_kind = value.get("transport_kind", "")
	endpoint.capability = value.get("capability", "")
	endpoint.url = value.get("url", "")
	endpoint.address = value.get("address", "")
	endpoint.protocol_version = value.get("protocol_version", "")
	endpoint.signaling = value.get("signaling", {}).duplicate(true)
	endpoint.signaling_token = value.get("signaling_token", "")
	endpoint.signaling_version = value.get("signaling_version", "")
	endpoint.ice_servers = value.get("ice_servers", []).duplicate(true)
	return endpoint

func to_wire() -> Dictionary:
	var wire: Dictionary = {"priority": priority, "ready": ready}
	if container_port > 0: wire["container_port"] = container_port
	if external_port > 0: wire["external_port"] = external_port
	for field: String in ["endpoint_id", "delivery", "transport", "transport_kind", "capability", "url", "address", "protocol_version", "signaling_token", "signaling_version"]:
		var value: String = get(field)
		if not value.is_empty(): wire[field] = value
	if not signaling.is_empty(): wire["signaling"] = signaling.duplicate(true)
	if not ice_servers.is_empty(): wire["ice_servers"] = ice_servers.duplicate(true)
	return wire

func kind() -> String:
	var declared := capability if not capability.is_empty() else transport_kind if not transport_kind.is_empty() else transport
	return TransportKind.normalize(declared)

func copy() -> ConnectionEndpoint:
	var record := ConnectionEndpoint.new()
	record.endpoint_id = endpoint_id
	record.delivery = delivery
	record.priority = priority
	record.ready = ready
	record.container_port = container_port
	record.external_port = external_port
	record.transport = transport
	record.transport_kind = transport_kind
	record.capability = capability
	record.url = url
	record.address = address
	record.protocol_version = protocol_version
	record.signaling_token = signaling_token
	record.signaling_version = signaling_version
	record.signaling = signaling.duplicate(true)
	record.ice_servers = ice_servers.duplicate(true)
	return record
