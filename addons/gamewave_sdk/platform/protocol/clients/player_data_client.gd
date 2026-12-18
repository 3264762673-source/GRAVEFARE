extends RefCounted

var _send: Callable
var _base: String

func _init(name: String, board: bool, send: Callable) -> void:
	_base = ("/v1/me/leaderboards/boards/" if board else "/v1/me/storage/stores/") + name.uri_encode()
	_send = send

func read() -> SdkDataResult:
	return await _send.call(HTTPClient.METHOD_GET, _base + "/entries")

func submit(body: Dictionary) -> SdkDataResult:
	return await _send.call(HTTPClient.METHOD_POST, _base + "/entries/compare-exchange", body)

func receipt(operation: String, attempt: String) -> SdkDataResult:
	return await _send.call(HTTPClient.METHOD_GET, _base + "/entries/operations/%s/attempts/%s" % [operation, attempt])

func sorted(ascending: bool, limit: int, cursor: String) -> SdkDataResult:
	var path := _base + "/sorted?ascending=%s&page_size=%d" % [str(ascending).to_lower(), limit]
	if not cursor.is_empty(): path += "&cursor=" + cursor.uri_encode()
	return await _send.call(HTTPClient.METHOD_GET, path)
