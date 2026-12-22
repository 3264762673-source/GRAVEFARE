class_name GameText
extends RefCounted
## Game-owned selection. An empty preference follows the host, even during fallback.

const OPTIONS := {
	"": "Use GameWave app language", "en": "English", "zh": "简体中文",
	"ja": "日本語", "ko": "한국어", "id": "Bahasa Indonesia", "de": "Deutsch",
	"fr": "Français", "es": "Español", "pt": "Português (Brasil)", "ru": "Русский",
	"it": "Italiano", "pl": "Polski", "ro": "Română", "tr": "Türkçe", "th": "ไทย",
	"nl": "Nederlands", "zh-TW": "繁體中文",
}
const PREFS := "user://game_language.cfg"

class Events extends RefCounted:
	signal changed

static var _events := Events.new()
static var language_changed: Signal:
	get: return _events.changed
static var preference := ""
static var _active := "en"
static var _ready := false
static var _messages: Dictionary
static var _available: Dictionary
static var _warnings: Dictionary
static var _placeholder := RegEx.create_from_string("\\{([A-Za-z_][A-Za-z0-9_]*)\\}")


static func _initialize() -> void:
	if _ready:
		return
	_ready = true
	var cfg := ConfigFile.new()
	if cfg.load(PREFS) == OK:
		var saved: Variant = cfg.get_value("ui", "language", "")
		if saved is String and OPTIONS.has(saved):
			preference = saved
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://localization/messages.json"))
	if data is Dictionary and data.get("messages") is Dictionary:
		_messages = data.messages
		for entry: Dictionary in _messages.values():
			for code: String in entry.translations:
				if not str(entry.translations[code]).strip_edges().is_empty():
					_available[code] = true
	i18n.language_changed.connect(_host_changed)
	_active = _resolve()


static func _host_language() -> String:
	var code := i18n.language()
	# The installed SDK rejects regional variants and newer codes before exposing them.
	# Preserve native Studio previews without inspecting the private host context.
	if code.is_empty() and not OS.has_feature("web"):
		var args := OS.get_cmdline_user_args()
		for index in args.size():
			if args[index].begins_with("--language="):
				code = args[index].trim_prefix("--language=")
			elif args[index] == "--language" and index + 1 < args.size():
				code = args[index + 1]
	return code


static func match_host(raw: String) -> String:
	var code := raw.strip_edges().to_lower().replace("_", "-")
	var base := code.get_slice("-", 0)
	if base == "zh":
		return "en"
	if not base.is_empty() and OPTIONS.has(base):
		return base
	_warn_once("Unsupported or empty host language: " + raw)
	return "en"


static func _resolve() -> String:
	var target := match_host(_host_language()) if preference.is_empty() else preference
	if not _available.has(target):
		_warn_once("Missing language pack: " + target)
		return "en"
	return target


static func _host_changed() -> void:
	if preference.is_empty():
		_refresh()


static func _refresh() -> void:
	_active = _resolve()
	language_changed.emit()


static func select(code: String) -> void:
	_initialize()
	if not OPTIONS.has(code):
		return
	var cfg := ConfigFile.new()
	cfg.set_value("ui", "language", code)
	if cfg.save(PREFS) != OK:
		push_warning("Cannot persist game language")
	preference = code
	_refresh()


static func language() -> String:
	_initialize()
	return _active


static func text(key: String, default_text: String, params: Dictionary = {}) -> String:
	_initialize()
	var template := default_text
	var entry: Dictionary = _messages.get(key, {})
	var translations: Dictionary = entry.get("translations", {})
	var translated: String = translations.get(_active, "")
	if translated.strip_edges().is_empty():
		_warn_once("Missing translation: " + _active + "/" + key)
		translated = translations.get("en", "")
	if not translated.is_empty():
		template = translated
	if params.is_empty() or not "{" in template:
		return template
	# Substitute only original tokens. Player names may themselves contain braces.
	var result := ""
	var cursor := 0
	for token: RegExMatch in _placeholder.search_all(template):
		result += template.substr(cursor, token.get_start() - cursor)
		result += str(params.get(token.get_string(1), token.get_string()))
		cursor = token.get_end()
	return result + template.substr(cursor)


static func _warn_once(message: String) -> void:
	if not _warnings.has(message):
		_warnings[message] = true
		push_warning(message)
