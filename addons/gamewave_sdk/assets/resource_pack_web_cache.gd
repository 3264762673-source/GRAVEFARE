extends RefCounted
## Internal host-data cache adapter. The browser host owns scoped files and bytes.
const _WebHost := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_host.gd")
const MAX_REQUESTS := 64

class Reply extends RefCounted:
	signal completed(data: Dictionary)
	var request_id := ""
	var expected: Dictionary = {}
	var handle := ""

class HostPump extends Node:
	var adapter: RefCounted
	func _process(_delta: float) -> void:
		adapter._pump_host()
		if adapter != null and adapter._requests.is_empty() and adapter._workers == 0:
			adapter._host_pump = null
			adapter = null
			queue_free()
	func _exit_tree() -> void:
		if adapter != null:
			var owner := adapter
			adapter = null
			owner._retire_host()

signal _legacy_bootstrap_finished
var _legacy_bootstrapping := false
var _legacy_bootstrapped := false

var game_id := ""
var instance_id := ""
var owner_id := ""
var runtime_root := ""
var available := false
var unavailable_reason := "ADAPTER_UNAVAILABLE"
var _host: Object = _WebHost
var _requests: Dictionary[String, Reply] = {}
var _workers := 0
var _retired := false
var _host_pump: Node
static var _live_adapters: Dictionary[String, RefCounted] = {}

static func client_base_url() -> String:
	var context := _WebHost.call_json("host.snapshot", {})
	return str(context.get("client_base_url", ""))

func initialize(bound_game_id: String) -> Error:
	game_id = bound_game_id
	owner_id = Crypto.new().generate_random_bytes(16).hex_encode()
	if owner_id.length() != 32 or not OS.has_feature("web"): return ERR_UNAVAILABLE
	var metadata := _host_json("runtime.info", {})
	if metadata.get("runtime_backend") != "MEMFS": return ERR_UNAVAILABLE
	instance_id = str(metadata.get("instance_id", ""))
	runtime_root = str(metadata.get("runtime_root", ""))
	if instance_id.is_empty() or runtime_root != "/gamewave-runtime/%s/packs" % instance_id: return ERR_INVALID_DATA
	var cap := capabilities()
	if not cap.is_empty() and cap.get("game_id") != game_id: return ERR_INVALID_PARAMETER
	available = cap.get("supported_major") == 1
	unavailable_reason = "ABI_MISMATCH" if not cap.is_empty() and not available else "ADAPTER_UNAVAILABLE"
	return OK

func capabilities() -> Dictionary:
	return _host_json("cache.capabilities", {})

func is_retiring() -> bool:
	if _retired:
		return true
	var retiring: Variant = _host_json("runtime.info", {}).get("retiring", true)
	return not (retiring is bool and not retiring)

func request(op: String, payload: Dictionary, generation: int, request_id := "") -> Dictionary:
	if not available: return {"kind":"error", "status":"FAILED", "error":unavailable_reason}
	if _requests.size() >= (MAX_REQUESTS if op == "cancel" else MAX_REQUESTS - 1): return {"kind":"error", "status":"FAILED", "error":"ADAPTER_BUSY"}
	if request_id.is_empty(): request_id = Crypto.new().generate_random_bytes(16).hex_encode()
	if _requests.has(request_id): return {"kind":"error", "status":"FAILED", "error":"ADAPTER_BUSY"}
	var cap: Dictionary = capabilities()
	var envelope := {"protocol":"gw.resource-cache", "major":1, "minor":0, "request_id":request_id,
		"instance_id":instance_id, "owner_id":owner_id, "owner_generation":generation,
		"game_id":game_id, "release_id":str(cap.get("release_id", "")), "op":op, "payload":payload}
	return await _request_host(envelope)

func _host_json(operation: String, payload: Dictionary) -> Dictionary:
	return _host.call_json(operation, payload)

func _request_host(envelope: Dictionary) -> Dictionary:
	if is_retiring(): return {"kind":"error", "status":"FAILED", "error":"INSTANCE_RETIRED"}
	var accepted := _host_json("cache.submit", envelope)
	if is_retiring(): return {"kind":"error", "status":"FAILED", "error":"INSTANCE_RETIRED"}
	if accepted.get("status") != "ACCEPTED" or str(accepted.get("handle", "")).is_empty():
		return {"kind":"error", "status":"FAILED", "error":str(accepted.get("error", "ADAPTER_UNAVAILABLE"))}
	var reply := Reply.new()
	reply.expected = envelope
	reply.request_id = str(envelope.request_id)
	reply.handle = str(accepted.handle)
	_requests[reply.request_id] = reply
	if not is_instance_valid(_host_pump):
		_host_pump = HostPump.new()
		_host_pump.adapter = self
		_host_pump.process_mode = Node.PROCESS_MODE_ALWAYS
		Engine.get_main_loop().root.add_child(_host_pump)
	return await reply.completed

func _pump_host() -> void:
	if is_retiring():
		_retire_host()
		return
	# At most MAX_REQUESTS (64) tickets are polled per process stage.
	for key: String in _requests.keys():
		if _retired: break
		var reply: Reply = _requests.get(key)
		if reply == null: continue
		var response := _host_json("operation.poll", {"handle":reply.handle})
		if _requests.get(key) != reply: continue
		if response.get("status") == "PENDING": continue
		var result: Dictionary = response.get("result", {}) if response.get("result") is Dictionary else {}
		if response.get("status") != "COMPLETED" or not _matches_reply(result, reply.expected):
			result = {"kind":"error", "status":"FAILED", "error":"ADAPTER_REPLY_MISMATCH"}
			var cancel := reply.expected.duplicate(true)
			cancel["op"] = "cancel"
			cancel["request_id"] = Crypto.new().generate_random_bytes(16).hex_encode()
			cancel["payload"] = {}
			# Cancellation is submitted on the same bounded host interface.
			var operation := _host_json("cache.submit", cancel)
			if operation.has("handle"): _host_json("operation.poll", {"handle":operation.handle})
		_requests.erase(key)
		reply.completed.emit(result)

func _retire_host() -> void:
	var _keep_alive: RefCounted = self
	if _retired: return
	_retired = true
	var pending := _requests.values()
	_requests.clear()
	for reply: Reply in pending:
		reply.completed.emit({"kind":"error", "status":"FAILED", "error":"INSTANCE_RETIRED"})
	if is_instance_valid(_host_pump):
		_host_pump.adapter = null
		_host_pump.queue_free()
		_host_pump = null
	_live_adapters.erase(owner_id)

func _matches_reply(data: Dictionary, expected: Dictionary) -> bool:
	for key: String in ["protocol", "major", "minor", "request_id", "instance_id", "owner_id", "owner_generation", "game_id", "release_id", "op"]:
		if not data.has(key) or data[key] != expected[key]: return false
	var sequence: Variant = data.get("seq")
	if not (sequence is int or sequence is float) or not is_finite(float(sequence)) or float(sequence) < 1 or float(sequence) != floorf(float(sequence)): return false
	var task_id := str(expected.payload.get("task_id", ""))
	return task_id.is_empty() or str(data.get("task_id", "")) == task_id

func _release_if_idle() -> void:
	var _keep_alive: RefCounted = self
	if _requests.is_empty() and _workers == 0: _live_adapters.erase(owner_id)

func _pack_capabilities(generation: int, callback: Callable) -> Dictionary:
	var cap := capabilities()
	if cap.has("bootstrap_complete"):
		while cap.get("bootstrap_complete") != true and callback.is_valid() and not is_retiring():
			await Engine.get_main_loop().process_frame
			cap = capabilities()
	elif str(cap.get("release_id", "")).is_empty() and not _legacy_bootstrapped:
		# Older hosts cannot report readiness separately. Share one bootstrap
		# request among the owner's early callers, including offline launches.
		if _legacy_bootstrapping:
			await _legacy_bootstrap_finished
		else:
			_legacy_bootstrapping = true
			await request("stats", {}, generation)
			_legacy_bootstrapped = true
			_legacy_bootstrapping = false
			_legacy_bootstrap_finished.emit()
		cap = capabilities()
	return cap

func begin_pack(payload: Dictionary, generation: int, callback: Callable) -> void:
	_workers += 1
	_live_adapters[owner_id] = self
	var cap := await _pack_capabilities(generation, callback)
	if not callback.is_valid():
		_workers -= 1
		_release_if_idle()
		return
	payload["catalog_epoch"] = str(cap.get("catalog_epoch", ""))
	payload["catalog_digest"] = str(cap.get("catalog_digest", ""))
	payload["sdk_pack_raw_v1"] = cap.get("sdk_pack_raw_v1") == true
	var result: Dictionary = await request("begin", payload, generation)
	var deadline := Time.get_ticks_msec() + 30000
	while result.get("error") == "CACHE_BUSY" and callback.is_valid() and Time.get_ticks_msec() < deadline:
		# Retrying a rejected credit request has no network side effect. The
		# owner's SDK slot remains occupied until this operation settles.
		await Engine.get_main_loop().process_frame
		result = await request("begin", payload, generation)
	if result.get("kind") == "bytes_ready" and payload.sdk_pack_raw_v1 != (result.get("body_format") == "sdk_pack_raw_v1"):
		await request("cancel", {"task_id":result.get("task_id")}, generation)
		result = {"kind":"error", "error":"PACK_ADAPTER_BYTES"}
	if callback.is_valid(): callback.call(result)
	_workers -= 1
	_release_if_idle()

func finish_pack(op: String, payload: Dictionary, generation: int, callback: Callable) -> void:
	_workers += 1
	_live_adapters[owner_id] = self
	var result: Dictionary = await request(op, payload, generation)
	if callback.is_valid(): callback.call(result)
	_workers -= 1
	_release_if_idle()

func take_bytes(body_ref: String) -> PackedByteArray:
	return _host.take_bytes(body_ref) if available and not is_retiring() else PackedByteArray()

func record_mounted(bytes: int) -> void:
	_host_json("runtime.mounted", {"bytes":bytes})

func protect_runtime(path: String) -> void:
	_host_json("runtime.protect", {"path":path})
