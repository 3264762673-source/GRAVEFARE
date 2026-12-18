# The runtime registers its Host before SDK autoloads are initialized.
extends RefCounted

const ABI := "gw.capabilities/1"

static func view() -> Object:
	if not Engine.has_singleton("GameWaveHost"):
		return null
	var host := Engine.get_singleton("GameWaveHost")
	for property: Dictionary in host.get_property_list():
		if property.get("name") == &"app_context":
			return host
	return null

static func _read() -> Dictionary:
	var launch := view()
	if launch == null:
		return {}
	var value: Variant = launch.get("app_context")
	if not value is Dictionary or value.get("capability_abi") != ABI:
		return {}
	var generation: Variant = value.get("generation")
	if not (generation is int and generation > 0 or generation is String and not generation.is_empty()):
		return {}
	return value

static func context() -> Dictionary:
	return _read().duplicate(true)

static func is_configured() -> bool:
	return not _read().is_empty()

static func host() -> Object:
	if not is_configured() or not Engine.has_singleton("GameWaveHost"):
		return null
	return Engine.get_singleton("GameWaveHost")

static func matches(expected_host: Object, generation: Variant) -> bool:
	return generation != null and is_instance_valid(expected_host) and Engine.has_singleton("GameWaveHost") \
		and Engine.get_singleton("GameWaveHost") == expected_host and _read().get("generation") == generation

static func initial_state(topic: String) -> Dictionary:
	var states: Variant = _read().get("initial_state")
	var snapshot: Variant = states.get(topic) if states is Dictionary else null
	return snapshot.duplicate(true) if snapshot is Dictionary else {}
