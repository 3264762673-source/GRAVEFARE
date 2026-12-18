extends RefCounted
## Game-owned example: one account record atomically stores assets and original reports.
## Adapt the schema and grant policy in your game; this is not an SDK auto-grant API.

static func deliver(commerce: GameCommerce, store: GamePlayer.Store, order_id: String) -> bool:
	var queried := await commerce.getOrder({"platform_order_id": order_id})
	if queried.code != 0: return false
	var order: Dictionary = queried.data
	if order.get("delivery_status") == "DELIVERED": return true
	if order.get("deliverable") != true: return false
	var original := {
		"platform_order_id": order_id, "product_id": order.product_id,
		"delivery_result": "delivered", "delivered_at": Time.get_datetime_string_from_system(true) + "Z",
		"granted_items": order.grant_items.duplicate(true),
		"cp_grant_id": Crypto.new().generate_random_bytes(16).hex_encode(),
	}
	# The transform can run again after CAS conflicts. Generate identity/time above it.
	var saved := await store.update(func(record: SdkStorageRecord) -> Variant:
		var value: Dictionary = record.value.duplicate(true) if record.found else {"assets": {}, "commerce_receipts": {}}
		if value.commerce_receipts.has(order_id): return null
		for grant: Dictionary in original.granted_items:
			value.assets[grant.asset_id] = int(value.assets.get(grant.asset_id, 0)) + int(grant.quantity)
		value.commerce_receipts[order_id] = original.duplicate(true)
		return value
	)
	# An unknown save is not permission to report delivery. Later scans/rejoin retry;
	# the Store resolves its in-process pending write, or fresh CAS reads the saved marker.
	if not saved.ok or saved.record == null: return false
	var persisted: Dictionary = saved.record.value.commerce_receipts[order_id]
	var reported := await commerce.confirmOrderDelivery(persisted)
	return reported.code == 0
