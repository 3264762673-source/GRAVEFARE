extends Node

## Server-only example: buffer non-critical play time. Currency, purchases and
## rewards must instead commit when their authoritative event occurs.
class Progress extends RefCounted:
	var seconds := 0
	var closing := false
	var marker := Crypto.new().generate_random_bytes(16).hex_encode()

var _progress: Dictionary[GamePlayer, Progress] = {}
const MAX_SECONDS := 9007199254740991

func record_seconds(player: GamePlayer, seconds: int) -> void:
	if player == null or not player.online or seconds <= 0 or seconds > MAX_SECONDS: return
	var progress: Progress = _progress.get(player)
	if progress == null:
		progress = Progress.new()
		_progress[player] = progress
	if not progress.closing and progress.seconds <= MAX_SECONDS - seconds:
		progress.seconds += seconds

# Pass as SessionServer.start(..., {"save_player": saves.save_player}). The SDK
# supplies the original verified handle even after its Character left.
func save_player(player: GamePlayer) -> SdkResult:
	var progress: Progress = _progress.get(player)
	if progress == null: return SdkResult.new() # No buffered data for this connection.
	progress.closing = true # Stop this player's producers before the first await.
	var saved: SdkStorageResult = await player.get_store("session_stats").update(
		func(record: SdkStorageRecord) -> Variant:
			if record.found and (not record.value is Dictionary or record.value.get("schema") != 1): return null
			var value: Dictionary = record.value.duplicate(true) if record.found else {"schema": 1, "seconds": 0}
			var previous: Variant = value.get("seconds")
			if not (previous is int or previous is float) or not is_finite(float(previous)) or previous < 0 or previous != floor(float(previous)): return null
			if value.get("last_session") != progress.marker:
				if previous > 9007199254740991 - progress.seconds: return null
				value["seconds"] = int(value.get("seconds", 0)) + progress.seconds
				value["last_session"] = progress.marker
			return value)
	if not saved.ok: return SdkResult.new(saved.status_code, saved.error)
	if saved.cancelled:
		return SdkResult.new(409, SdkError.new("PLAYER_SAVE_DATA_INVALID", "Session stats schema is unreadable; original data preserved"))
	_progress.erase(player)
	return SdkResult.new()
