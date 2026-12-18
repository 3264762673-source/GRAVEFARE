extends RefCounted
## Optional, player-initiated sync of the private itinerary. A stamp has no
## effect on admission, level unlocks, rewards, purchases or matchmaking.
const Book = preload("res://game/greyline/through/route_log.gd")
const STORE: String = "greyline.itinerary"
var _handle: RefCounted
var _pending: bool
var _busy: bool


static func _code(record: SdkStorageRecord) -> String:
	if record == null or not record.found or not record.value is Dictionary:
		return ""
	var value: Dictionary = record.value
	if value.get("version") != Book.FORMAT or not value.get("code") is String:
		return ""
	return value["code"]


## Reentrant on revision conflict. Never replace a newer or unreadable record.
static func combine(record: SdkStorageRecord, local: String) -> Variant:
	var current: int = Book.decode(local)
	var other: int = Book.decode(_code(record)) if record.found else 0
	if current < 0 or other < 0:
		return null
	@warning_ignore("integer_division")
	var marks: int = (current / 3) | (other / 3)
	var wheel: int = current % 3 if current % 3 else other % 3
	if Book.stamp(marks, 2) > 0:
		wheel = 0
	return {"version": Book.FORMAT, "code": Book.encode(marks, Book.WHEELS[wheel])}


func sync(profile: GameSettings, store: RefCounted = null) -> Error:
	if _busy:
		return ERR_BUSY
	if not profile.can_save:
		return ERR_FILE_CANT_WRITE
	_busy = true
	if _handle == null:
		_handle = store if store != null else GameStorage.for_client().get_store(STORE)
	var result: Error = await _send(profile)
	_busy = false
	return result


func _send(profile: GameSettings) -> Error:
	if _pending:
		var receipt: SdkStorageResult = await _handle.resolve_write()
		if not receipt.ok:
			return _failure(receipt)
		_pending = false
	if not is_instance_valid(profile):
		return ERR_UNAVAILABLE
	var local: String = Book.encode(profile.route_stamps, profile.furnace_first)
	var saved: SdkStorageResult = await _handle.update(combine.bind(local))
	if not saved.ok and saved.error.code in ["OUTCOME_UNKNOWN", "PREVIOUS_WRITE_UNCONFIRMED"]:
		_pending = true
		var previous: bool = saved.error.code == "PREVIOUS_WRITE_UNCONFIRMED"
		saved = await _handle.resolve_write()
		if not saved.ok:
			return _failure(saved)
		_pending = false
		if previous:
			return ERR_BUSY
	if not saved.ok:
		return _failure(saved)
	var confirmed: String = _code(saved.record)
	if saved.cancelled or Book.decode(confirmed) < 0:
		return ERR_INVALID_DATA
	if not is_instance_valid(profile):
		return ERR_UNAVAILABLE
	return profile.merge_route(confirmed)


func _failure(reply: SdkStorageResult) -> Error:
	if reply.error.code in ["AUTH_CANCELLED", "SESSION_BINDING_MISMATCH", "OPERATION_EXPIRED"]:
		_handle = null
		_pending = false
	return ERR_BUSY if _pending else ERR_UNAVAILABLE
