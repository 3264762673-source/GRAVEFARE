extends RefCounted

enum Page { UNKNOWN, HIDDEN, VISIBLE, FOCUSED }

## Internal browser visibility observation; no network or gameplay ownership.
class Snapshot extends RefCounted:
	var hidden := false
	var background_generation := -1
	var observed_ms := Time.get_ticks_msec()
	func interrupted_by(current: Snapshot) -> bool:
		return current.hidden or (background_generation >= 0 and current.background_generation > background_generation)

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const CapabilitySnapshot := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_snapshot.gd")
static var _managed_lifecycle: RefCounted
const _WebHost := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_host.gd")

static func _lifecycle(refresh: bool) -> Dictionary:
	if _managed_lifecycle == null: _managed_lifecycle = CapabilitySnapshot.new("lifecycle.state")
	return _managed_lifecycle.current(refresh)

static func environment_status() -> Dictionary:
	if Launch.view() != null: return _lifecycle(false)
	return _WebHost.call_json("environment.status", {}) if OS.has_feature("web") else {}

# Keep a legacy subscription on steady foreground samples. After a blur or
# gap and at dispatch, only a fresh observation can confirm a return.
static func _focus_status(host: Object, refresh_lifecycle: bool) -> Dictionary:
	if host == null: return _WebHost.call_json("environment.status", {})
	var context := Launch.context()
	var capabilities: Variant = context.get("capabilities")
	if not capabilities is Dictionary or capabilities.get("read_canvas_focus") != 1:
		return _lifecycle(refresh_lifecycle)
	var generation: Variant = context.generation
	if not host.has_method("read_canvas_focus"): return {}
	var sample: Variant = host.call("read_canvas_focus")
	if not Launch.matches(host, generation) or not sample is Dictionary \
			or sample.get("generation") != generation:
		return {}
	# A direct capability must provide a boolean. Missing focus in an
	# otherwise valid snapshot can still prove visibility, never ownership.
	if not sample.get("canvas_focused") is bool:
		return {"visibility": sample.get("visibility"), "canvas_focused": false}
	return sample

static func visibility() -> String:
	if not OS.has_feature("web"): return "native"
	var value: Variant = environment_status().get("visibility")
	return value if value is String and value in ["visible", "hidden"] else "unknown"

static func page_state(blurred: bool, refresh_lifecycle := true) -> Page:
	var host := Launch.view()
	# Read visibility and canvas ownership together. A retired generation
	# proves neither. Only older hosts can omit the canvas field.
	var status := _WebHost.standalone_page_status() if host == null and not _WebHost.is_configured() \
		else _focus_status(host, refresh_lifecycle)
	if status.get("visibility") == "hidden": return Page.HIDDEN
	if status.get("visibility") != "visible": return Page.UNKNOWN
	if not status.has("canvas_focused"):
		return Page.VISIBLE if blurred else Page.FOCUSED
	var focused: Variant = status.canvas_focused
	return Page.FOCUSED if focused is bool and focused else Page.VISIBLE

static func page_in_foreground(blurred: bool, refresh_lifecycle := true) -> bool:
	return page_state(blurred, refresh_lifecycle) == Page.FOCUSED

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
