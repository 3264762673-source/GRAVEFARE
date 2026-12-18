## Game-facing commerce methods. Games apply effects before submitting receipts.
class_name GameCommerce
extends RefCounted

## A paid order is ready for the game to deliver.
signal delivery_pending(platform_order_id: String)
## A refunded order is ready for the game to reconcile idempotently.
signal refund_pending(platform_order_id: String, refund_operation_id: String)

const LocalCommerce := preload("res://addons/gamewave_sdk/commerce/local_commerce.gd")
const BundledCatalog := preload("res://addons/gamewave_sdk/commerce/bundled_catalog.gd")
const ClientCommerce := preload("res://addons/gamewave_sdk/commerce/client_commerce.gd")
const _SERVER_COMMERCE := "res://addons/gamewave_sdk/commerce/server_commerce.gd"
const _CATALOG_PATH := "res://commerce/catalog.json"

var _local: LocalCommerce
var _bundled_catalog: BundledCatalog
var _client: Node
var _server: Node

## Open real commerce over SDK HTTP using the current game-scoped session. No context is exposed.
## Use the game's business server ID for partitioned orders; an empty ID selects the default partition.
static func for_client(host: Node, server_id: String = "") -> GameCommerce:
	var result := GameCommerce.new()
	if is_instance_valid(host) and host.is_inside_tree():
		result._client = ClientCommerce.new()
		result._client.configure(result, server_id)
		host.add_child(result._client)
	return result

## Open real commerce for a server-owned, verified GamePlayer. Arbitrary records are rejected.
## Retain one handle per player; the broad parameter avoids loading server classes on clients.
## Recreate this handle after admission changes; its retired context is never reused.
static func for_player(player: RefCounted, server_id: String = "") -> GameCommerce:
	var result := GameCommerce.new()
	var server: Node = load(_SERVER_COMMERCE).new()
	var host: Node = server.configure(result, player, server_id)
	if host == null:
		server.free()
		return result
	result._server = server
	host.add_child(server)
	return result

## Create an isolated in-memory test ledger using a bundled catalog. Never contacts Host.
static func for_mock(server_id: String = "") -> GameCommerce:
	var result := GameCommerce.new()
	result._local = LocalCommerce.new(server_id)
	result._bundled_catalog = BundledCatalog.new(_CATALOG_PATH)
	return result

## Query live products. Only an explicit mock reads the bundled test catalog.
## Client and bundled products include name, description and icon_url strings.
## Server quotes retain their original fields, with icon_url normalized to a string.
func getProducts(options: Dictionary = {}) -> Dictionary:
	var fields := ["icon_url"] if is_instance_valid(_server) else ["icon_url", "name", "description"]
	var reply := _bundled_catalog.products(options) if _local != null else await _operation("commerce.get_products", "products", options)
	if reply.code == 0 and reply.get("data") is Dictionary and reply.data.get("products") is Array:
		for product: Variant in reply.data.products:
			if product is Dictionary:
				for field: String in fields:
					var value: Variant = product.get(field)
					product[field] = value if value is String else ""
	return reply

## Complete purchase through the current Host; games retain independent authoritative fulfillment.
## Each invocation starts a new intent. Do not automatically repeat after an unknown outcome.
## The Host owns confirmation, verified recharge, order/payment recovery and success feedback.
func purchase(product: Dictionary) -> Dictionary:
	if _local == null:
		return await _client.request("commerce.purchase", {"product": product}) if is_instance_valid(_client) else _error(-6, "NOT_SUPPORTED")
	var resolved := _bundled_catalog.resolve_purchase(product)
	if resolved.code != 0:
		return resolved
	var quote: Dictionary = resolved.data
	var reply := _local.purchase(quote, quote.get("grant_items", []))
	if reply.code == 0:
		_emit_local_delivery.call_deferred(reply.data.platform_order_id)
	return reply

## Query the current account order by its platform order ID or purchase attempt ID.
func getOrder(options: Dictionary) -> Dictionary:
	if not _order_query_valid(options): return _error(-4, "INVALID_INPUT")
	return _local.get_order(options) if _local != null else await _operation("commerce.get_order", "orders/query", options)

## Confirm that gameplay has applied the order's grant.
func confirmOrderDelivery(report: Dictionary) -> Dictionary:
	if not _nonempty(report.get("platform_order_id")): return _error(-4, "INVALID_INPUT")
	return _local.confirm_delivery(report.platform_order_id) if _local != null else await _operation("commerce.confirm_order_delivery", "orders/delivery-report", report, true)

## Confirm the game's processing of a refund.
func confirmRefundProcessing(report: Dictionary) -> Dictionary:
	var result: Variant = report.get("result")
	var reason: Variant = report.get("reason", "")
	if not _nonempty(report.get("platform_order_id")) or result not in ["processed", "failed"] or not reason is String:
		return _error(-4, "INVALID_INPUT")
	if (result == "failed" and reason.is_empty()) or reason.to_utf8_buffer().size() > 512 or reason.strip_edges() != reason or "\n" in reason or "\r" in reason or 0 in reason.to_utf8_buffer():
		return _error(-4, "INVALID_INPUT")
	return _local.confirm_refund(report) if _local != null else await _operation("commerce.confirm_refund_processing", "refunds/report", report, true)

func _operation(client_operation: String, server_operation: String, body: Dictionary, reporting := false) -> Dictionary:
	if is_instance_valid(_client): return await _client.request(client_operation, body)
	if is_instance_valid(_server):
		return await _server.report(server_operation, body) if reporting else await _server.request(server_operation, body)
	return _error(-6, "NOT_SUPPORTED")

func _notify(topic: String, payload: Dictionary) -> void:
	var id: Variant = payload.get("platform_order_id")
	if not _nonempty(id): return
	if topic == "delivery_pending": delivery_pending.emit(id)
	elif topic == "refund_pending" and _nonempty(payload.get("refund_operation_id")):
		refund_pending.emit(id, payload.refund_operation_id)

func _emit_local_delivery(order_id: String) -> void:
	var reply := _local.get_order({"platform_order_id": order_id})
	if reply.code == 0 and reply.data.deliverable:
		delivery_pending.emit(order_id)

static func _nonempty(value: Variant) -> bool:
	return value is String and not value.is_empty()

static func _order_query_valid(options: Dictionary) -> bool:
	return options.size() == 1 and (_nonempty(options.get("platform_order_id")) or _nonempty(options.get("purchase_attempt_id")))

static func _error(code: int, symbol: String) -> Dictionary:
	return {"code": code, "error": symbol, "message": symbol}
