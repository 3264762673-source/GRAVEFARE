class_name GameText
extends RefCounted
## Game-owned selection. An empty preference follows the host, even during fallback.

const OPTIONS := {
	"": "Use GameWave app language", "en": "English", "zh": "简体中文",
	"ja": "日本語", "ko": "한국어", "id": "Bahasa Indonesia", "de": "Deutsch",
	"fr": "Français", "es": "Español", "pt": "Português (Brasil)", "ru": "Русский",
	"it": "Italiano", "pl": "Polski", "ro": "Română", "tr": "Türkçe", "th": "ไทย",
	"nl": "Nederlands", "zh-hant": "繁體中文",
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
		if saved == "zh-TW": saved = "zh-hant"
		if saved is String and OPTIONS.has(saved):
			preference = saved
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://localization/messages.json"))
	if data is Dictionary and data.get("messages") is Dictionary:
		_messages = data.messages
		for entry: Dictionary in _messages.values():
			for code: String in entry.translations:
				if not str(entry.translations[code]).strip_edges().is_empty():
					_available[code] = true
	# A native selection may arrive before the first scene or before the save loads.
	var pending := i18n.selection()
	if pending.is_empty():
		i18n.select_language(preference)
	else:
		_store_selection(pending)
	i18n.selection_changed.connect(_selection_changed)
	i18n.language_changed.connect(_host_changed)
	_active = _resolve()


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
	var target := match_host(i18n.language()) if preference.is_empty() else preference
	if not _available.has(target):
		_warn_once("Missing language pack: " + target)
		return "en"
	return target


static func _host_changed() -> void:
	# A selection can also fire the SDK language event. Refresh the game only once.
	if preference.is_empty() and _active != _resolve():
		_refresh()


static func _refresh() -> void:
	_active = _resolve()
	language_changed.emit()


static func select(code: String) -> void:
	_initialize()
	if code == "zh-TW": code = "zh-hant"
	if OPTIONS.has(code):
		i18n.select_language(code)


static func _store_selection(code: String) -> void:
	preference = code
	var cfg := ConfigFile.new()
	cfg.set_value("ui", "language", code)
	if cfg.save(PREFS) != OK:
		push_warning("Cannot persist game language")


static func _selection_changed(code: String) -> void:
	_store_selection(code)
	_refresh()


static func language() -> String:
	_initialize()
	return _active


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
