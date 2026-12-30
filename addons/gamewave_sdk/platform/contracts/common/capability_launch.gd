# The runtime registers its Host before SDK autoloads are initialized.
extends RefCounted

const ABI := "gw.capabilities/1"

# Legacy native hosts have no capability view. Capture their registration
# without calling into the host or retaining a retired bridge.
static func registered_host_id() -> int:
	return Engine.get_singleton("GameWaveHost").get_instance_id() if Engine.has_singleton("GameWaveHost") else 0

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

# Only an advertised launch view opts into the capability ABI. A malformed
# view must never fall back to a legacy bridge or unmanaged credentials.
static func is_unsupported_host() -> bool:
	return view() != null and not is_configured()

static func unsupported_host_code() -> String:
	return "HOST_ABI_INVALID" if is_unsupported_host() else ""

static func unsupported_host_message() -> String:
	return "The GameWave host launch view is invalid." if is_unsupported_host() else ""

static func _is_isolated_desktop() -> bool:
	if OS.has_feature("web") or OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios"):
		return false
	return _read().get("resource_pack_root") == "user://gamewave-resource-packs"

static func host() -> Object:
	if not is_configured() or not Engine.has_singleton("GameWaveHost"):
		return null
	return Engine.get_singleton("GameWaveHost")

static func matches(expected_host: Variant, generation: Variant) -> bool:
	# Reading app_context can replace the singleton and still return the old
	# generation. Check identity on both sides without a second context read.
	return generation != null and _same_host(expected_host) \
		and _read().get("generation") == generation and _same_host(expected_host)

static func _same_host(expected_host: Variant) -> bool:
	return is_instance_valid(expected_host) and Engine.has_singleton("GameWaveHost") \
		and Engine.get_singleton("GameWaveHost") == expected_host

static func initial_state(topic: String) -> Dictionary:
	var states: Variant = _read().get("initial_state")
	var snapshot: Variant = states.get(topic) if states is Dictionary else null
	return snapshot.duplicate(true) if snapshot is Dictionary else {}
