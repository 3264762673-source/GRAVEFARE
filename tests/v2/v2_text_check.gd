extends SceneTree
## D40-TEXT (docs/execution/D40-TEXT.md): V2 text keys and the game catalog. Headless.
##   1. Every v2.* key used by game code (i18n.text / GameState.notify calls, `[key, default]`
##      tables, and *_key / *_default pairs in .tres / .tscn resources) has one caller default and
##      an entry in res://localization/messages.json.
##   2. Every translation of those keys (zh, en, fr, es) is a valid template with exactly the
##      placeholder names of the code default, and the catalog's zh entry equals the default.
##   3. The catalog parses with schema_version 1 and every translation passes the same template
##      rule (no other key broken by this card).
##   4. M2 (V2Reliquary.tscn): both keys and both locked doors carry text_style v2; the classic
##      Door / KeyToken scenes default to classic; the three new V2 wording keys exist.
## Prints V2_TEXT_RESULT checks=N failures=M.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_text_check.gd --headless

const CATALOG := "res://localization/messages.json"
const LANGS: Array[String] = ["zh", "en", "fr", "es"]

var passes: int = 0
var failures: Array[String] = []
var data: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var catalog: Dictionary = _load_catalog()
	var messages: Dictionary = catalog.get("messages", {})
	var defaults: Dictionary = {}
	var conflicts: Dictionary = {}
	_scan("res://game", defaults, conflicts)
	data["v2_keys"] = defaults.size()
	_check(defaults.size() >= 200, "found the V2 keys in game code (%d)" % defaults.size())
	_check(
			conflicts.is_empty(),
			"one caller default per V2 key (conflicts: %s)" % str(conflicts.keys())
	)
	var missing: Array = []
	var bad: Array = []
	var zh_diff: Array = []
	for key: String in defaults:
		if not messages.has(key):
			missing.append(key)
			continue
		var default_text: String = defaults[key]
		var tr: Dictionary = (messages[key] as Dictionary).get("translations", {})
		for lang in LANGS:
			var t: Variant = tr.get(lang)
			if (
					not (t is String)
					or not _valid(String(t))
					or _names(String(t)) != _names(default_text)
			):
				bad.append("%s/%s" % [key, lang])
		if tr.get("zh") != default_text:
			zh_diff.append(key)
	data["missing"] = missing
	data["bad_templates"] = bad
	data["zh_differs"] = zh_diff
	_check(
			missing.is_empty(),
			"every V2 key is in the catalog (missing %d: %s)"
			% [missing.size(), str(missing.slice(0, 8))]
	)
	_check(
			bad.is_empty(),
			"zh/en/fr/es present with the default's placeholders (bad %d: %s)"
			% [bad.size(), str(bad.slice(0, 8))]
	)
	_check(
			zh_diff.is_empty(),
			"catalog zh equals the code default (differs %d: %s)"
			% [zh_diff.size(), str(zh_diff.slice(0, 8))]
	)
	# Whole catalog sanity: every string translation is a valid template.
	var invalid: Array = []
	for key: String in messages:
		var tr2: Variant = (messages[key] as Dictionary).get("translations")
		if not (tr2 is Dictionary):
			invalid.append(key)
			continue
		for lang: String in tr2:
			var t2: Variant = tr2[lang]
			if t2 is String and not _valid(String(t2)):
				invalid.append("%s/%s" % [key, lang])
	_check(
			invalid.is_empty(),
			"every catalog translation is a valid template (%s)" % str(invalid.slice(0, 8))
	)
	for key in [
		"v2.key.collected",
		"v2.door.denied",
		"v2.prompt.open_locked",
		"v2.key.red",
		"v2.key.blue",
	]:
		_check(messages.has(key), "catalog has %s" % key)
	_m2_style_check()
	_runtime_check()
	_finish()


func _load_catalog() -> Dictionary:
	var text := FileAccess.get_file_as_string(CATALOG)
	var parsed: Variant = JSON.parse_string(text)
	_check(parsed is Dictionary, "catalog parses as JSON")
	if not (parsed is Dictionary):
		return {}
	var cat: Dictionary = parsed
	_check(
			int(cat.get("schema_version", 0)) == 1 and cat.get("messages") is Dictionary,
			"catalog schema 1 with messages"
	)
	data["catalog_keys"] = (cat.get("messages", {}) as Dictionary).size()
	return cat


## Collect v2.* keys and their caller defaults from scripts and resources under `dir`.
func _scan(dir: String, defaults: Dictionary, conflicts: Dictionary) -> void:
	var call_re := RegEx.create_from_string(
			'(?:i18n\\.text|notify)\\(\\s*&?"(v2\\.[A-Za-z0-9_.]+)"\\s*,\\s*"((?:[^"\\\\]|\\\\.)*)"'
	)
	var table_re := RegEx.create_from_string(
			'\\[\\s*"(v2\\.[a-z0-9_.]+)"\\s*,\\s*"((?:[^"\\\\]|\\\\.)*)"\\s*\\]'
	)
	var key_re := RegEx.create_from_string('(\\w+)_key\\s*=\\s*"(v2\\.[A-Za-z0-9_.]+)"')
	for file in DirAccess.get_files_at(dir):
		var path := dir.path_join(file)
		if file.ends_with(".gd"):
			var s := FileAccess.get_file_as_string(path)
			for m in call_re.search_all(s) + table_re.search_all(s):
				_add(defaults, conflicts, m.get_string(1), _unescape(m.get_string(2)))
		elif file.ends_with(".tres") or file.ends_with(".tscn"):
			var s2 := FileAccess.get_file_as_string(path)
			for block in s2.split("\n["):
				for m in key_re.search_all(block):
					var field := m.get_string(1)
					var dm := RegEx.create_from_string(
							field + '_default\\s*=\\s*"((?:[^"\\\\]|\\\\.)*)"'
					).search(block)
					if dm != null:
						_add(defaults, conflicts, m.get_string(2), _unescape(dm.get_string(1)))
	for sub in DirAccess.get_directories_at(dir):
		_scan(dir.path_join(sub), defaults, conflicts)


func _add(defaults: Dictionary, conflicts: Dictionary, key: String, text: String) -> void:
	if defaults.has(key) and defaults[key] != text:
		conflicts[key] = [defaults[key], text]
		return
	defaults[key] = text


func _unescape(s: String) -> String:
	return s.replace('\\"', '"').replace("\\n", "\n").replace("\\\\", "\\")


func _names(s: String) -> Array:
	var out: Array = []
	for m in RegEx.create_from_string("\\{([A-Za-z_][A-Za-z0-9_]*)\\}").search_all(s):
		if not out.has(m.get_string(1)):
			out.append(m.get_string(1))
	out.sort()
	return out


## SDK template rule: braces only as {name} placeholders.
func _valid(s: String) -> bool:
	var stripped := RegEx.create_from_string("\\{[A-Za-z_][A-Za-z0-9_]*\\}").sub(s, "", true)
	return (
			not stripped.contains("{")
			and not stripped.contains("}")
			and not s.strip_edges().is_empty()
	)


func _m2_style_check() -> void:
	var m2: Node = (load("res://game/v2/reliquary/V2Reliquary.tscn") as PackedScene).instantiate()
	var keys := 0
	var doors := 0
	var classic_left := 0
	for node in m2.find_children("*", "", true, false):
		if not (&"text_style" in node):
			continue
		var style: StringName = node.get(&"text_style")
		if &"color_id" in node:
			keys += 1 if style == &"v2" else 0
			classic_left += 0 if style == &"v2" else 1
		elif &"required_key" in node and StringName(node.get(&"required_key")) != &"":
			doors += 1 if style == &"v2" else 0
			classic_left += 0 if style == &"v2" else 1
	m2.free()
	data["m2_v2_keys"] = keys
	data["m2_v2_doors"] = doors
	_check(
			keys == 2 and doors == 2 and classic_left == 0,
			"M2: 2 keys + 2 locked doors use the V2 wording (%d / %d, classic %d)"
			% [keys, doors, classic_left]
	)
	var door: Node = (load("res://game/level/Door.tscn") as PackedScene).instantiate()
	var key: Node = (load("res://game/level/KeyRed.tscn") as PackedScene).instantiate()
	_check(
			door.get(&"text_style") == &"classic" and key.get(&"text_style") == &"classic",
			"classic Door / KeyToken scenes default to the classic wording"
	)
	door.free()
	key.free()


## Runtime wording through i18n (source defaults): V2 vs classic door prompt.
func _runtime_check() -> void:
	var door: Node = (load("res://game/level/Door.tscn") as PackedScene).instantiate()
	door.set(&"required_key", &"red")
	var classic_prompt := String(door.call(&"interact_prompt"))
	door.set(&"text_style", &"v2")
	var v2_prompt := String(door.call(&"interact_prompt"))
	door.free()
	data["prompts"] = [classic_prompt, v2_prompt]
	_check(
			classic_prompt == "打开红色安全门",
			"classic locked-door prompt unchanged (%s)" % classic_prompt
	)
	_check(v2_prompt == "打开红色封印门", "V2 locked-door prompt (%s)" % v2_prompt)


func _check(ok: bool, label: String) -> void:
	if ok:
		passes += 1
	else:
		failures.append(label)
		push_error("CHECK FAILED: " + label)


func _finish() -> void:
	data["passes"] = passes
	data["failures"] = failures
	var out := OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var f := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({ "ok": failures.is_empty(), "data": data }))
		f.close()
	print("V2_TEXT_RESULT checks=%d failures=%d" % [passes + failures.size(), failures.size()])
	quit(0 if failures.is_empty() else 1)
