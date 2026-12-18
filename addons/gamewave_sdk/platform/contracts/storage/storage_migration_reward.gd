## Durable predecessor reward. Apply with a game-owned idempotent transform;
## SDK acknowledges delivery only after the configured callback confirms it.
class_name StorageMigrationReward
extends RefCounted

## Immutable entitlement identifier.
var id := ""
## Verified account entitled to the reward.
var account := ""
## Original storage namespace; empty identifies legacy Storage.
var source_namespace := ""
## Original game-owned shared store.
var source_store := ""
## Original shared record key.
var source_key := ""
## Original settled round identifier.
var source_epoch := 0
## Game-owned reward payload, detached from transport state.
var value: Variant
## Account-scoped import provenance issued with this offline delivery.
var migration: PlayerMigrationContext
# SDK-only acknowledgement capability; never log or persist in game state.
var _delivery_receipt := ""

## Decode the fixed envelope without interpreting the game's reward value.
static func from_wire(raw: Variant, expected_namespace: String = "") -> StorageMigrationReward:
	if not raw is Dictionary: return null
	for field: String in ["id", "account", "source_namespace", "source_store", "source_key"]:
		if not raw.get(field) is String: return null
	for field: String in ["id", "account", "source_store", "source_key"]:
		if raw[field].is_empty(): return null
	var epoch: Variant = raw.get("source_epoch")
	if not (epoch is int or epoch is float) or not is_finite(float(epoch)) or epoch < 0 or epoch > 9007199254740991 or float(epoch) != floor(float(epoch)) or raw.get("value") == null: return null
	if not raw.get("receipt") is String or RegEx.create_from_string("^[a-f0-9]{64}$").search(raw.receipt) == null: return null
	if not raw.get("migration") is Dictionary or raw.migration.get("account") != raw.account: return null
	var context := PlayerMigrationContext.from_result(SdkDataResult.success(raw.migration), expected_namespace)
	if not context.ok or not context.found: return null
	var item := StorageMigrationReward.new()
	item.migration = context
	item._delivery_receipt = raw.receipt
	for field: String in ["id", "account", "source_namespace", "source_store", "source_key"]: item.set(field, raw[field])
	item.source_epoch = int(epoch)
	item.value = raw.value.duplicate(true) if raw.value is Dictionary or raw.value is Array else raw.value
	return item
