class_name GameText
extends RefCounted
## SDK owns language selection, interpolation and translation fallback.
static var language_changed: Signal:
	get: return i18n.language_changed

## Legacy data-driven prompts have empty or historical caller text.
## Keep just English caller defaults from the one game catalog.
static var _defaults: Dictionary = {}
static var _loaded := false


static func language() -> String:
	var code := i18n.language()
	return code if not code.is_empty() else "en"


## Local notice arguments may bind a static label lookup to a weapon or key.
## Retain that lookup for queued notices without retaining the pickup node.
static func notice_text(key: StringName, source: String, params: Dictionary) -> String:
	var values: Dictionary = params.duplicate()
	for slot: Variant in values:
		if values[slot] is Callable:
			var label: Callable = values[slot]
			values[slot] = label.call()
	return text(String(key), source, values)


static func text(key: String, default_text: String, params: Dictionary = {}) -> String:
	if not _loaded:
		_loaded = true
		var file := FileAccess.open("res://localization/messages.json", FileAccess.READ)
		if file != null:
			var catalog: Variant = JSON.parse_string(file.get_as_text())
			if catalog is Dictionary and catalog.get("messages") is Dictionary:
				for id: String in catalog.messages:
					var row: Variant = catalog.messages[id]
					if row is Dictionary and row.get("translations") is Dictionary:
						var source: Variant = row.translations.get("en")
						if source is String and not source.strip_edges().is_empty():
							_defaults[id] = source
	return i18n.text(key, _defaults.get(key, default_text), params)
