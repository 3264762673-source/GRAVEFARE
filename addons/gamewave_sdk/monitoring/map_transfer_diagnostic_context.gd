## Internal, redacted identity snapshot. Every field is optional during bootstrap.
## Presence bits preserve absent versus explicitly empty/zero wire fields.
## This is not GameSessionContext: it excludes player data and includes release
## and runtime incarnation fields needed only by protocol observations.
class_name MapTransferDiagnosticContext
extends RefCounted

## Bit flags recording which identity fields have been set.
enum Field { GAME = 1, RELEASE = 2, SESSION = 4, RUNTIME = 8, GENERATION = 16, EPOCH = 32 }

var game_id: String = "":
	set(value):
		game_id = value
		_fields |= Field.GAME
var release_id: String = "":
	set(value):
		release_id = value
		_fields |= Field.RELEASE
var game_session_id: String = "":
	set(value):
		game_session_id = value
		_fields |= Field.SESSION
var runtime_id: String = "":
	set(value):
		runtime_id = value
		_fields |= Field.RUNTIME
var runtime_generation: String = "":
	set(value):
		runtime_generation = value
		_fields |= Field.GENERATION
var runtime_epoch: int = 0:
	set(value):
		runtime_epoch = value
		_fields |= Field.EPOCH
var _fields: int = 0


## Decodes the identity from a wire value; returns null if a known field is malformed. Unknown fields are discarded.
static func from_wire(wire: Variant) -> MapTransferDiagnosticContext:
	if not wire is Dictionary: return null
	for key: String in ["game_id", "release_id", "game_session_id", "runtime_id", "runtime_generation"]:
		if wire.has(key) and not wire[key] is String: return null
	if wire.has("runtime_epoch") and not wire.runtime_epoch is int: return null
	var value := MapTransferDiagnosticContext.new()
	if wire.has("game_id"): value.game_id = wire.game_id
	if wire.has("release_id"): value.release_id = wire.release_id
	if wire.has("game_session_id"): value.game_session_id = wire.game_session_id
	if wire.has("runtime_id"): value.runtime_id = wire.runtime_id
	if wire.has("runtime_generation"): value.runtime_generation = wire.runtime_generation
	if wire.has("runtime_epoch"): value.runtime_epoch = wire.runtime_epoch
	return value


## Returns a copy including which fields are set.
func copy() -> MapTransferDiagnosticContext:
	var value := MapTransferDiagnosticContext.new()
	value.game_id = game_id
	value.release_id = release_id
	value.game_session_id = game_session_id
	value.runtime_id = runtime_id
	value.runtime_generation = runtime_generation
	value.runtime_epoch = runtime_epoch
	value._fields = _fields
	return value


## Only called while serializing the final diagnostic JSON envelope.
func to_wire() -> Dictionary:
	var wire := {}
	if _fields & Field.GAME: wire["game_id"] = game_id.left(160)
	if _fields & Field.RELEASE: wire["release_id"] = release_id.left(160)
	if _fields & Field.SESSION: wire["game_session_id"] = game_session_id.left(160)
	if _fields & Field.RUNTIME: wire["runtime_id"] = runtime_id.left(160)
	if _fields & Field.GENERATION: wire["runtime_generation"] = runtime_generation.left(160)
	if _fields & Field.EPOCH: wire["runtime_epoch"] = runtime_epoch
	return wire
