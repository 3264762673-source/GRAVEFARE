extends RefCounted
## In-memory orders for a single client test handle.

const ORDER_PREFIX := "mock-order-"
const ATTEMPT_PREFIX := "mock-attempt-"

class Order extends RefCounted:
	var data: Dictionary
	var delivered := false
	var refund_operation_id := ""
	var refund_processed := false
	var refund_processed_at := ""

	func view() -> Dictionary:
		var result := data.duplicate(true)
		result.delivery_status = "DELIVERED" if delivered else "PENDING"
		result.deliverable = not delivered and refund_operation_id.is_empty()
		result.refund_status = "NONE" if refund_operation_id.is_empty() else "REFUNDED"
		if not refund_operation_id.is_empty():
			result.refund_operation_id = refund_operation_id
			result.cp_process_status = "PROCESSED" if refund_processed else "FAILED"
		return result

var _orders: Dictionary[String, Order] = {}
var _server_id: String

func _init(server_id: String) -> void:
	_server_id = server_id

func purchase(product: Dictionary, grants: Array = []) -> Dictionary:
	var product_id: Variant = product.get("product_id")
	var version: Variant = product.get("product_version")
	if not product_id is String or product_id.is_empty() or not version is String or version.is_empty():
		return _error(-4, "INVALID_INPUT")
	var token := Crypto.new().generate_random_bytes(16).hex_encode()
	var order_id := ORDER_PREFIX + token
	var attempt_id := ATTEMPT_PREFIX + token
	var order := Order.new()
	order.data = {
		"platform_order_id": order_id,
		"purchase_attempt_id": attempt_id,
		"product_id": product_id,
		"product_version": version,
		"product_type": product.get("product_type", "consumable"),
		"server_id": _server_id,
		"diamond_amount": product.get("current_price_diamonds", 0),
		"payment_attempt_seq": "1",
		"payment_status": "PAID",
		# The live catalog need not include fulfillment data.
		"grant_items": [{"asset_id": product_id, "quantity": 1}] if grants.is_empty() else grants.duplicate(true),
	}
	_orders[order_id] = order
	return _success({
		"purchase_result": "success",
		"purchase_attempt_id": attempt_id,
		"platform_order_id": order_id,
		"product_id": product_id,
		"order": order.view(),
	})

func get_order(options: Dictionary) -> Dictionary:
	var order_id: String = options.get("platform_order_id", "")
	if order_id.is_empty():
		var attempt_id: String = options.get("purchase_attempt_id", "")
		if attempt_id.begins_with(ATTEMPT_PREFIX):
			order_id = ORDER_PREFIX + attempt_id.trim_prefix(ATTEMPT_PREFIX)
	var order: Order = _orders.get(order_id)
	if order == null:
		return _error(-3, "ORDER_NOT_FOUND")
	return _success(order.view())

func confirm_delivery(order_id: String) -> Dictionary:
	var order: Order = _orders.get(order_id)
	if order == null:
		return _error(-3, "ORDER_NOT_FOUND")
	var idempotent := order.delivered
	order.delivered = true
	return _success({
		"platform_order_id": order_id,
		"order_delivery_state": "confirmed",
		"delivery_status": "DELIVERED",
		"idempotent": idempotent,
	})

func confirm_refund(report: Dictionary) -> Dictionary:
	var order: Order = _orders.get(report.platform_order_id)
	if order == null:
		return _error(-3, "ORDER_NOT_FOUND")
	var operation_id: Variant = report.get("refund_operation_id", "mock-refund-" + report.platform_order_id)
	if not operation_id is String or operation_id.is_empty():
		return _error(-4, "INVALID_INPUT")
	if not order.refund_operation_id.is_empty() and order.refund_operation_id != operation_id:
		return _error(-4, "INVALID_INPUT")
	var idempotent := order.refund_processed
	order.refund_operation_id = operation_id
	if not idempotent and report.result == "processed":
		order.refund_processed = true
		order.refund_processed_at = Time.get_datetime_string_from_system(true) + "Z"
	var result := order.view()
	result.cp_processed_at = order.refund_processed_at
	result.reason = "" if order.refund_processed else report.reason
	result.idempotent = idempotent
	return _success(result)

static func _success(data: Dictionary) -> Dictionary:
	return {"code": 0, "message": "ok", "data": data}

static func _error(code: int, symbol: String) -> Dictionary:
	return {"code": code, "error": symbol, "message": symbol}
