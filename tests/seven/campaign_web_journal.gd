extends SceneTree
## Exercise the Web close/reopen path in an isolated native filesystem.
## The browser storage sync itself is checked separately in the exported game.

const OUTPUT := "res://game/greyline/analytics/campaign_output.gd"
const CONTEXT := { "chapter": 1, "attempt": 1, "source": "select" }
const FILE := "run0.jsonl"
var _out := OS.get_environment("CHECK_OUT")
var _script: Script
var _checks: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)


func _writer(test: String, web: bool = true) -> RefCounted:
	var writer: RefCounted = _script.new()
	writer._web = web
	writer._origin = Time.get_ticks_msec()
	writer._open(_out.path_join(test))
	writer.record("launch", {})
	return writer


func _file(test: String) -> String:
	return _out.path_join(test).path_join(FILE)


func _journey() -> void:
	var writer := _writer("web")
	var path := _file("web")
	_check(writer._stream == null and writer.written == 1, "launch closed")
	var first := FileAccess.get_file_as_string(path)
	var events := ["request", "load", "mount", "visible", "ready", "action", "step", "end"]
	var values := [
		{},
		{ "wait": 0 },
		{ "wait": 1 },
		{ "wait": 2, "load": 2 },
		{ "wait": 3, "load": 3, "assist": false, "quality": "auto", "control": "touch" },
		{ "active": 1, "action": "attack" },
		{ "active": 2, "step": "d54_m1_gallery" },
		{ "active": 4, "step": "d54_m1_gallery", "reason": "menu", "deaths": 0, "life": 1 },
	]
	for i in events.size():
		writer.record(events[i], CONTEXT, values[i])
		_check(writer._stream == null, "closed after " + events[i])
		var text := FileAccess.get_file_as_string(path)
		var lines := text.split("\n", false)
		_check(text.begins_with(first) and lines.size() == i + 2, "append only " + events[i])
		var row: Dictionary = JSON.parse_string(lines[-1])
		_check(
				row.seq == i + 2 and row.event == events[i] and row.run == writer._launch,
				"ordered " + events[i]
		)
		first = text
	_check(
			writer.written == 9 and first.contains('"event":"end"'),
			"menu result readable before stop"
	)
	writer.record("stop", {})
	var stopped := FileAccess.get_file_as_string(path)
	writer.record("stop", {})
	writer.close()
	writer.close()
	writer.record("launch", {})
	_check(stopped.begins_with(first) and stopped.contains('"event":"stop"'), "stop appended")
	_check(
			writer.written == 10 and FileAccess.get_file_as_string(path) == stopped,
			"close is final"
	)


func _changed(test: String) -> void:
	var writer := _writer(test)
	var marker := Node.new()
	writer._monitor = marker
	var path := _file(test)
	var first := FileAccess.get_file_as_string(path)
	var changed := first
	match test:
		"short":
			changed = first.left(-1)
		"long":
			changed += "\n"
		"replaced":
			var nonce: String = writer._launch
			var other := "a".repeat(24) if nonce != "a".repeat(24) else "b".repeat(24)
			changed = first.replace(nonce, other)
			_check(
					changed != first and first.length() == changed.length(),
					"same-length foreign header"
			)
		"removed":
			_check(DirAccess.remove_absolute(path) == OK, "removed own fixture")
	if test != "removed":
		_replace(path, changed)
	writer.record("request", CONTEXT)
	_check(writer._stream == null and writer.written == 1, test + " stopped local writes")
	_check(writer._monitor == marker, test + " preserved sample destination")
	if test == "removed":
		_check(not FileAccess.file_exists(path), "deleted file not recreated")
	else:
		_check(FileAccess.get_file_as_string(path) == changed, test + " unchanged")
	_replace(path, first)
	writer.record("stop", {})
	_check(FileAccess.get_file_as_string(path) == first, test + " never resumed")
	writer.close()
	marker.free()


func _replace(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _rotation() -> void:
	var earlier := _writer("rotate")
	var first := FileAccess.get_file_as_string(_file("rotate"))
	var newer := _writer("rotate")
	var second := FileAccess.get_file_as_string(_file("rotate"))
	earlier.record("request", CONTEXT)
	_check(first != second and earlier.written == 1, "rotated writer stopped")
	_check(FileAccess.get_file_as_string(_file("rotate")) == second, "new launch preserved")
	_check(
			FileAccess.get_file_as_string(_out.path_join("rotate/run1.jsonl")) == first,
			"old launch preserved"
	)
	newer.record("request", CONTEXT)
	_check(newer.written == 2, "new launch can append")
	earlier.close()
	newer.close()


func _bounds() -> void:
	var full := _writer("full")
	full.record("request", CONTEXT, { "test": "x".repeat(full.MAX_BYTES) })
	var text := FileAccess.get_file_as_string(_file("full"))
	_check(
			text.contains('"event":"limit"') and text.length() <= full.MAX_BYTES,
			"bounded limit row"
	)
	full.record("stop", {})
	_check(
			full.written == 2 and FileAccess.get_file_as_string(_file("full")) == text,
			"cap is final"
	)
	full.close()
	var native := _writer("native", false)
	var handle: FileAccess = native._stream
	native.record("request", CONTEXT)
	_check(
			handle != null and native._stream == handle and handle.is_open(),
			"native keeps its handle"
	)
	native.close()
	_check(not handle.is_open() and native.written == 2, "native explicit close")
	var closed := _writer("closed")
	closed.close()
	closed.record("request", CONTEXT)
	_check(closed.written == 1, "explicit close prevents reopen")


func _run() -> void:
	if _out.is_empty() or not _out.is_absolute_path():
		quit(1)
		return
	_script = load(OUTPUT)
	_journey()
	for test: String in ["short", "long", "replaced", "removed"]:
		_changed(test)
	_rotation()
	_bounds()
	var data := { "checks": _checks, "failures": _failures }
	var result := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
	result.store_string(JSON.stringify({ "ok": _failures.is_empty(), "data": data }))
	result.close()
	print("CAMPAIGN_WEB_JOURNAL_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	quit()
