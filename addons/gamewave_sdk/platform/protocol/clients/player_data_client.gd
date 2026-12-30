extends RefCounted

var _send: Callable
var _base: String

func _init(name: String, board: bool, send: Callable) -> void:
	_base = ("/v1/me/leaderboards/boards/" if board else "/v1/me/storage/stores/") + name.uri_encode()
	_send = send

func read(deadline_msec := 0, request_meta: Dictionary = {}) -> SdkDataResult:
	return await _send.call(HTTPClient.METHOD_GET, _base + "/entries", null, deadline_msec, request_meta)

func submit(body: Dictionary, deadline_msec := 0, request_meta: Dictionary = {}) -> SdkDataResult:
	return await _send.call(HTTPClient.METHOD_POST, _base + "/entries/compare-exchange", body, deadline_msec, request_meta)

func receipt(operation: String, attempt: String, deadline_msec := 0) -> SdkDataResult:
	return await _send.call(HTTPClient.METHOD_GET, _base + "/entries/operations/%s/attempts/%s" % [operation, attempt], null, deadline_msec, {})

func sorted(ascending: bool, limit: int, cursor: String, deadline_msec := 0) -> SdkDataResult:
	var path := _base + "/sorted?ascending=%s&page_size=%d" % [str(ascending).to_lower(), limit]
	if not cursor.is_empty(): path += "&cursor=" + cursor.uri_encode()
	return await _send.call(HTTPClient.METHOD_GET, path, null, deadline_msec, {})
