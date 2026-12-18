class_name i18n
extends RefCounted
## Bundled game translations. Use text(key, default_text, params) from client UI.

const Catalog := preload("./message_catalog.gd")
const DEFAULT_PATH := "res://localization/messages.json"

class Events extends RefCounted:
	signal changed

static var _events := Events.new()
static var language_changed: Signal:
	get: return _events.changed
static var _catalog: Catalog
static var _host_language := ""
static var _command_language := ""
static var _has_command_language := false

static func text(key: String, default_text: String, params: Dictionary = {}) -> String:
	_ensure_loaded()
	return _catalog.text(language(), key, default_text, params)

static func language() -> String:
	_ensure_loaded()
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

## Internal host boundary. Games do not need to call this or handle launch data.
static func _receive_language(value: Variant) -> void:
	var previous := language()
	if _has_command_language: return
	_host_language = _validated_language(value)
	if previous != language(): _events.changed.emit()

static func _validated_language(value: Variant) -> String:
	if value is String and value in Catalog.LANGUAGES: return value
	if value != null and (not value is String or not value.is_empty()):
		_catalog._warn("language", "Unsupported language; using caller defaults")
	elif _has_command_language:
		_catalog._warn("language", "Empty command language; using caller defaults")
	return ""
