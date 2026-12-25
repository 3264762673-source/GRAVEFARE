extends RefCounted
## The editable World keeps the original language preview and saved selection.
## Paid source replaces this whole module with the host-only implementation.

const OPTIONS := {
	"": "Follow GameWave",
	"en": "English",
	"zh": "简体中文",
	"ja": "日本語",
	"ko": "한국어",
	"id": "Bahasa Indonesia",
	"de": "Deutsch",
	"fr": "Français",
	"es": "Español",
	"pt": "Português (Brasil)",
	"it": "Italiano",
	"pl": "Polski",
	"ro": "Română",
	"tr": "Türkçe",
	"th": "ไทย",
	"nl": "Nederlands",
	"zh-hant": "繁體中文",
}
const PREFS := "user://game_language.cfg"
static var preference: String = ""


static func initialize(refresh: Callable) -> void:
	# An early, explicit overlay choice wins over a saved preference.
	var pending: String = i18n.selection()
	if not pending.is_empty() and OPTIONS.has(pending):
		_store(pending)
	else:
		var cfg := ConfigFile.new()
		if cfg.load(PREFS) == OK:
			var saved: Variant = cfg.get_value("ui", "language", "")
			if saved == "zh-TW":
				saved = "zh-hant"
			if saved is String and OPTIONS.has(saved) and i18n.select_language(saved):
				preference = saved
	i18n.selection_changed.connect(_changed.bind(refresh))


static func select(code: String) -> void:
	if code == "zh-TW":
		code = "zh-hant"
	if OPTIONS.has(code):
		i18n.select_language(code)


static func _changed(code: String, refresh: Callable) -> void:
	if not OPTIONS.has(code) or code == preference:
		return
	_store(code)
	refresh.call()


static func _store(code: String) -> void:
	preference = code
	var cfg := ConfigFile.new()
	var status: Error = cfg.load(PREFS)
	if status != OK and status != ERR_FILE_NOT_FOUND:
		push_warning("Cannot read existing language preference. The file was preserved.")
		return
	cfg.set_value("ui", "language", code)
	if cfg.save(PREFS) != OK:
		push_warning("Cannot persist game language")
