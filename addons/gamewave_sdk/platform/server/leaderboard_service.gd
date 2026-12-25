extends "res://addons/gamewave_sdk/platform/server/storage_service.gd"

const Board := preload("res://addons/gamewave_sdk/platform/server/leaderboard_board.gd")
const StorageJSON := preload("res://addons/gamewave_sdk/platform/contracts/storage/storage_json.gd")
const MAX_METADATA_BYTES := 2048

func get_board(name: String) -> RefCounted:
	return Board.new(self, name)
func _path(board: String, key: String, suffix: String = "") -> String:
	return "/v1/games/%s/leaderboards/boards/%s/entries%s?key=%s" % [_auth.game_id.uri_encode(), board.uri_encode(), suffix, key.uri_encode()]
func _protocol_header() -> String:
	return "x-gamewave-leaderboards-protocol: leaderboards.v1"
func _options(options: Dictionary) -> SdkDataResult:
	var normalized := options.duplicate(true)
	for key: Variant in normalized:
		if key != "display_name" and key != "metadata": return Result.failure("INVALID_ARGUMENT", "Only display_name and metadata are supported")
	if normalized.has("display_name") and normalized.display_name != null:
		if not normalized.display_name is String: return Result.failure("INVALID_ARGUMENT", "Display name must be a string or null")
		var name := ""
		var source: String = normalized.display_name
		for index: int in source.length():
			if source.unicode_at(index) != 0: name += source[index]
		if name.to_utf8_buffer().size() > 256: return Result.failure("INVALID_ARGUMENT", "Display name must be at most 256 UTF-8 bytes after normalization")
		if name.is_empty(): normalized.erase("display_name")
		else: normalized.display_name = name
	if normalized.has("metadata") and normalized.metadata != null:
		var encoded := StorageJSON.encode(normalized.metadata, MAX_METADATA_BYTES)
		if not encoded.ok: return encoded
	return Result.success(normalized)
func set_score(board: String, key: String, value: Variant, options: Dictionary) -> SdkDataResult:
	var checked := _options(options)
	if not checked.ok: return checked
	if not value is int or not SdkLeaderboardRecord.valid_score(value): return Result.failure("INVALID_ARGUMENT", "Score must be a safe integer")
	return await _write_simple(board, key, value, false, checked.data)
func update_score(board: String, key: String, transform: Callable, options: Dictionary, guard: Callable = Callable()) -> SdkDataResult:
	var checked := _options(options)
	if not checked.ok: return checked
	return await update_entry(board, key, transform, checked.data, guard)
func update_score_optimistic(board: String, key: String, transform: Callable, options: Dictionary, guard: Callable, optimistic_record: Dictionary) -> SdkDataResult:
	var checked := _options(options)
	if not checked.ok: return checked
	return await update_entry_optimistic(board, key, transform, checked.data, guard, optimistic_record)
func _write_attempt(board: String, key: String, request: Dictionary, kind: String, deadline: int, original_payload: String = "", guard: Callable = Callable(), visit_id: String = "") -> SdkDataResult:
	if kind != "delete" and (not request.value is int or not SdkLeaderboardRecord.valid_score(request.value)): return Result.failure("INVALID_ARGUMENT", "Score must be a safe integer")
	return await super._write_attempt(board, key, request, kind, deadline, original_payload, guard, visit_id)
func _record_valid(raw: Variant) -> bool:
	if not super._record_valid(raw): return false
	if raw.found and not SdkLeaderboardRecord.valid_score(raw.value): return false
	if raw.has("display_name") and (not raw.found or not raw.display_name is String or raw.display_name.to_utf8_buffer().size() not in range(1, 257)): return false
	if raw.has("metadata") and not raw.found: return false
	return true
func sorted(board: String, ascending: bool, page_size: int, min_value: Variant, max_value: Variant, cursor: String) -> SdkDataResult:
	var checked := _validate(board, "sorted")
	if not checked.ok: return checked
	if page_size < 1 or page_size > 100: return Result.failure("INVALID_ARGUMENT", "Page size must be 1-100")
	for bound: Variant in [min_value, max_value]:
		if bound != null and (not bound is int or not SdkLeaderboardRecord.valid_score(bound)): return Result.failure("INVALID_ARGUMENT", "Bounds must be safe integers")
	if min_value != null and max_value != null and min_value > max_value: return Result.failure("INVALID_ARGUMENT", "Invalid score range")
	var path := "/v1/games/%s/leaderboards/boards/%s/sorted?ascending=%s&page_size=%d" % [_auth.game_id.uri_encode(), board.uri_encode(), str(ascending).to_lower(), page_size]
	if min_value != null: path += "&min_value=" + str(min_value)
	if max_value != null: path += "&max_value=" + str(max_value)
	if not cursor.is_empty(): path += "&cursor=" + cursor.uri_encode()
	var result := await _request(HTTPClient.METHOD_GET, path, "", Time.get_ticks_msec() + 35000)
	if not result.ok: return result
	if not result.data.get("entries") is Array or not result.data.has("next_cursor") or (result.data.next_cursor != null and not result.data.next_cursor is String): return Result.failure("UNAVAILABLE", "Malformed leaderboard page")
	if result.data.entries.size() > page_size: return Result.failure("UNAVAILABLE", "Oversized leaderboard page")
	for entry: Variant in result.data.entries:
		if not entry is Dictionary or not entry.get("key") is String or not SdkLeaderboardRecord.valid_score(entry.get("value")): return Result.failure("UNAVAILABLE", "Malformed leaderboard entry")
		var record: Dictionary = entry.duplicate(true)
		record.merge({"found": true, "deleted": false, "revision": "1"}, true)
		if not _record_valid(record): return Result.failure("UNAVAILABLE", "Malformed leaderboard entry")
	return result
