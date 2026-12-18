extends RefCounted

## Internal browser visibility observation; no network or gameplay ownership.
class Snapshot extends RefCounted:
	var hidden := false
	var background_generation := -1
	func interrupted_by(current: Snapshot) -> bool:
		return current.hidden or (background_generation >= 0 and current.background_generation > background_generation)

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const CapabilitySnapshot := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_snapshot.gd")
static var _managed_lifecycle: RefCounted
const _WebHost := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_host.gd")

static func environment_status(require_fresh: bool = false) -> Dictionary:
	var host := Launch.view()
	if host != null:
		if require_fresh:
			var context := Launch.context()
			var capabilities: Variant = context.get("capabilities")
			if capabilities is Dictionary and capabilities.get("read_canvas_focus") == 1:
				return _read_canvas_focus(host, context.generation)
		if _managed_lifecycle == null: _managed_lifecycle = CapabilitySnapshot.new("lifecycle.state")
		return _managed_lifecycle.current(require_fresh)
	return _WebHost.call_json("environment.status", {}) if OS.has_feature("web") else {}

# The synchronous focus read must neither drain lifecycle changes nor
# resubscribe for every input. Only hosts without it use the old refresh.
static func _read_canvas_focus(host: Object, generation: Variant) -> Dictionary:
	if not host.has_method("read_canvas_focus"): return {}
	var sample: Variant = host.call("read_canvas_focus")
	if not Launch.matches(host, generation) or not sample is Dictionary \
			or sample.get("generation") != generation or not sample.get("canvas_focused") is bool:
		return {}
	return sample

static func visibility() -> String:
	if not OS.has_feature("web"): return "native"
	var value: Variant = environment_status().get("visibility")
	return value if value is String and value in ["visible", "hidden"] else "unknown"

static func page_in_foreground(blurred: bool) -> bool:
	if Launch.view() == null and not _WebHost.is_configured():
		return _WebHost.standalone_page_in_foreground()
	# A cached positive snapshot may predate the blur, especially before
	# the first resumed frame. Read both facts from one current host sample.
	var status := environment_status(true)
	if status.get("visibility") != "visible": return false
	if not status.has("canvas_focused"): return not blurred
	var focused: Variant = status.canvas_focused
	return focused is bool and focused

func read() -> Snapshot:
	return decode(environment_status())

static func decode(data: Variant) -> Snapshot:
	var snapshot := Snapshot.new()
	if not data is Dictionary: return snapshot
	snapshot.hidden = data.get("visibility") == "hidden"
	var generation: Variant = data.get("background_generation")
	if (generation is int or generation is float) and generation >= 0 and generation < 9007199254740991 and float(int(generation)) == float(generation):
		snapshot.background_generation = int(generation)
	return snapshot
