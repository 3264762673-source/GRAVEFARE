extends RefCounted
## Reads a game-owned mock product catalog packed as a plain JSON file.

const MAX_BYTES := 2 * 1024 * 1024
const MAX_PAGE_SIZE := 100
const MAX_SAFE_INTEGER := 9007199254740991
const OPTIONS := ["product_ids", "page_size", "cursor"]

var _path: String

func _init(path: String) -> void:
	_path = path

func products(options: Dictionary) -> Dictionary:
	var selected: Variant = options.get("product_ids", [])
	var size: Variant = options.get("page_size", MAX_PAGE_SIZE)
	var cursor: Variant = options.get("cursor", "")
	if options.keys().any(func(key: Variant) -> bool: return key not in OPTIONS):
		return _error(-4, "INVALID_INPUT")
	if not selected is Array or selected.size() > MAX_PAGE_SIZE or selected.any(func(id: Variant) -> bool: return not _is_id(id)):
		return _error(-4, "INVALID_INPUT")
	if not size is int or size < 1 or size > MAX_PAGE_SIZE or not cursor is String:
		return _error(-4, "INVALID_INPUT")
	if not cursor.is_empty() and (not selected.is_empty() or not cursor.is_valid_int() or cursor != str(int(cursor)) or int(cursor) < 1):
		return _error(-4, "INVALID_INPUT")
	var result := _load()
	if result.code != 0:
		return result
	var items: Array = result.data.products
	if not selected.is_empty():
		var wanted := {}
		for id: String in selected:
			wanted[id] = true
		return _result(items.filter(func(item: Dictionary) -> bool: return wanted.has(item.product_id)))
	var offset := 0 if cursor.is_empty() else int(cursor)
	if offset >= items.size() and offset != 0:
		return _error(-4, "INVALID_INPUT")
	var end := mini(offset + size, items.size())
	return _result(items.slice(offset, end), str(end) if end < items.size() else null)

## Resolve a purchase against the same file used to quote it.
func resolve_purchase(product: Dictionary) -> Dictionary:
	var result := _load(true)
	if result.code != 0:
		return result
	for item: Dictionary in result.data.products:
		if item.product_id == product.get("product_id") and item.product_version == product.get("product_version"):
			if not item.purchasable:
				return _error(-4, "PRODUCT_OFFLINE")
			return {"code": 0, "data": item}
	return _error(-4, "PRODUCT_VERSION_CHANGED")

func _load(for_purchase: bool = false) -> Dictionary:
	if not _path.begins_with("res://") or _path.get_extension() != "json" or _path != _path.simplify_path():
		return _error(-4, "INVALID_INPUT")
	var file := FileAccess.open(_path, FileAccess.READ)
	if file == null:
		return _error(-6, "MOCK_CATALOG_UNAVAILABLE")
	if file.get_length() > MAX_BYTES:
		return _error(-7, "MOCK_CATALOG_INVALID")
	var parsed := JSON.new()
	if parsed.parse(file.get_as_text()) != OK or not parsed.data is Dictionary or not parsed.data.get("products") is Array:
		return _error(-7, "MOCK_CATALOG_INVALID")
	var catalog: Dictionary = parsed.data
	var release := catalog.has("game_id") or catalog.has("catalog_version")
	if release:
		if not _is_id(catalog.get("game_id")) or not _is_id(catalog.get("catalog_version")):
			return _error(-7, "MOCK_CATALOG_INVALID")
		if catalog.get("next_page_token", "") != "" or catalog.products.is_empty() or catalog.products.size() > 1000:
			return _error(-7, "MOCK_CATALOG_INVALID")
	var known_ids := {}
	var items: Array[Dictionary] = []
	for item: Variant in catalog.products:
		if not item is Dictionary or not _is_id(item.get("product_id")) or known_ids.has(item.product_id):
			return _error(-7, "MOCK_CATALOG_INVALID")
		known_ids[item.product_id] = true
		var quote: Dictionary
		if release:
			quote = _release_quote(item, catalog.catalog_version, for_purchase)
			if quote.is_empty():
				return _error(-7, "MOCK_CATALOG_INVALID")
		else:
			var price: Variant = item.get("current_price_diamonds")
			if not _is_id(item.get("product_version")) or not _valid_integer(price) or not item.get("purchasable") is bool:
				return _error(-7, "MOCK_CATALOG_INVALID")
			quote = {"product_id": item.product_id, "product_version": item.product_version,
				"current_price_diamonds": int(price), "purchasable": item.purchasable}
		if not for_purchase:
			quote["icon_url"] = item.get("icon_url")
			var localized: Variant = item.get("translations")
			var language := i18n.language()
			for field: String in ["name", "description"]:
				quote[field] = item.get(field)
				if localized is Dictionary:
					for locale: String in ["en", language]:
						var translation: Variant = localized.get(locale)
						if translation is Dictionary and translation.get(field) is String and not translation[field].is_empty():
							quote[field] = translation[field]
		items.append(quote)
	return _result(items)

static func _release_quote(item: Dictionary, catalog_version: String, for_purchase: bool) -> Dictionary:
	var price: Variant = item.get("declared_price_diamonds")
	var delivery: Variant = item.get("delivery_items")
	if not _valid_integer(price) or price < 1 or price > 900000 or item.get("status") not in ["on_sale", "off_sale"]:
		return {}
	if item.get("type") not in ["consumable", "non_consumable"] or not delivery is Array or delivery.is_empty() or delivery.size() > 20:
		return {}
	var grants: Array[Dictionary] = []
	var seen := {}
	for resource: Variant in delivery:
		if not resource is Dictionary or not _is_id(resource.get("resource_id")) or seen.has(resource.resource_id):
			return {}
		var quantity: Variant = resource.get("quantity")
		if not _valid_integer(quantity) or quantity < 1 or quantity > 1000000000:
			return {}
		seen[resource.resource_id] = true
		grants.append({"asset_id": resource.resource_id, "quantity": int(quantity)})
	var purchase_item := item.duplicate()
	purchase_item.erase("description")
	purchase_item.erase("translations")
	var quote := {"product_id": item.product_id,
		"product_version": JSON.stringify([catalog_version, purchase_item]).sha256_text(),
		"current_price_diamonds": int(price), "purchasable": item.status == "on_sale"}
	if for_purchase:
		quote["grant_items"] = grants
		quote["product_type"] = item.type
	return quote

static func _is_id(value: Variant) -> bool:
	return value is String and not value.is_empty() and value.strip_edges() == value

static func _valid_integer(value: Variant) -> bool:
	return (value is float or value is int) and value >= 0 and value <= MAX_SAFE_INTEGER and value == floorf(value)

static func _result(items: Array, cursor: Variant = null) -> Dictionary:
	return {"code": 0, "message": "ok", "data": {"products": items, "next_cursor": cursor}}

static func _error(code: int, symbol: String) -> Dictionary:
	return {"code": code, "error": symbol, "message": symbol}
