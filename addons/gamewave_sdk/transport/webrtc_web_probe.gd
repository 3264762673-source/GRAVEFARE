extends RefCounted

## Internal passive browser stats consumer. The selected Host owns capture and
## async sampling. Old Hosts remain explicitly unsupported; no source is injected.
const WebHost := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_host.gd")
var _owner := ""
var _owned: Array[String] = []
var _call_json: Callable
var _unavailable_reason := "browser_probe_capability_unavailable"


func _start() -> void:
	_stop()
	if not OS.has_feature("web"):
		_unavailable_reason = "native_api_has_no_candidate_pair_stats"
		return
	if not WebHost.is_configured(): return
	_call_json = WebHost.bind_current()
	if not _call_json.is_valid(): return
	var reply: Dictionary = _call_json.call("webrtc.stats", {"action": "start"})
	if reply.get("status") == "OK" and reply.get("version") == 1 and reply.get("owner") is String and not reply.owner.is_empty():
		_owner = reply.owner


func _call(action: String, token := "") -> Dictionary:
	if _owner.is_empty() or not _call_json.is_valid(): return {}
	var payload := {"action": action, "owner": _owner}
	if not token.is_empty(): payload["token"] = token
	return _call_json.call("webrtc.stats", payload)


func _begin(token: String) -> void:
	if _call("begin", token).get("status") == "OK": _owned.append(token)


func _end() -> void:
	_call("end")


func _poll() -> void:
	_call("poll")


func _snapshot(token: String) -> Dictionary:
	if _owner.is_empty(): return {"availability": "unsupported", "reason": _unavailable_reason}
	var reply := _call("snapshot", token)
	var sample: Variant = reply.get("sample")
	return sample.duplicate(true) if reply.get("status") == "OK" and sample is Dictionary \
		else {"availability": "unavailable", "reason": "browser_observer_retired"}


func _forget(token: String) -> void:
	_call("forget", token)
	_owned.erase(token)


func _stop() -> void:
	_call("stop")
	_owner = ""
	_call_json = Callable()
	_owned.clear()


func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE: return
	# RefCounted has reached zero here; dispatch only the external bound port,
	# without calling another script method on the dying observer.
	if not _owner.is_empty() and _call_json.is_valid():
		_call_json.call("webrtc.stats", {"action": "stop", "owner": _owner})
	_owner = ""
	_call_json = Callable()
	_owned.clear()
