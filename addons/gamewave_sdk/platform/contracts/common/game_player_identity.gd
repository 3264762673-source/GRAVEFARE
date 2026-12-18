extends RefCounted

## Internal validated game identity. MPS owns assignment and reverse resolution.
const PROTOCOL := "game-player-v1"
static var _opaque_id_pattern := RegEx.create_from_string(r"\Ap1_[A-Za-z0-9_-]{43}\z")
class Record extends RefCounted:
	var player_id: String = ""
	var mode: String = "legacy"
	var declared: bool = false

	func envelope() -> Dictionary:
		return {"protocol": PROTOCOL, "mode": mode, "version": 1, "player_id": player_id}

	func fields() -> Dictionary:
		var value := {"user_id": player_id}
		if declared:
			value["player_id"] = player_id
			value["player_identity"] = envelope()
		return value

	func same_binding(other: Record) -> bool:
		return other != null and player_id == other.player_id and mode == other.mode and declared == other.declared


static func valid_protocol(value: Dictionary) -> bool:
	return not value.has("player_identity_protocol") or value.player_identity_protocol == PROTOCOL

static func decode(value: Variant, required: bool = false) -> Record:
	if not value is Dictionary or not valid_protocol(value): return null
	var record := Record.new()
	if value.has("player_identity"):
		var identity: Variant = value.player_identity
		if not identity is Dictionary or identity.size() != 4 or identity.get("protocol") != PROTOCOL or identity.get("mode") not in ["legacy", "opaque"] or typeof(identity.get("version")) not in [TYPE_INT, TYPE_FLOAT] or identity.version != 1 or not identity.get("player_id") is String: return null
		record.player_id = identity.player_id
		record.mode = identity.mode
		record.declared = true
		if value.get("player_id") != record.player_id: return null
	else:
		if required or value.has("player_identity_protocol"): return null
		if not value.get("user_id") is String: return null
		record.player_id = value.user_id
	if record.player_id.is_empty() or record.player_id.length() > 128 or record.player_id != record.player_id.strip_edges(): return null
	# Mode is explicit metadata. A prefix never selects or upgrades legacy mode.
	if record.mode == "opaque" and _opaque_id_pattern.search(record.player_id) == null: return null
	for key: String in ["user_id", "player_id"]:
		if value.has(key) and value[key] != record.player_id: return null
	return record

## Self envelopes keep metadata beside principal, not inside account credentials.
static func self_record(value: Dictionary, required: bool = false) -> Record:
	var principal: Variant = value.get("principal")
	if not principal is Dictionary: return null
	var wire: Dictionary = principal.duplicate(true)
	for key: String in ["player_identity", "player_identity_protocol"]:
		if value.has(key): wire[key] = value[key]
	if value.has("player_id"):
		if wire.has("player_id") and wire.player_id != value.player_id: return null
		wire["player_id"] = value.player_id
	return decode(wire, required)
