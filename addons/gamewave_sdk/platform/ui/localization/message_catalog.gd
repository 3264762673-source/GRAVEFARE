extends RefCounted
## A game-owned, bundled catalog. No network, UI traversal or code execution.

const LANGUAGES := ["en", "id", "fil", "zh", "zh-hant", "de", "es", "fr", "it", "nl", "pl", "pt", "ru", "ja", "ko", "tr", "th", "vi", "ms", "ro", "uk", "bg", "sv", "no", "da", "hi", "bn", "ta", "te"]
const CATEGORIES := ["zero", "one", "two", "few", "many", "other"]
var source_language := ""
var _messages: Dictionary = {}
var _defaults: Dictionary = {}
var _warnings: Dictionary = {}
var _placeholder := RegEx.create_from_string("\\{([A-Za-z_][A-Za-z0-9_]*)\\}")

func load_file(path: String) -> void:
	_messages = {}
	source_language = ""
	if not path.begins_with("res://") or path.simplify_path() != path or path.get_extension() != "json":
		_warn("path", "Catalog must be a canonical res:// JSON path")
		return
	if not FileAccess.file_exists(path):
		_warn("file", "Catalog is absent; using caller defaults")
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 8 * 1024 * 1024:
		_warn("file", "Catalog is unreadable or exceeds 8 MiB")
		return
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		_warn("file", "Invalid catalog JSON; using caller defaults")
		return
	var data: Variant = parser.data
	if not data is Dictionary or typeof(data.get("schema_version")) not in [TYPE_INT, TYPE_FLOAT] or data.get("schema_version") != 1 or not data.get("source_language") in LANGUAGES or not data.get("messages") is Dictionary:
		_warn("schema", "Invalid catalog schema; using caller defaults")
		return
	source_language = data.source_language
	_messages = data.messages

func text(language: String, key: String, default_text: String, params: Dictionary = {}) -> String:
	if _defaults.has(key) and _defaults[key] != default_text:
		_warn("default:" + key, "Conflicting defaults for key: " + key)
		return _format(default_text, params, key)
	_defaults[key] = default_text
	var template := default_text
	if language in LANGUAGES and language != source_language:
		var entry: Variant = _messages.get(key)
		if entry != null:
			var translated := _translation(entry, language, key, default_text, params)
			if translated != "": template = translated
	return _format(template, params, key)

func _translation(entry: Variant, language: String, key: String, original: String, params: Dictionary) -> String:
	if not entry is Dictionary or not entry.get("translations") is Dictionary:
		_warn(key, "Invalid message: " + key)
		return ""
	var value: Variant = entry.translations.get(language)
	if value == null: return ""
	if value is String:
		if _valid_template(value) and _valid_template(original) and _names(value) == _names(original): return value
	elif value is Dictionary and value.get("other") is String and _valid_template(value.other):
		var argument: Variant = entry.get("plural")
		if argument is String and argument in _names(original):
			var count: Variant = params.get(argument)
			if typeof(count) != TYPE_INT or count < 0:
				_warn("count:" + key, "Plural count must be a nonnegative integer: " + key)
				return ""
			for category in value:
				if not category in CATEGORIES or not value[category] is String or not _valid_template(value[category]) or not _valid_template(original) or _names(value[category]) != _names(original):
					_warn(key, "Invalid plural forms or placeholders: " + key)
					return ""
			return value.get(plural_category(language, count), value.other)
	_warn(key, "Invalid translation or placeholder mismatch: " + key)
	return ""

## CLDR 48 cardinal rules restricted to nonnegative integers (v=0, e=0).
static func plural_category(language: String, count: int) -> String:
	match language:
		"en", "de", "nl", "bg", "sv", "no", "da", "ta", "te":
			return "one" if count == 1 else "other"
		"hi", "bn":
			return "one" if count == 0 or count == 1 else "other"
		"fr", "pt":
			if count == 0 or count == 1: return "one"
			return "many" if count > 0 and count % 1000000 == 0 else "other"
		"es", "it":
			if count == 1: return "one"
			return "many" if count > 0 and count % 1000000 == 0 else "other"
		"ru", "uk":
			var last := count % 10
			var last_two := count % 100
			if last == 1 and last_two != 11: return "one"
			if last >= 2 and last <= 4 and (last_two < 12 or last_two > 14): return "few"
			return "many"
		"pl":
			if count == 1: return "one"
			var last := count % 10
			var last_two := count % 100
			if last >= 2 and last <= 4 and (last_two < 12 or last_two > 14): return "few"
			return "many"
		"ro":
			if count == 1: return "one"
			var last_two := count % 100
			if count == 0 or (last_two >= 1 and last_two <= 19): return "few"
			return "other"
		"fil": return "other" if count % 10 in [4, 6, 9] else "one"
		_: return "other"

func _valid_template(template: String) -> bool:
	if template.strip_edges().is_empty(): return false
	var remainder := _placeholder.sub(template, "", true)
	return not "{" in remainder and not "}" in remainder

func _names(template: String) -> Array[String]:
	var result: Array[String] = []
	for found in _placeholder.search_all(template):
		var name := found.get_string(1)
		if not name in result: result.append(name)
	result.sort()
	return result

func _format(template: String, params: Dictionary, key: String) -> String:
	if not _valid_template(template) and not template.is_empty():
		_warn("template:" + key, "Malformed template; unmatched braces remain literal: " + key)
	# Walk the original template once; parameter contents are never re-expanded.
	var output := ""
	var cursor := 0
	for found in _placeholder.search_all(template):
		output += template.substr(cursor, found.get_start() - cursor)
		var name := found.get_string(1)
		var value: Variant = params.get(name)
		if not params.has(name) or not typeof(value) in [TYPE_STRING, TYPE_STRING_NAME, TYPE_INT, TYPE_FLOAT, TYPE_BOOL] or (typeof(value) == TYPE_FLOAT and not is_finite(value)):
			_warn("param:" + key + ":" + name, "Missing or invalid parameter: " + key + "." + name)
			output += found.get_string()
		else:
			output += str(value)
		cursor = found.get_end()
	return output + template.substr(cursor)

func _warn(key: String, message: String) -> void:
	if _warnings.has(key) or _warnings.size() >= 128: return
	_warnings[key] = true
	push_warning("i18n: " + message)
