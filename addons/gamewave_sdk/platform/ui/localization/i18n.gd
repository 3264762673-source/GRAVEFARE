class_name i18n
extends RefCounted
## Bundled game translations. Use text(key, default_text, params), language(), and
## language_changed from client UI. Language selection and runtime switching are
## owned by the platform host; do not add an in-game language switcher.

const Catalog := preload("./message_catalog.gd")
const DEFAULT_PATH := "res://localization/messages.json"

class Events extends RefCounted:
	signal changed
	signal selection_changed(code: String)

static var _events := Events.new()
static var language_changed: Signal:
	get: return _events.changed
static var selection_changed: Signal:
	get: return _events.selection_changed
static var _catalog: Catalog
static var _host_language := ""
static var _command_language := ""
static var _has_command_language := false
static var _runtime_language := ""
static var _has_runtime_language := false

static func text(key: String, default_text: String, params: Dictionary = {}) -> String:
	_ensure_loaded()
	return _catalog.text(language(), key, default_text, params)

static func language() -> String:
	_ensure_loaded()
	if _has_runtime_language: return _runtime_language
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

## Host-only runtime language override used by native platform hosts for overlay language switching.
## Game code must not call this method or build an in-game language switcher; calling it suppresses
## later host context updates and desynchronizes game UI from the platform overlay.
## Accepts exact platform 29-language codes (plus legacy "zh-TW" aliased to "zh-hant");
## invalid values keep the current language and return false.
static func set_language(value: Variant) -> bool:
	var previous := language()
	var normalized := _canonical_language(value)
	if normalized.is_empty():
		_catalog._warn("runtime_language", "Unsupported runtime language; keeping current language")
		return false
	return _apply_selection(previous, normalized)


## GRAVEFARE World edition only. A deliberate selection can match the host.
static func selection() -> String:
	return _runtime_language if _has_runtime_language else ""


static func select_language(code: String) -> bool:
	var normalized: String = _canonical_language(code)
	if not code.is_empty() and normalized.is_empty():
		return false
	return _apply_selection(language(), normalized)


static func _apply_selection(previous: String, normalized: String) -> bool:
	if selection() == normalized:
		return true
	_has_runtime_language = not normalized.is_empty()
	_runtime_language = normalized
	_events.selection_changed.emit(normalized)
	if previous != language():
		_events.changed.emit()
	return true

## Internal host boundary. Games do not need to call this or handle launch data.
static func _receive_language(value: Variant) -> void:
	var previous := language()
	if _has_command_language: return
	var validated := _validated_language(value)
	if validated.is_empty() and not _host_language.is_empty():
		return
	_host_language = validated
	if previous != language(): _events.changed.emit()

static func _canonical_language(value: Variant) -> String:
	if not value is String:
		return ""
	if value == "zh-TW":
		return "zh-hant"
	return value if value in Catalog.LANGUAGES else ""

static func _validated_language(value: Variant) -> String:
	var normalized := _canonical_language(value)
	if not normalized.is_empty():
		return normalized
	if value != null and (not value is String or not value.is_empty()):
		_catalog._warn("language", "Unsupported language; using caller defaults")
	elif _has_command_language:
		_catalog._warn("language", "Empty command language; using caller defaults")
	return ""
