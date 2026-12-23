class_name i18n
extends RefCounted
## Bundled game translations. Use text(key, default_text, params) from client UI.

const Catalog := preload("./message_catalog.gd")
const DEFAULT_PATH := "res://localization/messages.json"

class Events extends RefCounted:
	signal changed
	signal selection_changed(code: String)

static var _events := Events.new()
static var language_changed: Signal:
	get: return _events.changed
## Local extension to the 1.5.24 native overlay contract. A deliberate selection
## differs from a context refresh, including when the selected code is unchanged.
static var selection_changed: Signal:
	get: return _events.selection_changed
static var _selection := ""
static var _catalog: Catalog
static var _host_language := ""
static var _command_language := ""
static var _has_command_language := false

static func text(key: String, default_text: String, params: Dictionary = {}) -> String:
	_ensure_loaded()
	return _catalog.text(language(), key, default_text, params)

static func language() -> String:
	_ensure_loaded()
	if not _selection.is_empty(): return _selection
	return _command_language if _has_command_language else _host_language

static func _ensure_loaded() -> void:
	if _catalog != null: return
	_catalog = Catalog.new()
	_catalog.load_file(str(ProjectSettings.get_setting("gamewave/i18n/messages_path", DEFAULT_PATH)))
	if not OS.has_feature("web"):
		var args := OS.get_cmdline_user_args()
		var index := 0
		while index < args.size():
			var argument := args[index]
			if argument == "--language" or argument.begins_with("--language="):
				_has_command_language = true
				var value := ""
				if argument != "--language":
					value = argument.trim_prefix("--language=")
				elif index + 1 < args.size() and not args[index + 1].begins_with("--"):
					index += 1
					value = args[index]
				_command_language = _validated_language(value)
			index += 1

static func selection() -> String:
	return _selection

## Native overlay entry point. Invalid requests leave the previous choice intact.
static func set_language(value: Variant) -> bool:
	if not value is String or value.is_empty(): return false
	return select_language(value)

## The game picker shares the overlay selection. Empty resumes the latest context.
static func select_language(code: String) -> bool:
	var normalized := _canonical_language(code)
	if not code.is_empty() and normalized in ["", "ar", "fil"]: return false
	var previous := language()
	if normalized == _selection: return true
	_selection = normalized
	_events.selection_changed.emit(normalized)
	if previous != language(): _events.changed.emit()
	return true

static func _canonical_language(value: Variant) -> String:
	if not value is String: return ""
	var tag := String(value).strip_edges().to_lower().replace("_", "-")
	if tag in ["zh-tw", "zh-hant", "zh-hk", "zh-mo"] or tag.begins_with("zh-hant-"):
		return "zh-hant"
	var base := tag.get_slice("-", 0)
	return base if base in Catalog.LANGUAGES else ""

## Internal host boundary. Games do not need to call this or handle launch data.
static func _receive_language(value: Variant) -> void:
	var previous := language()
	if _has_command_language: return
	_host_language = _validated_language(value)
	if previous != language(): _events.changed.emit()

static func _validated_language(value: Variant) -> String:
	var normalized := _canonical_language(value)
	if not normalized.is_empty(): return normalized
	if value != null and (not value is String or not value.is_empty()):
		_catalog._warn("language", "Unsupported language; using caller defaults")
	elif _has_command_language:
		_catalog._warn("language", "Empty command language; using caller defaults")
	return ""
