## Authoritative provenance of an account save imported into this namespace.
## Empty source_namespace identifies the legacy game/channel store.
class_name PlayerMigrationContext
extends SdkResult

## Whether this account has a committed import receipt.
var found := false
## Immutable operation identifier; empty for a new account.
var id := ""
## Current release's isolated storage namespace.
var storage_namespace := ""
## Previous namespace; empty is a valid legacy source.
var source_namespace := ""
## Original record namespaces, keyed by declared personal store. This preserves
## provenance through consecutive upgrades before the first target write.
var origins: Dictionary[String, String] = {}

## Decode the backend receipt; malformed or mismatched contexts fail closed.
static func from_result(raw: SdkDataResult, expected_namespace: String) -> PlayerMigrationContext:
	var result := PlayerMigrationContext.new(raw.status_code, raw.error.copy() if raw.error != null else null)
	if not raw.ok: return result
	var data := raw.data
	if not data.get("found") is bool or data.get("namespace") != expected_namespace \
			or not data.get("id") is String or not data.get("source_namespace") is String \
			or (data.found and data.id.is_empty()) or (not data.found and not data.id.is_empty()):
		return PlayerMigrationContext.new(502, SdkError.new("PLAYER_MIGRATION_CONTEXT_INVALID", "Migration receipt is invalid"))
	result.found = data.found
	result.id = data.id
	result.storage_namespace = data["namespace"]
	result.source_namespace = data.source_namespace
	if data.has("origins") and not data.origins is Dictionary: return PlayerMigrationContext.new(502, SdkError.new("PLAYER_MIGRATION_CONTEXT_INVALID", "Migration origins are invalid"))
	for key: Variant in data.get("origins", {}):
		if not key is String or not data.origins[key] is String: return PlayerMigrationContext.new(502, SdkError.new("PLAYER_MIGRATION_CONTEXT_INVALID", "Migration origin is invalid"))
		result.origins[key] = data.origins[key]
	return result
