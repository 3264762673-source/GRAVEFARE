extends Node
## Selects only the trusted launch's fixed HTTP exits; it owns no business routes.

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const Port := preload("res://addons/gamewave_sdk/platform/transport/http/controlled_http_transport.gd")
var _ports: Array[Node] = []
var _bases: Array[String] = []

func configure(platform_url: String, telemetry_url: String) -> void:
	_add(platform_url, "platform")
	if not telemetry_url.is_empty() and telemetry_url != platform_url:
		_add(telemetry_url, "telemetry")

func _add(base: String, scope: String) -> void:
	var port := Port.new()
	port.configure(Launch.host(), base, scope)
	add_child(port)
	_ports.append(port)
	_bases.append(base.trim_suffix("/"))

func request(method: int, url: String, headers: PackedStringArray, body: PackedByteArray, timeout: float, request_id: String, max_redirects: int = 0) -> Dictionary:
	for index: int in range(_ports.size() - 1, -1, -1):
		if url.begins_with(_bases[index] + "/"):
			return await _ports[index].request(method, url, headers, body, timeout, request_id, max_redirects)
	return {"ok": false, "status_code": 0, "error": "HTTP_SCOPE_DENIED"}

func cancel_request(request_id: String) -> void:
	for port: Node in _ports: port.cancel_request(request_id)

func close() -> void:
	for port: Node in _ports: port.close()
