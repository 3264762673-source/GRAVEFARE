# The Player owns each binding and its input nodes. The stock editor uses the CLI-installed provider.
extends RefCounted

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const EDITOR_PROVIDER := "res://.godot/gamewave/player_input/provider.gd"

static func bind_player_input(kind: String, owner: Object, options: Dictionary) -> Object:
	var provider := _find_provider()
	return provider.call(&"bind_player_input", kind, owner, options) if provider != null else null

# The v1 host device binding handles confirmation, timeout and release. Arm its
# capture state directly so a menu gesture never enters the gameplay action router.
static func request_mouse_capture(binding: Node) -> bool:
	var device := binding.get(&"devices") as RefCounted
	if device == null or not device.has_method(&"release_capture") \
			or not (device.get(&"_mouse_look_active") is bool) \
			or not (device.get(&"capture_failed") is bool) \
			or not (device.get(&"_capture_pending") is int) \
			or not (device.get(&"_owns_capture") is bool):
		return false
	device.set(&"_mouse_look_active", true)
	device.set(&"capture_failed", false)
	device.set(&"_capture_pending", Time.get_ticks_msec() + 500)
	device.set(&"_owns_capture", true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	return true

static func _find_provider() -> Object:
	if Launch.view() != null:
		var capabilities: Variant = Launch.context().get("capabilities")
		if not capabilities is Dictionary or capabilities.get("bind_player_input") != 1:
			return null
		var host := Launch.host()
		return host if is_instance_valid(host) and host.has_method("bind_player_input") else null
	var provider := _registered_provider()
	if provider == null and OS.has_feature("editor") and ResourceLoader.exists(EDITOR_PROVIDER):
		provider = ResourceLoader.load(EDITOR_PROVIDER)
	return provider if provider != null and provider.has_method(&"bind_player_input") else null

# The editor fallback loads more scripts on first bind. Never bind early
# just to prepare a preview, or race these reads with the MoveSync worker.
static func _needs_editor_provider() -> bool:
	return OS.has_feature("editor") and Launch.view() == null and _registered_provider() == null \
		and ResourceLoader.exists(EDITOR_PROVIDER)

static func _registered_provider() -> Object:
	var provider: Object
	if Engine.has_singleton("GameWaveHost"): provider = Engine.get_singleton("GameWaveHost")
	if provider == null or not provider.has_method(&"bind_player_input"):
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null: provider = tree.root.get_node_or_null("GameWaveInputRuntime")
	return provider if provider != null and provider.has_method(&"bind_player_input") else null
