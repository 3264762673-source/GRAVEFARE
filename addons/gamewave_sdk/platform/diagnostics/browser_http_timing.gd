extends RefCounted

## Optional browser timings require a platform capability; engine timings remain available.
static func page_snapshot() -> Dictionary:
	return {"availability": "browser_bridge_unavailable" if OS.has_feature("web") else "native_runtime"}

static func sample(_url: String, _response_id: String) -> Dictionary:
	return {"availability": "browser_bridge_unavailable" if OS.has_feature("web") else "native_engine_observation"}
