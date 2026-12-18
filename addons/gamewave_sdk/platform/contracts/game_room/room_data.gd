extends RefCounted
# Internal bounded JSON configuration record; requested input never becomes a
# public accepted value until the current game runtime confirms it.
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const Json := preload("res://addons/gamewave_sdk/platform/contracts/storage/storage_json.gd")
class Record extends RefCounted:
	var revision := 0
	var status := ""
	var data: Dictionary = {}
	var requested: Dictionary = {}
	var validated_epoch := 0
	var creator_id := ""

static func decode(value: Variant, runtime: bool = false) -> Record:
	if not value is Dictionary or not Fields.unsigned(value.get("protocol_version"), 1) or value.get("protocol_version") != 1 or not Fields.unsigned(value.get("revision"), 1) or value.get("status") not in ["PENDING", "CONFIRMED"]: return null
	if runtime and not value.get("requested") is Dictionary: return null
	if value.status == "CONFIRMED" and not value.get("data") is Dictionary: return null
	if value.status == "PENDING" and value.has("data"): return null
	if runtime and value.status == "CONFIRMED" and not Fields.unsigned(value.get("validated_epoch"), 1): return null
	if runtime and value.has("creator_id"):
		if not value.creator_id is String or value.creator_id.length() > 128 or value.creator_id.strip_edges() != value.creator_id: return null
		for index: int in value.creator_id.length():
			if value.creator_id.unicode_at(index) < 32 or value.creator_id.unicode_at(index) == 127: return null
	var record := Record.new()
	record.creator_id = str(value.get("creator_id", "")) if runtime else ""
	record.revision = int(value.revision)
	record.status = value.status
	record.data = value.get("data", {}).duplicate(true)
	record.requested = value.get("requested", {}).duplicate(true)
	record.validated_epoch = int(value.get("validated_epoch", 0))
	if not validate(record.data).ok or not validate(record.requested).ok: return null
	return record

static func validate(value: Dictionary) -> SdkDataResult:
	var encoded := Json.encode(value, 8192)
	if not encoded.ok or not _bounded(value, 0): return SdkDataResult.failure("GAME_ROOM_DATA_INVALID", "Room data must be bounded plain JSON", 400)
	return SdkDataResult.success(value)

static func _bounded(value: Variant, depth: int) -> bool:
	if depth > 6: return false
	if value is String: return value.to_utf8_buffer().size() <= 2048
	if value is Dictionary:
		if value.size() > 32: return false
		for key: Variant in value:
			if str(key).to_utf8_buffer().size() > 2048 or not _bounded(value[key], depth + 1): return false
	if value is Array:
		if value.size() > 64: return false
		for item: Variant in value:
			if not _bounded(item, depth + 1): return false
	return true

static func same(left: Dictionary, right: Dictionary) -> bool:
	var a := Json.encode(left, 8192)
	var b := Json.encode(right, 8192)
	return a.ok and b.ok and a.data.text == b.data.text
