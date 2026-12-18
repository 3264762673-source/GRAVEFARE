extends RefCounted

static func normalize(value: Variant) -> String:
	if value == null:
		return ""
	var kind := str(value).strip_edges().to_lower()
	match kind:
		"ws", "wss", "raw_websocket":
			return "raw_websocket"
		"udp", "enet":
			return "enet"
		_:
			return kind
