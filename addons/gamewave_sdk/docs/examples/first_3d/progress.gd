extends RefCounted

## JSON schema owned by this example, separate from the template's 2D saves.
## Version 2 saves only the position; coins live in the wallet Player Store (wallet.gd).
## Version 1 also held the coin: it is moved to the wallet before this record drops it.
class Value extends RefCounted:
	var position := Vector3.ZERO
	## Coin of a version 1 record that the wallet has not confirmed yet. While it is
	## nonzero the record keeps the version 1 shape, so no checkpoint can drop the coin.
	var legacy_coins: int = 0

	func to_wire() -> Dictionary:
		var point := [position.x, position.y, position.z]
		if legacy_coins > 0: return {"version": 1, "coins": legacy_coins, "position": point}
		return {"version": 2, "position": point}

static func decode(value: Variant) -> RefCounted:
	if not value is Dictionary: return null
	var version: Variant = value.get("version")
	if not (version is int or version is float) or (float(version) != 1.0 and float(version) != 2.0): return null
	var result := Value.new()
	if float(version) == 1.0:
		var count: Variant = value.get("coins")
		if not (count is int or count is float) or (float(count) != 0.0 and float(count) != 1.0): return null
		result.legacy_coins = int(count)
	var point: Variant = value.get("position")
	if not point is Array or point.size() != 3: return null
	for coordinate: Variant in point:
		if not (coordinate is int or coordinate is float) or not is_finite(float(coordinate)):
			return null
	result.position = Vector3(point[0], point[1], point[2])
	# Reject data outside this sample's map rather than restoring into the void.
	if absf(result.position.x) > 40 or absf(result.position.z) > 40 or result.position.y < -10 or result.position.y > 30:
		return null
	return result
