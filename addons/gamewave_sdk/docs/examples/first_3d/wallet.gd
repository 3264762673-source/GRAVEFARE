extends RefCounted

## Account-wide coins in a Player Store, written when the coin is collected.
## WorldPersistence saves only the position (see progress.gd): important values are
## written at the event and shown only after the update is confirmed.
const STORE := "guide_first_3d_wallet"

## Saved coin count of a [SdkStorageRecord], or -1 for an unsupported value.
static func coins(record: SdkStorageRecord) -> int:
	if record == null or not record.found: return 0
	var value: Variant = record.value
	if not value is Dictionary: return -1
	var version: Variant = value.get("version")
	if not (version is int or version is float) or float(version) != 1.0: return -1
	var count: Variant = value.get("coins")
	if not (count is int or count is float) or (float(count) != 0.0 and float(count) != 1.0): return -1
	return int(count)

## Pure update transform: record the one sample coin. Running it again, after a
## conflict or a retry of an unconfirmed write, never awards a second coin.
static func collect(record: SdkStorageRecord) -> Variant:
	var current := coins(record)
	if current != 0: return null # Already collected, or a schema this example cannot change.
	return {"version": 1, "coins": 1}
