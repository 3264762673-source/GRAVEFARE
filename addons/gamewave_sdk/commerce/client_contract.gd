extends RefCounted
## Internal business validation and detached projections for direct client HTTP.

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const MAX_SAFE_INTEGER := 9007199254740991
const ORDER_FIELDS := ["platform_order_id", "purchase_attempt_id", "product_id", "product_version", "product_type", "server_id", "diamond_amount", "payment_attempt_seq", "payment_status", "delivery_status", "refund_status", "deliverable", "grant_items", "last_error_code", "refund_operation_id", "refunded_diamonds", "refunded_at", "entitlement_action", "cp_process_status", "cp_processed_at"]

static func identifier(value: Variant, limit := 256) -> bool:
	if not value is String or value.is_empty() or value.strip_edges() != value or value.to_utf8_buffer().size() > limit: return false
	for i: int in value.length():
		if value.unicode_at(i) < 32 or value.unicode_at(i) == 127: return false
	return true

static func integer(value: Variant, minimum := 0) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value == floor(float(value)) and value >= minimum and value <= MAX_SAFE_INTEGER

static func only(value: Dictionary, names: Array) -> bool:
	for key: Variant in value:
		if key not in names: return false
	return true

static func fields(value: Dictionary, names: Array) -> Dictionary:
	var result := {}
	for key: String in names:
		if value.has(key): result[key] = value[key]
	return result.duplicate(true)

static func quote(value: Variant) -> bool:
	return value is Dictionary and identifier(value.get("product_id"), 128) and identifier(value.get("product_version")) and integer(value.get("current_price_diamonds")) and value.get("purchasable") is bool

static func product(value: Dictionary) -> Dictionary:
	return fields(value, ["product_id", "product_version", "current_price_diamonds", "purchasable"])

static func sequence(value: Variant, allow_zero := true) -> bool:
	return value is String and RegEx.create_from_string("^(0|[1-9][0-9]{0,18})$").search(value) != null and (value != "0" or allow_zero) and (value.length() < 19 or value <= "9223372036854775807")

static func next_sequence(value: String) -> String:
	if not sequence(value) or value == "9223372036854775807": return ""
	var digits := value
	for i: int in range(digits.length() - 1, -1, -1):
		if digits[i] != "9": return digits.substr(0, i) + str(int(digits[i]) + 1) + digits.substr(i + 1)
		digits = digits.substr(0, i) + "0" + digits.substr(i + 1)
	return "1" + digits

static func order(value: Variant) -> Dictionary:
	if not value is Dictionary or not identifier(value.get("platform_order_id")) or not identifier(value.get("product_id"), 128) or not identifier(value.get("product_version")) or not value.get("payment_status") is String or not value.get("delivery_status") is String or not sequence(value.get("payment_attempt_seq")) or not value.get("grant_items") is Array or value.grant_items.is_empty(): return {}
	var result := fields(value, ORDER_FIELDS)
	var grants: Array[Dictionary] = []
	for item: Variant in value.grant_items:
		if not item is Dictionary or not identifier(item.get("asset_id"), 128) or not integer(item.get("quantity"), 1): return {}
		grants.append(fields(item, ["asset_id", "quantity"]))
	result.grant_items = grants
	return result

static func query(value: Dictionary) -> bool:
	return value.size() == 1 and (identifier(value.get("platform_order_id")) or identifier(value.get("purchase_attempt_id")))

static func delivery(value: Dictionary) -> bool:
	if not only(value, ["platform_order_id", "product_id", "delivery_result", "delivered_at", "granted_items", "cp_grant_id", "delivery_error_code", "delivery_error_detail"]) or not identifier(value.get("platform_order_id")) or not identifier(value.get("product_id"), 128): return false
	if value.has("cp_grant_id") and not identifier(value.cp_grant_id): return false
	if value.has("delivery_error_detail") and not value.delivery_error_detail is String: return false
	if value.get("delivery_result") == "failed": return identifier(value.get("delivery_error_code"))
	if value.get("delivery_result") not in ["delivered", "already_delivered"] or not value.get("delivered_at") is String or RegEx.create_from_string("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$").search(value.delivered_at) == null or not value.get("granted_items") is Array or value.granted_items.is_empty(): return false
	for item: Variant in value.granted_items:
		if not item is Dictionary or not only(item, ["asset_id", "quantity"]) or not identifier(item.get("asset_id"), 128) or not integer(item.get("quantity"), 1): return false
	return true

static func refund(value: Dictionary) -> bool:
	if not only(value, ["platform_order_id", "refund_operation_id", "result", "reason"]) or not identifier(value.get("platform_order_id")) or value.get("result") not in ["processed", "failed"]: return false
	if value.has("refund_operation_id") and not identifier(value.refund_operation_id): return false
	var reason: Variant = value.get("reason", "")
	return reason is String and reason.to_utf8_buffer().size() <= 512 and reason.strip_edges() == reason and not "\n" in reason and not "\r" in reason and not 0 in reason.to_utf8_buffer() and (value.result != "failed" or not reason.is_empty())

static func expiry(value: Variant) -> float:
	if not value is String: return 0.0
	# Older desktop hosts serialize UTC as +00:00. Keep whole-second expiry semantics.
	if value.ends_with("+00:00"):
		if Fields.timestamp_seconds(value) <= 0.0: return 0.0
		value = value.trim_suffix("+00:00") + "Z"
	if not value.ends_with("Z"): return 0.0
	return float(Time.get_unix_time_from_datetime_string(value.trim_suffix("Z").get_slice(".", 0)))
