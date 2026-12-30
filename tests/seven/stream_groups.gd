extends SceneTree
## Catalog contract with and without the shared later pack. No network required.

class DeliveryProbe extends "res://game/greyline/quality/field_delivery.gd":
	var requests: Array = []

	func mounted(_group: String) -> bool:
		return false

	func _batch(groups: Array, _panel: Node = null, _epoch: int = -1, _current: Callable = Callable()) -> String:
		requests.append(groups.duplicate())
		return ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var delivery := DeliveryProbe.new()
	root.add_child(delivery)
	delivery._groups = {"station": [], "field": [], "map2": ["map2_00"], "report": ["report_00"]}
	delivery._catalog_error = false
	await delivery.prefetch(2)
	await delivery.require_groups(["field", "map2"], null, false)
	delivery._groups["later"] = ["later_00"]
	var original := ["field", "map2"]
	await delivery.prefetch(1)
	await delivery.prefetch(2)
	await delivery.require_groups(original, null, false)
	await delivery.prefetch(3)
	await delivery.prefetch(4)
	await delivery.prefetch(5)
	var expected := [
		["field", "map2"], ["field", "map2"], ["field", "map1"],
		["field", "map2", "later"], ["field", "map2", "later"]
	]
	var ok := delivery.requests == expected and original == ["field", "map2"]
	ok = ok and delivery._required_groups(["field", "map2", "later"]) == expected.back()
	ok = ok and delivery._required_groups(["field", "map5"]) == ["field", "map5", "report"]
	delivery._groups.merge({"route": [], "wings": [], "freight": []})
	ok = ok and delivery._required_groups(["field", "map1"]) == ["field", "map1"]
	ok = ok and delivery._required_groups(original) == expected.back()
	ok = ok and delivery._required_groups(["field", "map3"]) == ["field", "map3", "route", "freight"]
	ok = ok and delivery._required_groups(["field", "map4"]) == ["field", "map4", "route", "wings"]
	ok = ok and delivery._required_groups(["field", "map5"]) == ["field", "map5", "route", "freight", "wings", "report"]
	ok = ok and delivery._required_groups(["map3", "map4", "route"]) == ["map3", "map4", "route", "freight", "wings"]
	delivery._groups["showcase"] = ["showcase_00", "showcase_01", "showcase_02"]
	ok = ok and delivery._required_groups(["station"]) == ["station"]
	ok = ok and delivery._required_groups(["field", "map1"]) == ["field", "map1", "showcase"]
	ok = ok and delivery._required_groups(original) == ["field", "map2", "showcase", "later"]
	ok = ok and delivery._required_groups(["field", "showcase"]) == ["field", "showcase"]
	ok = ok and not await delivery.request_showcase(func() -> bool: return false)
	ok = ok and delivery.requests == expected
	ok = ok and await delivery.request_showcase(func() -> bool: return true)
	ok = ok and delivery.requests.back() == ["showcase"]
	print("STREAM_GROUP_RESULT ok=", ok, " requests=", delivery.requests)
	delivery.free()
	quit(0 if ok else 1)
