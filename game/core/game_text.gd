class_name GameText
extends RefCounted
## The SDK owns host language and formatting. Keep the game's English fallback
## and debug previews consistent across menus, live radio and checkpoint prompts.

const LANGUAGES: Array[String] = ["en", "id", "ja", "ko", "de", "fr", "es", "pt", "ru", "it", "pl", "zh", "zh-TW"]
const CATALOG_LIMIT: int = 8 * 1024 * 1024

class Events extends RefCounted:
	signal changed

static var _events: Events = Events.new()
static var language_changed: Signal:
	get:
		language()
		return _events.changed
static var _active: String = ""
static var _preview: String = ""
static var _launch: String = ""
static var _catalog: Dictionary = {}
static var _loaded: bool = false
static var _available: Dictionary[String, bool] = {}
static var _reported: Dictionary[String, bool] = {}
static var _checked: Dictionary[String, String] = {}
static var _slot: RegEx = RegEx.create_from_string("\\{([a-zA-Z_][a-zA-Z_0-9]*)\\}")
static var _tag: RegEx = RegEx.create_from_string("^[a-z]{2,3}(-[a-z0-9]{1,8})*$")


static func resolve(code: String, preview_only: bool = false) -> String:
	var tag: String = code.strip_edges().to_lower().replace("_", "-")
	if _tag.search(tag) == null:
		return "en"
	var primary: String = tag.get_slice("-", 0)
	if primary == "zh":
		if not preview_only:
			return "en"
		return "zh-TW" if tag in ["zh-tw", "zh-hk", "zh-mo"] or tag.begins_with("zh-hant") else "zh"
	if tag in LANGUAGES:
		return tag
	return primary if primary in LANGUAGES else "en"


static func language() -> String:
	if _active.is_empty():
		var sdk: String = i18n.language()
		_read_launch_hint()
		i18n.language_changed.connect(_host_changed)
		_select(sdk)
	return _active


## 1.5.12 can discard a regional code or it/pl before language() returns.
## Only retain an explicit launch hint until a host language event arrives.
static func _read_launch_hint() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for index: int in args.size():
		var arg: String = args[index]
		if OS.has_feature("web"):
			if arg.begins_with("--game-locale="):
				_launch = arg.trim_prefix("--game-locale=")
		elif arg.begins_with("--language="):
			_launch = arg.trim_prefix("--language=")
		elif arg == "--language":
			_launch = args[index + 1] if index + 1 < args.size() else ""
		elif OS.is_debug_build() and arg.begins_with("--preview-language="):
			_preview = arg.trim_prefix("--preview-language=")


static func _host_changed() -> void:
	_launch = ""
	_select(i18n.language())


## Debug-only inspection keeps the host and saved preferences untouched.
static func preview(code: String = "") -> void:
	if OS.is_debug_build():
		language()
		_preview = code
		_select(i18n.language())


static func _select(sdk: String) -> void:
	var target: String = resolve(sdk if not sdk.is_empty() else _launch)
	if not _preview.is_empty():
		target = resolve(_preview, true)
	if target != "en":
		_ensure_catalog()
		if not _available.has(target):
			_warn_once("pack " + target)
			target = "en"
	var previous: String = _active
	_active = target
	_checked.clear()
	var locale: String = {"zh": "zh_CN", "zh-TW": "zh_TW", "pt": "pt_BR"}.get(target, target)
	TranslationServer.set_locale(locale)
	if OS.has_feature("web"):
		var document: JavaScriptObject = JavaScriptBridge.get_interface("document")
		if document != null:
			document.documentElement.lang = locale.replace("_", "-")
	if previous != "" and previous != target:
		_events.changed.emit()


## Avoid a second JSON parse on the English startup path. The game needs
## its own availability check and access to entries outside the SDK's list.
static func _ensure_catalog() -> void:
	if _loaded:
		return
	_loaded = true
	var path: String = ProjectSettings.get_setting("gamewave/i18n/messages_path", "res://localization/messages.json")
	if not path.begins_with("res://") or not path.ends_with(".json") or path != path.simplify_path():
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > CATALOG_LIMIT:
		return
	var data: Variant = JSON.parse_string(file.get_as_text())
	if not data is Dictionary or data.get("schema_version") != 1 or data.get("source_language") != "en":
		return
	if not data.get("messages") is Dictionary:
		return
	_catalog = data.messages
	for entry: Variant in _catalog.values():
		if not entry is Dictionary or not entry.get("translations") is Dictionary:
			continue
		for code: String in entry.translations:
			if code not in LANGUAGES or _available.has(code):
				continue
			var value: Variant = entry.translations[code]
			if value is String and not value.strip_edges().is_empty():
				_available[code] = true
		if _available.size() == LANGUAGES.size():
			break


static func _warn_once(item: String) -> void:
	if not _reported.has(item) and _reported.size() < 128:
		_reported[item] = true
		push_warning("GameText: missing or invalid %s, using English" % item)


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
	var code: String = language()
	if code == "en":
		return _format(default_text, params)
	var entry: Variant = _catalog.get(key)
	var translated: Variant = null
	if entry is Dictionary and entry.get("translations") is Dictionary:
		translated = entry.translations.get(code)
	if not translated is String or translated.strip_edges().is_empty():
		_warn_once(code + "/" + key)
		return _format(default_text, params)
	if i18n.language() == code:
		return i18n.text(key, default_text, params)
	# All preview and extended-locale entries use invariant quantity labels.
	if _checked.get(key) != default_text:
		var plain: String = _slot.sub(translated, "", true)
		if "{" in plain or "}" in plain or _slots(translated) != _slots(default_text):
			_warn_once(code + "/" + key)
			return _format(default_text, params)
		_checked[key] = default_text
	return _format(translated, params)


static func _slots(value: String) -> Array[String]:
	var names: Array[String] = []
	for hit: RegExMatch in _slot.search_all(value):
		names.append(hit.get_string(1))
	names.sort()
	return names


## Interpolate once so braces in player names and nested labels stay literal.
static func _format(value: String, params: Dictionary) -> String:
	if not "{" in value:
		return value
	var result: String = ""
	var start: int = 0
	for hit: RegExMatch in _slot.search_all(value):
		result += value.substr(start, hit.get_start() - start)
		result += str(params.get(hit.get_string(1), hit.get_string()))
		start = hit.get_end()
	return result + value.substr(start)
