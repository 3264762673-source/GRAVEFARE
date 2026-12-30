extends RefCounted

## Events cross the private host bridge; credentials and HTTP remain host-owned.
const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const _RandomBytes := preload("res://addons/gamewave_sdk/platform/contracts/common/random_bytes.gd")

class Pending extends RefCounted:
	signal finished
	var id: String
	var count: int
	var result: SdkDataResult
	func complete(value: SdkDataResult) -> void:
		if result != null: return
		result = value
		finished.emit()

var _adapter: Node
var _host: Object
var _pending: Pending
var _closed := false

func _init(adapter: Node) -> void:
	_adapter = adapter
	_host = adapter._host
	if not supported(adapter):
		_closed = true
		return
	_host.telemetry_received.connect(_on_response)
	_adapter.closed.connect(close)

static func supported(adapter: Node) -> bool:
	return is_instance_valid(adapter) and is_instance_valid(adapter._host) and adapter._host.has_method("submit_telemetry") and adapter._host.has_signal("telemetry_received")

func uses_host_supplied_credential() -> bool: return true

func submit_batch(events: Array) -> SdkDataResult:
	if _closed or not is_instance_valid(_adapter) or not _adapter.is_active():
		return Result.failure("TELEMETRY_HOST_CLOSED", "Telemetry host is retired", 409)
	if _pending != null:
		return Result.failure("TELEMETRY_HOST_BUSY", "Telemetry upload is already pending", 429)
	if events.is_empty(): return Result.success({"accepted": 0, "rejected": 0, "duplicates": 0})
	var operation := Pending.new()
	operation.id = _RandomBytes.hex_or_fallback(16)
	operation.count = events.size()
	_pending = operation
	var started: int = _host.submit_telemetry(events.duplicate(true), operation.id)
	if started != OK:
		_pending = null
		return Result.failure("TELEMETRY_HOST_UNAVAILABLE", "Telemetry bridge refused submission", 429 if started == ERR_BUSY else 413 if started == ERR_INVALID_PARAMETER else 503)
	_adapter.get_tree().create_timer(6.0).timeout.connect(func() -> void:
		if _pending == operation:
			_pending = null
			operation.complete(Result.failure("TELEMETRY_HOST_TIMEOUT", "Telemetry host did not respond", 504)), CONNECT_ONE_SHOT)
	if operation.result == null: await operation.finished
	if _closed or not is_instance_valid(_adapter) or not _adapter.is_active():
		return Result.failure("TELEMETRY_HOST_CLOSED", "Telemetry host is retired", 409)
	return operation.result

func _on_response(message: Dictionary) -> void:
	if _closed or _pending == null or message.get("request_id") != _pending.id: return
	var operation := _pending
	_pending = null
	var data: Variant = message.get("data")
	if message.get("protocol") != 2 or message.get("type") != "telemetry_response" or message.get("ok") != true or not data is Dictionary:
		operation.complete(Result.failure("INVALID_RESPONSE", "Invalid host telemetry receipt", 502))
		return
	var status: Variant = data.get("status")
	if not (status is int or status is float) or not is_finite(float(status)) or floor(float(status)) != status or status < 200 or status > 599:
		operation.complete(Result.failure("INVALID_RESPONSE", "Invalid telemetry status", 502))
		return
	if status >= 300:
		operation.complete(Result.failure("TELEMETRY_HOST_UPLOAD_FAILED", "Host telemetry upload failed", int(status)))
		return
	var count := 0
	for key: String in ["accepted", "rejected", "duplicates"]:
		var value: Variant = data.get(key)
		if not (value is int or value is float) or not is_finite(float(value)) or floor(float(value)) != value or value < 0 or value > operation.count:
			operation.complete(Result.failure("INVALID_RESPONSE", "Invalid telemetry receipt count", 502))
			return
		count += int(value)
	if count != operation.count:
		operation.complete(Result.failure("INVALID_RESPONSE", "Incomplete telemetry receipt", 502))
		return
	var receipt := {"accepted": int(data.accepted), "rejected": int(data.rejected), "duplicates": int(data.duplicates)}
	if data.get("handoff") is String and str(data.get("handoff")) == "persisted" and int(receipt.get("accepted", 0)) > 0:
		receipt["handoff"] = "persisted"
	operation.complete(Result.success(receipt))

func close() -> void:
	if _closed: return
	_closed = true
	if is_instance_valid(_host) and _host.telemetry_received.is_connected(_on_response): _host.telemetry_received.disconnect(_on_response)
	if is_instance_valid(_adapter) and _adapter.closed.is_connected(close): _adapter.closed.disconnect(close)
	var operation := _pending
	_pending = null
	if operation != null: operation.complete(Result.failure("TELEMETRY_HOST_CLOSED", "Telemetry host is retired", 409))
