extends SceneTree

## Static rollback replay check for game Character scripts (move_sync/README.md,
## "Replay checks"). Run from the project root:
##
##     godot --headless --path . --script res://addons/gamewave_sdk/tools/check_replay.gd
##
## Add `-- --json` for one machine-readable `REPLAY_CHECK_JSON` line. It reads the
## project's scripts as text, so it needs no import and no autoload. Every script
## outside `res://addons/` that declares `_move_tick` is checked, following the
## methods `_move_tick` calls by name in the same script and its game-owned base
## scripts. A hard-forbidden API is an error (exit code 1) only in rollback mode
## with `platform_sdk/move_sync/strict_replay_checks` enabled; otherwise every
## finding is a warning. The mode follows MoveSync: `-- --move-sync-mode=` first,
## then `platform_sdk/move_sync/mode`. Dynamic calls cannot be followed and are reported as
## uncovered, not as passed.

const MODE_SETTING := "platform_sdk/move_sync/mode"
const MODE_PREFIX := "--move-sync-mode="
const STRICT_SETTING := "platform_sdk/move_sync/strict_replay_checks"
const SKIPPED_PREFIXES := ["res://addons/", "res://.godot/"]
const RULES := [
	{"kind": "hard", "api": "Time", "pattern": "\\bTime\\.",
		"message": "wall-clock time differs on every end and replay; count time in ticks"},
	{"kind": "hard", "api": "OS ticks/time", "pattern": "\\bOS\\.get_(ticks_msec|ticks_usec|unix_time)",
		"message": "wall-clock time differs on every end and replay; count time in ticks"},
	{"kind": "hard", "api": "unseeded random", "pattern": "(?<![\\w.])(randf|randi|randf_range|randi_range|randfn|randomize)\\s*\\(",
		"message": "the global generator differs on every end; use a seeded RandomNumberGenerator stored in movement data"},
	{"kind": "hard", "api": "scene tree change", "pattern": "\\b(add_child|remove_child|queue_free)\\s*\\(",
		"message": "a replay repeats it; change the tree from server logic outside _move_tick"},
	{"kind": "hard", "api": "signal", "pattern": "(\\.emit|\\bemit_signal)\\s*\\(",
		"message": "a replay emits it again; react to state or data changes in presentation instead"},
	{"kind": "hard", "api": "RPC", "pattern": "\\brpc(_id)?\\s*\\(",
		"message": "a replay sends it again; send game messages from logic outside _move_tick"},
	{"kind": "hard", "api": "play()", "pattern": "\\.play\\s*\\(",
		"message": "a replay starts the sound, animation or effect again; play it from presentation"},
	{"kind": "replace", "api": "move_and_slide()", "pattern": "\\bmove_and_slide\\s*\\(",
		"message": "it integrates the engine frame delta and keeps an unrecorded floor cache; move with move_and_collide and the tick delta, as GWCharacter's motor does"},
	{"kind": "replace", "api": "CharacterBody cache", "pattern": "\\b(is_on_floor|is_on_wall|is_on_ceiling|is_on_floor_only|is_on_wall_only|is_on_ceiling_only|get_floor_normal|get_real_velocity|get_last_motion)\\s*\\(",
		"message": "the engine does not restore it for a replay; keep the value in movement data"},
	{"kind": "replace", "api": "frame delta", "pattern": "\\bget_(physics_)?process_delta_time\\s*\\(|\\bEngine\\.(get_frames_per_second|get_process_frames|get_physics_frames)\\s*\\(",
		"message": "it follows the engine frame, not the tick; use the delta passed to _move_tick"},
	{"kind": "replace", "api": "physics_factor", "pattern": "\\b(network_)?physics_factor\\b",
		"message": "it follows the engine frame, so replays differ; use the delta passed to _move_tick"},
	{"kind": "hint", "api": "one-end branch", "pattern": "\\b(is_server|is_multiplayer_authority|get_unique_id)\\s*\\(",
		"message": "the ends compute different results unless it only applies server state at a deterministic tick (the template's restore pattern)"},
]

var _scripts: Dictionary = {}
var _class_paths: Dictionary = {}
var _findings: Array[Dictionary] = []
var _seen: Dictionary = {}


func _initialize() -> void:
	var mode := str(ProjectSettings.get_setting(MODE_SETTING, "rollback")).to_lower()
	# Same precedence as MoveSyncConfig.mode(), which needs autoloads this check avoids.
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(MODE_PREFIX):
			mode = argument.trim_prefix(MODE_PREFIX).strip_edges().to_lower()
			break
	if mode != "snapshot": mode = "rollback"
	var strict: bool = ProjectSettings.get_setting(STRICT_SETTING, false) == true
	var characters := 0
	for path: String in _script_paths("res://"):
		_scripts[path] = _parse(path)
	for path: String in _scripts:
		var named: String = _scripts[path]["named"]
		if not named.is_empty(): _class_paths[named] = path
	var compiled := _compile_rules()
	for path: String in _scripts:
		if _scripts[path].functions.has("_move_tick"):
			characters += 1
			_check_character(path, compiled)
	var errors := 0
	var warnings := 0
	var hints := 0
	var uncovered := 0
	_findings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.path < b.path or (a.path == b.path and a.line < b.line))
	for finding: Dictionary in _findings:
		match finding.kind:
			"hard":
				finding["severity"] = "error" if strict and mode == "rollback" else "warning"
			"replace":
				finding["severity"] = "warning"
			"hint":
				finding["severity"] = "hint"
			_:
				finding["severity"] = "uncovered"
		match finding.severity:
			"error": errors += 1
			"warning": warnings += 1
			"hint": hints += 1
			_: uncovered += 1
		print("REPLAY_CHECK %s %s:%d %s - %s" % [finding.severity, finding.path, finding.line, finding.api, finding.message])
	var summary := {"mode": mode, "strict": strict, "characters": characters, "errors": errors,
		"warnings": warnings, "hints": hints, "uncovered": uncovered}
	if "--json" in OS.get_cmdline_user_args():
		print("REPLAY_CHECK_JSON " + JSON.stringify({"summary": summary, "findings": _findings}))
	print("REPLAY_CHECK_RESULT mode=%s strict=%s characters=%d errors=%d warnings=%d hints=%d uncovered=%d"
		% [mode, strict, characters, errors, warnings, hints, uncovered])
	quit(1 if errors > 0 else 0)


func _compile_rules() -> Array[Dictionary]:
	var compiled: Array[Dictionary] = []
	for rule: Dictionary in RULES:
		var entry := rule.duplicate()
		entry["regex"] = RegEx.create_from_string(rule.pattern)
		compiled.append(entry)
	return compiled


## `_move_tick` and every method it reaches by name, resolved like a call on the
## Character itself: from the most derived game script towards its bases.
func _check_character(path: String, rules: Array[Dictionary]) -> void:
	var chain := _chain(path)
	var calls := RegEx.create_from_string("(?<![\\w.])([A-Za-z_]\\w*)\\s*\\(|\\bself\\.([A-Za-z_]\\w*)\\s*\\(")
	var supers := RegEx.create_from_string("\\bsuper\\.([A-Za-z_]\\w*)\\s*\\(|\\bsuper\\s*\\(")
	var dynamic := RegEx.create_from_string("(?<![\\w])(call|callv|call_deferred)\\s*\\(|\\.(call|callv|call_deferred)\\s*\\(|\\bCallable\\s*\\(")
	var pending: Array = [[path, "_move_tick"]]
	var visited := {}
	while not pending.is_empty():
		var current: Array = pending.pop_back()
		var key := "%s::%s" % current
		if visited.has(key): continue
		visited[key] = true
		var script: Dictionary = _scripts[current[0]]
		var function: Dictionary = script.functions[current[1]]
		for index: int in range(function.start, function.end):
			var line: String = script.code[index]
			for rule: Dictionary in rules:
				if (rule.regex as RegEx).search(line) != null:
					_add(rule.kind, current[0], index + 1, rule.api, rule.message)
			if dynamic.search(line) != null:
				_add("uncovered", current[0], index + 1, "dynamic call",
					"this call cannot be followed statically; check its target by hand")
			for hit: RegExMatch in calls.search_all(line):
				var called := hit.get_string(1) if not hit.get_string(1).is_empty() else hit.get_string(2)
				var owner := _owner_of(called, chain, 0)
				if not owner.is_empty(): pending.append([owner, called])
			for hit: RegExMatch in supers.search_all(line):
				var called: String = hit.get_string(1) if not hit.get_string(1).is_empty() else current[1]
				var owner := _owner_of(called, chain, chain.find(current[0]) + 1)
				if not owner.is_empty(): pending.append([owner, called])


func _owner_of(name: String, chain: Array[String], first: int) -> String:
	for index: int in range(maxi(first, 0), chain.size()):
		if (_scripts[chain[index]].functions as Dictionary).has(name):
			return chain[index]
	return ""


## The script and its game-owned bases; the chain stops at the SDK, an engine
## class or anything outside the scanned scripts.
func _chain(path: String) -> Array[String]:
	var chain: Array[String] = []
	var current := path
	while not current.is_empty() and _scripts.has(current) and not chain.has(current):
		chain.append(current)
		var base: String = _scripts[current]["base"]
		if base.begins_with("res://"):
			current = base
		elif _class_paths.has(base):
			current = _class_paths[base]
		else:
			current = ""
	return chain


func _add(kind: String, path: String, line: int, api: String, message: String) -> void:
	var key := "%s:%d:%s" % [path, line, api]
	if _seen.has(key): return
	_seen[key] = true
	_findings.append({"kind": kind, "path": path, "line": line, "api": api, "message": message})


func _script_paths(directory: String) -> Array[String]:
	var result: Array[String] = []
	var access := DirAccess.open(directory)
	if access == null: return result
	for name: String in access.get_directories():
		var child := directory.path_join(name)
		if name.begins_with(".") or SKIPPED_PREFIXES.any(func(prefix: String) -> bool: return (child + "/").begins_with(prefix)):
			continue
		result.append_array(_script_paths(child))
	for name: String in access.get_files():
		if name.get_extension() == "gd": result.append(directory.path_join(name))
	return result


## Top-level functions with their line ranges, plus `class_name` and `extends`.
## Bodies end at the next unindented declaration; inner classes are not entered.
func _parse(path: String) -> Dictionary:
	var source := FileAccess.get_file_as_string(path)
	var raw := source.split("\n")
	var code := _code_lines(raw)
	var declaration := RegEx.create_from_string("^(?:static\\s+)?func\\s+([A-Za-z_]\\w*)\\s*\\(")
	var named := RegEx.create_from_string("^class_name\\s+([A-Za-z_]\\w*)")
	var extends_path := RegEx.create_from_string("^extends\\s+\"([^\"]+)\"")
	var extends_name := RegEx.create_from_string("^extends\\s+([A-Za-z_]\\w*)")
	var result := {"named": "", "base": "", "functions": {}, "code": code}
	var open := ""
	for index: int in raw.size():
		var line: String = raw[index]
		var found := named.search(line)
		if found != null: result["named"] = found.get_string(1)
		found = extends_path.search(line)
		if found != null:
			result["base"] = found.get_string(1) if found.get_string(1).begins_with("res://") \
				else path.get_base_dir().path_join(found.get_string(1)).simplify_path()
		elif extends_name.search(line) != null:
			result["base"] = extends_name.search(line).get_string(1)
		var text: String = code[index]
		if text.strip_edges().is_empty() or text.begins_with(" ") or text.begins_with("\t"):
			continue
		if not open.is_empty():
			result.functions[open].end = index
			open = ""
		found = declaration.search(text)
		if found != null:
			open = found.get_string(1)
			result.functions[open] = {"start": index, "end": raw.size()}
	return result


## Source lines with comments removed and string contents blanked, so names in
## text never count as calls. Line numbers are preserved.
static func _code_lines(raw: PackedStringArray) -> PackedStringArray:
	var lines := PackedStringArray()
	var triple := ""
	for line: String in raw:
		var text := ""
		var quote := ""
		var index := 0
		while index < line.length():
			var character := line[index]
			if not triple.is_empty():
				if line.substr(index, 3) == triple:
					triple = ""
					index += 3
				else:
					index += 1
				text += " "
				continue
			if not quote.is_empty():
				if character == "\\":
					index += 2
					text += " "
					continue
				if character == quote: quote = ""
				text += character if quote.is_empty() else " "
				index += 1
				continue
			if line.substr(index, 3) == "\"\"\"" or line.substr(index, 3) == "'''":
				triple = line.substr(index, 3)
				index += 3
				text += " "
				continue
			if character == "\"" or character == "'":
				quote = character
				text += character
				index += 1
				continue
			if character == "#": break
			text += character
			index += 1
		lines.append(text)
	return lines
