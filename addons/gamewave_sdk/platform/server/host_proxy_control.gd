extends RefCounted

const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")

const MODE := "host_proxy_v1"
const PREFIX := "http://127.0.0.1:"
const MAX_BODY_BYTES := 65536

var _base: String
var _bearer: String
var listeners: Array
var public_candidate_mapping: Dictionary


func configure(context: Dictionary) -> bool:
	_base = str(context.get("local_control_url", ""))
	_bearer = str(context.get("local_control_bearer", ""))
	var port := _base.trim_prefix(PREFIX)
	return (_base.begins_with(PREFIX) and port.is_valid_int() and int(port) > 0 and int(port) < 65536
		and port == str(int(port)) and _bearer.length() >= 32 and not _bearer.contains("\n") and not _bearer.contains("\r"))


func options() -> Dictionary:
	return {"signaling_url": "ws://" + _base.trim_prefix("http://") + "/local/v1/signaling",
		"proxy_bearer": _bearer}

func world_assignment_url(path: String) -> String:
	return _base + "/local/v1/world/" + path.trim_prefix("runtime/")

func world_assignment_bearer() -> String:
	return _bearer


func world_chat_url() -> String:
	return "ws://" + _base.trim_prefix("http://") + "/local/v1/world/chat"


func hello(owner: Node) -> SdkDataResult:
	var response := {"status": 0, "transport_result": HTTPRequest.RESULT_NO_RESPONSE}
	for attempt in range(2):
		response = await _post(owner, "/local/v1/hello", {"protocol_version": 1}, 3.0)
		var data: Dictionary = response.get("data", {})
		if response.status == 200 and data.get("listeners") is Array and data.get("public_candidate_mapping") is Dictionary:
			listeners = data.listeners
			public_candidate_mapping = data.public_candidate_mapping
			return SdkDataResult.success()
		if response.status != 0 or attempt == 1 or not await _wait_wall_ms(owner, 50):
			break
	return SdkDataResult.failure("LOCAL_CONTROL_HANDSHAKE_FAILED",
		"Host proxy handshake failed (status=%d, result=%d)" % [int(response.get("status", 0)), int(response.get("transport_result", -1))])


func admit(owner: Node, ticket: Dictionary, timeout: float) -> SdkDataResult:
	var request_id := _request_id()
	var payload := {"request_id": request_id, "join_ticket": ticket}
	var deadline := Time.get_ticks_msec() + int(timeout * 1000)
	var retry_ms := 50
	while is_instance_valid(owner) and owner.is_inside_tree():
		var remaining := float(deadline - Time.get_ticks_msec()) / 1000.0
		if remaining <= 0.0:
			break
		var response := await _post(owner, "/local/v1/admit", payload, minf(remaining, 4.5))
		var body: Dictionary = response.get("data", {})
		if response.status == 200:
			var data: Variant = body.get("data")
			var exposed := PlayerIdentity.decode(data)
			if body.get("request_id") != request_id or exposed == null:
				return SdkDataResult.failure("INVALID_ADMISSION_RESPONSE", "Host proxy returned an invalid admission response")
			return SdkDataResult.success(data.merged(exposed.fields(), true))
		if response.status != 0 and body.get("retryable") != true:
			return SdkDataResult.failure(str(body.get("error", "TICKET_REJECTED")), "Host proxy denied admission")
		if not is_instance_valid(owner) or not owner.is_inside_tree() or Time.get_ticks_msec() + retry_ms >= deadline:
			break
		if not await _wait_wall_ms(owner, retry_ms):
			break
		retry_ms = mini(retry_ms * 2, 400)
	return SdkDataResult.failure("ADMISSION_UNAVAILABLE", "Host proxy admission did not complete")


func _post(owner: Node, path: String, body: Dictionary, seconds: float) -> Dictionary:
	if owner == null or not is_instance_valid(owner) or not owner.is_inside_tree():
		return {"status": 0, "transport_result": HTTPRequest.RESULT_NO_RESPONSE}
	var tree := owner.get_tree()
	var request := HTTPRequest.new()
	request.process_mode = Node.PROCESS_MODE_ALWAYS
	request.use_threads = false
	# HTTPRequest's internal Timer debits the full engine frame delta, including
	# startup loading work before this request existed. Track wall time instead.
	request.timeout = 0.0
	request.body_size_limit = MAX_BODY_BYTES
	request.max_redirects = 0
	owner.add_child(request)
	var deadline := Time.get_ticks_msec() + maxi(int(seconds * 1000.0), 100)
	var state := {"done": false, "response": {"status": 0, "transport_result": HTTPRequest.RESULT_NO_RESPONSE}}
	var finish := func(response: Dictionary, cancel: bool) -> void:
		if state.done:
			return
		state.done = true
		state.response = response
		if is_instance_valid(request):
			if cancel:
				request.cancel_request()
			request.queue_free()
	request.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, raw: PackedByteArray) -> void:
		if Time.get_ticks_msec() >= deadline:
			finish.call({"status": 0, "transport_result": HTTPRequest.RESULT_TIMEOUT}, false)
			return
		if result != HTTPRequest.RESULT_SUCCESS:
			finish.call({"status": 0, "transport_result": result}, false)
			return
		var data: Variant = JSON.parse_string(raw.get_string_from_utf8())
		finish.call({"status": code, "transport_result": result, "data": data if data is Dictionary else {}}, false), CONNECT_ONE_SHOT)
	var headers := PackedStringArray(["Content-Type: application/json", "Authorization: Bearer " + _bearer])
	if request.request(_base + path, headers, HTTPClient.METHOD_POST, JSON.stringify(body)) != OK:
		finish.call({"status": 0, "transport_result": HTTPRequest.RESULT_CANT_CONNECT}, false)
		return state.response
	while not state.done:
		if not is_instance_valid(owner) or not owner.is_inside_tree() or not is_instance_valid(request):
			finish.call({"status": 0, "transport_result": HTTPRequest.RESULT_NO_RESPONSE}, true)
			break
		if Time.get_ticks_msec() >= deadline:
			finish.call({"status": 0, "transport_result": HTTPRequest.RESULT_TIMEOUT}, true)
			break
		await tree.process_frame
	return state.response


static func _wait_wall_ms(owner: Node, delay_ms: int) -> bool:
	if owner == null or not is_instance_valid(owner) or not owner.is_inside_tree():
		return false
	var tree := owner.get_tree()
	var until := Time.get_ticks_msec() + maxi(delay_ms, 0)
	while Time.get_ticks_msec() < until:
		await tree.process_frame
		if not is_instance_valid(owner) or not owner.is_inside_tree():
			return false
	return true


static func _request_id() -> String:
	var value := Crypto.new().generate_random_bytes(16)
	value[6] = 0x40 | (value[6] & 0x0f)
	value[8] = 0x80 | (value[8] & 0x3f)
	var hex := value.hex_encode()
	return "%s-%s-%s-%s-%s" % [hex.substr(0, 8), hex.substr(8, 4), hex.substr(12, 4), hex.substr(16, 4), hex.substr(20)]
