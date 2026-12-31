extends RefCounted
## Adapts the private GameWave Bot lease endpoints.

const MAX_TRACKED_VISIT_CONFLICTS := 128

class _PendingRequest extends RefCounted:
	signal completed(response: Array)
	var http: HTTPRequest
	var settled := false
	var cancelled := false

	func finish(response: Array, was_cancelled := false) -> void:
		if settled:
			return
		settled = true
		cancelled = was_cancelled
		completed.emit(response)

var _host: Node
var _binding: Dictionary
var _host_proxy := false
var _url := ""
var _assignment_token := ""
var _request_id := ""
var _request_world_session := false
var _discarding_claim := false
var _last_errors: Dictionary[String, String] = {}
var _in_flight: Array[_PendingRequest] = []
var _leases: Dictionary[String, String] = {}
var _local_sequences: Dictionary[String, int] = {}
var _local_closing: Dictionary[String, bool] = {}
var _return_visit_not_closed: Dictionary[String, int] = {}


func setup(server: SessionServer) -> bool:
	if is_instance_valid(_host) and _host != server and _host.tree_exiting.is_connected(_on_host_tree_exiting):
		_host.tree_exiting.disconnect(_on_host_tree_exiting)
	_host = server
	if is_instance_valid(_host) and not _host.tree_exiting.is_connected(_on_host_tree_exiting):
		_host.tree_exiting.connect(_on_host_tree_exiting)
	_host_proxy = false
	_url = ""
	_assignment_token = ""
	var context_file := _arg("--game-context-file")
	var context: Variant = JSON.parse_string(FileAccess.get_file_as_string(context_file)) if FileAccess.file_exists(context_file) else null
	if not context is Dictionary or not context.get("runtime_binding") is Dictionary:
		return false
	_binding = context.runtime_binding
	_binding["runtime_epoch"] = int(_binding.get("runtime_epoch", 0))
	if not str(_binding.get("game_session_id", "")).begins_with("world:"):
		return false
	if context.has("control_mode"):
		# A proxy runtime never receives or falls back to upstream credentials.
		if context.get("control_mode") != "host_proxy_v1":
			return false
		var local_url := str(context.get("local_control_url", ""))
		var local_bearer := str(context.get("local_control_bearer", ""))
		var port := local_url.trim_prefix("http://127.0.0.1:")
		if (not local_url.begins_with("http://127.0.0.1:") or not port.is_valid_int()
			or int(port) <= 0 or int(port) >= 65536 or port != str(int(port))
			or local_bearer.length() < 32 or local_bearer.contains("\n") or local_bearer.contains("\r")):
			return false
		_host_proxy = true
		_url = local_url
		_assignment_token = local_bearer
		return true
	var override_url := _arg("--bot-control-plane-url")
	_url = _arg("--control-plane-url").trim_suffix("/") if override_url.is_empty() else override_url.trim_suffix("/")
	_assignment_token = OS.get_environment("GAMEWAVE_RUNTIME_ASSIGNMENT_TOKEN")
	# The direct host uses this same endpoint for authenticated player admission.
	var host_http: bool = (override_url.is_empty() and _url.begins_with("http://")
		and context.get("management_mode") == "host-managed"
		and not context.has("local_control_bearer")
		and _url == str(context.get("admission_base_url", "")).trim_suffix("/"))
	if not (host_http or _url.begins_with("https://") or _url.begins_with("http://127.0.0.1:")):
		return false
	return not _assignment_token.is_empty()


func _arg(name: String, fallback := "") -> String:
	for value in OS.get_cmdline_user_args():
		if value.begins_with(name + "="):
			return value.trim_prefix(name + "=")
	return fallback


func claim(world_session := false) -> Dictionary:
	# A timeout may hide a committed reservation. Replay its exact payload
	# and finish returning it before starting a different kind of borrow.
	if not _request_id.is_empty() and (_discarding_claim or _request_world_session != world_session):
		var prior := await _borrow_pending()
		if not prior.is_empty():
			await _return_unused_claim(prior)
		# MPS also ends the request ID when the replay reports BOT_LEASE_ENDED.
		if not _request_id.is_empty():
			return {}
	if _request_id.is_empty():
		_discarding_claim = false
		_request_world_session = world_session
		_request_id = Crypto.new().generate_random_bytes(16).hex_encode()
	var started := Time.get_ticks_msec()
	var data := await _borrow_pending()
	if data.is_empty():
		return {}
	if world_session and not data.get("renewable", false):
		await _return_unused_claim(data)
		return {}
	var admission := AdmissionCredential.from_wire(data.get("admission", {}))
	if admission == null:
		await _return_unused_claim(data)
		return {}
	var account: String = data.user_id
	_leases[account] = data.lease_id
	_request_id = ""
	var remaining := _remaining_ms(data, started)
	return {
		"user_id": account,
		"lease_id": data.lease_id,
		"remaining_ms": remaining,
		"expires_unix": Time.get_unix_time_from_system() + remaining / 1000.0,
		"profile": {"display_name": data.display_name, "character": data.character},
		"admission": admission.to_wire(),
	}


func _borrow_pending() -> Dictionary:
	var payload := {"request_id": _request_id}
	if _request_world_session: payload["lifetime"] = "world_session"
	var reply := await _send("borrow", payload)
	var data: Dictionary = reply.get("data", {})
	if not data.has_all(["user_id", "lease_id", "display_name", "character", "expires_at"]):
		return {}
	return data


func _return_unused_claim(data: Dictionary) -> void:
	_discarding_claim = true
	if await release(str(data.user_id), str(data.lease_id)):
		_request_id = ""


func _remaining_ms(data: Dictionary, started: int) -> int:
	if data.has("remaining_ms"):
		return maxi(0, int(data.remaining_ms) - (Time.get_ticks_msec() - started))
	# Older platforms only send RFC3339. Godot reads the datetime itself as UTC.
	var stamp := str(data.get("expires_at", ""))
	if stamp.is_empty():
		return 0
	var unix := Time.get_unix_time_from_datetime_string(stamp.left(19))
	var zone := stamp.right(6)
	if zone.begins_with("+") or zone.begins_with("-"):
		var offset := zone.substr(1, 2).to_int() * 3600 + zone.right(2).to_int() * 60
		unix -= offset if zone.begins_with("+") else -offset
	return maxi(0, int((unix - Time.get_unix_time_from_system()) * 1000))


func renew(identity: Dictionary, generation: int) -> Dictionary:
	var lease := str(identity.get("lease_id", ""))
	if lease.is_empty() or _leases.get(str(identity.user_id)) != lease:
		return {}
	var started := Time.get_ticks_msec()
	var reply := await _send("renew", {"lease_id": lease, "generation": generation})
	if reply.has("retryable"):
		return reply
	var data: Dictionary = reply.get("data", {})
	if data.get("lease_id") != lease or int(data.get("generation", 0)) != generation:
		return {}
	if not data.has("remaining_ms") and not data.has("expires_at"):
		return {}
	var remaining := _remaining_ms(data, started)
	return {"remaining_ms": remaining, "expires_unix": Time.get_unix_time_from_system() + remaining / 1000.0}


func admit(identity: Dictionary) -> bool:
	var credential: Variant = identity.get("admission")
	if AdmissionCredential.from_wire(credential) == null: return false
	# Hosted admission is consumed only by the ordinary SDK handshake.
	# The explicit local-direct adapter shadows that authenticated step here.
	if not "--local-direct" in OS.get_cmdline_user_args(): return true
	var reply := await _send("admit", credential)
	var data: Dictionary = reply.get("data", {})
	var accepted: bool = data.get("user_id") == identity.user_id and data.get("visit_id") == identity.lease_id
	if accepted and "--local-direct" in OS.get_cmdline_user_args():
		_local_sequences[identity.lease_id] = int(data.get("visit_sequence",1))
	return accepted


func release(account: String, lease_id := "") -> bool:
	if lease_id.is_empty() and not _leases.has(account):
		return true
	var target := str(_leases.get(account, "")) if lease_id.is_empty() else lease_id
	if _local_sequences.has(target):
		for phase: String in ["CLOSING","CLOSED"]:
			if phase == "CLOSING" and _local_closing.get(target,false): continue
			var sequence := _local_sequences[target] + 1
			var closed := await _send("world-visits", {"reports":[{"visit_id":target,"sequence":sequence,"state":phase}]})
			if closed.is_empty(): return false
			_local_sequences[target] = sequence
			if phase == "CLOSING": _local_closing[target] = true
		_local_sequences.erase(target)
		_local_closing.erase(target)
	var reply := await _send("return", {"lease_id": target})
	var data: Dictionary = reply.get("data", {})
	if data.get("lease_id") != target or data.get("returned") != true:
		return false
	if _leases.get(account) == target:
		_leases.erase(account)
	return true


func _on_host_tree_exiting() -> void:
	var active := _in_flight.duplicate()
	_in_flight.clear()
	for pending: _PendingRequest in active:
		if is_instance_valid(pending.http):
			pending.http.cancel_request()
			pending.http.queue_free()
		pending.finish([HTTPRequest.RESULT_REQUEST_FAILED, 0, PackedStringArray(), PackedByteArray()], true)


func _send(operation: String, details: Dictionary) -> Dictionary:
	if not is_instance_valid(_host) or not _host.is_inside_tree():
		return {}
	if not _host.tree_exiting.is_connected(_on_host_tree_exiting):
		_host.tree_exiting.connect(_on_host_tree_exiting)
	var url := ""
	if _host_proxy:
		if operation in ["borrow", "renew", "return"]:
			url = "%s/local/v1/world/bots/%s" % [_url, operation]
		elif operation == "world-visits":
			url = "%s/local/v1/world/world-visits" % _url
		else:
			return {}
	else:
		var suffix := "runtime/" + operation if operation in ["admit","world-visits"] else "runtime/bots/" + operation
		url = "%s/internal/v1/game-sessions/%s/%s" % [_url, str(_binding.game_session_id).uri_encode(), suffix]
	var request := HTTPRequest.new()
	request.use_threads = false
	request.process_mode = Node.PROCESS_MODE_ALWAYS
	request.timeout = 6.0 if _host_proxy else 4.0
	request.body_size_limit = 65536
	request.max_redirects = 0
	_host.add_child(request)
	var payload := _binding.duplicate()
	payload.merge(details)
	var headers := PackedStringArray(["Content-Type: application/json", "Authorization: Bearer " + _assignment_token])
	if request.request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(payload)) != OK:
		request.queue_free()
		return {}
	var pending := _PendingRequest.new()
	pending.http = request
	_in_flight.append(pending)
	request.request_completed.connect(func(result: int, status: int, resp_headers: PackedStringArray, body: PackedByteArray) -> void:
		pending.finish([result, status, resp_headers, body], false)
	, CONNECT_ONE_SHOT)
	var response: Array = await pending.completed
	_in_flight.erase(pending)
	if is_instance_valid(request):
		request.queue_free()
	if pending.cancelled:
		return {"retryable": false} if operation == "renew" else {}
	var parser := JSON.new()
	var decoded: Variant = null
	if parser.parse(response[3].get_string_from_utf8()) == OK:
		decoded = parser.data
	if response[0] != HTTPRequest.RESULT_SUCCESS or response[1] != 200:
		var data: Dictionary = decoded.get("data", {}) if decoded is Dictionary else {}
		var reason := str(data.get("reason", "HTTP_%d" % int(response[1])))
		var lease_id := str(details.get("lease_id", ""))
		if operation == "return" and reason == "BOT_VISIT_NOT_CLOSED" and not lease_id.is_empty():
			if not _return_visit_not_closed.has(lease_id) and _return_visit_not_closed.size() >= MAX_TRACKED_VISIT_CONFLICTS:
				_return_visit_not_closed.erase(_return_visit_not_closed.keys()[0])
			var seen := int(_return_visit_not_closed.get(lease_id, 0)) + 1
			_return_visit_not_closed[lease_id] = seen
			if seen > 1:
				_warn("Managed Bot request failed: %s %s" % [operation, reason])
		elif reason != str(_last_errors.get(operation, "")):
			_last_errors[operation] = reason
			_warn("Managed Bot request failed: %s %s" % [operation, reason])
		if operation == "borrow" and reason == "BOT_LEASE_ENDED":
			_request_id = ""
		if operation == "renew":
			return {"retryable": _renewal_can_retry(response[0], response[1])}
		return {}
	_last_errors.erase(operation)
	if operation == "return":
		_return_visit_not_closed.erase(str(details.get("lease_id", "")))
	return decoded if decoded is Dictionary else {}


func _warn(message: String) -> void:
	push_warning(message)


static func _renewal_can_retry(result: int, status: int) -> bool:
	if result != HTTPRequest.RESULT_SUCCESS:
		return result in [HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE,
			HTTPRequest.RESULT_CONNECTION_ERROR, HTTPRequest.RESULT_NO_RESPONSE, HTTPRequest.RESULT_TIMEOUT]
	return status in [408, 429] or (status >= 500 and status < 600)
