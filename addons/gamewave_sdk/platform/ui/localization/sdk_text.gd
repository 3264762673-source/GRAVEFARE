class_name SdkText
extends RefCounted
## Internal SDK UI catalog. Deliberately separate from the game's messages_path.
const Catalog := preload("./message_catalog.gd")
const _MESSAGES_PATH := "res://addons/gamewave_sdk/platform/ui/localization/sdk_messages.gd"
const Binding := preload("./text_binding.gd")
static var _catalog: Catalog

static func text(key: String, fallback: String, params: Dictionary = {}) -> String:
	if key.is_empty(): return fallback
	_prepare_catalog()
	return _catalog.text(i18n.language(), key, fallback, params)

static func _prepare_catalog() -> void:
	if _catalog == null:
		_catalog = Catalog.new()
		_catalog.source_language = "en"
		var messages := load(_MESSAGES_PATH) as GDScript
		var entries: Variant = messages.get_script_constant_map().get("ENTRIES", {}) if messages != null else {}
		_catalog._messages = entries if entries is Dictionary else {}

## Called only by SDK-owned controls, never traverses a game's scene tree.
## A renderer updates text in place: no dialog rebuild, lost draft or input reset.
static func assign(control: Node, property: String, value: Variant) -> void:
	var key := "_sdk_text_" + property
	var binding: Node = control.get_meta(key) if control.has_meta(key) else null
	if value is Callable:
		if not is_instance_valid(binding):
			binding = Binding.new()
			binding.property = property
			control.set_meta(key, binding)
			control.add_child(binding)
		binding.renderer = value
		binding.refresh()
	else:
		if is_instance_valid(binding):
			control.remove_meta(key)
			control.remove_child(binding)
			binding.queue_free()
		control.set(property, str(value))

## Apply only to an SDK-owned UI root. Descendants inherit direction; gameplay is untouched.
static func bind_layout(control: Control) -> void:
	assign(control, "layout_direction", func() -> int:
		return Control.LAYOUT_DIRECTION_LTR)
