## Detached, validated snapshot of the published game configuration values at one revision. Read by games on client and server, usually via [GameParameters].
class_name GameConfigSnapshot
extends RefCounted

## Version of the configuration schema the values conform to.
var contract_version: String
## Decimal string revision of this snapshot; newer revisions compare larger (see [method newer]).
var revision: String
## Configuration values keyed by parameter name.
var values: Dictionary = {}
## Copy of the [GameConfigDefinition] used to validate [member values].
var definition: GameConfigDefinition

## Returns [code]true[/code] when [param value] is a decimal string between 0 and 9223372036854775807.
static func valid_revision(value: Variant) -> bool:
	if not value is String or RegEx.create_from_string("^(0|[1-9][0-9]{0,18})$").search(value) == null: return false
	return value.length() < 19 or value <= "9223372036854775807"

## Returns [code]true[/code] when revision string [param left] is greater than [param right].
static func newer(left: String, right: String) -> bool:
	return left.length() > right.length() or left.length() == right.length() and left > right

## Validates [param raw] against [param schema] (contract version, revision and values) and returns a snapshot, or [code]null[/code] when invalid.
static func from_wire(raw: Variant, schema: GameConfigDefinition) -> GameConfigSnapshot:
	if schema == null or not raw is Dictionary or raw.get("contract_version") != schema.contract_version or not valid_revision(raw.get("revision")) or not raw.get("values") is Dictionary: return null
	if not schema.validates(raw.values): return null
	var result := GameConfigSnapshot.new()
	result.contract_version = raw.contract_version
	result.revision = raw.revision
	result.values = raw.values.duplicate(true)
	result.definition = schema.copy()
	return result

## Serializes contract version, revision and a deep copy of the values.
func to_wire() -> Dictionary:
	return {"contract_version": contract_version, "revision": revision, "values": values.duplicate(true)}

## Returns a detached copy (re-validated against [member definition]).
func copy() -> GameConfigSnapshot:
	return from_wire(to_wire(), definition)
