extends SceneTree
## Render the campaign's real station and impact programs on an isolated test
## camera. A reused metadata plan does not imply the driver finished quickly.
## Use a fresh HOME under CHECK_OUT, a rendered window and disabled VSync.

var _checks: int = 0
var _failures: Array[String] = []
var _receipts: Array[Dictionary] = []
var _progress: Array[int] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		push_error("CAMPAIGN_PLAN_FAILED " + label)


func _batch(done: int, _total: int) -> void:
	_progress.append(done)


func _run() -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	var home: String = OS.get_environment("HOME")
	if (
			DisplayServer.get_name() == "headless"
			or not out.is_absolute_path()
			or home != out.path_join("home")
			or not OS.get_user_data_dir().begins_with(home + "/")
	):
		push_error("A private rendered test profile is required")
		quit(2)
		return
	var scene := Node3D.new()
	scene.name = "PlanValidation"
	root.add_child(scene)
	var lens := Camera3D.new()
	lens.name = "Near"
	scene.add_child(lens)
	lens.make_current()
	var target := MeshInstance3D.new()
	target.mesh = BoxMesh.new()
	target.material_override = StandardMaterial3D.new()
	target.position.z = -3.0
	scene.add_child(target)
	var script: Script = load("res://game/greyline/quality/campaign_warmup.gd")
	var warmup: Node = script.new()
	root.add_child(warmup)
	warmup.progress_changed.connect(_batch)
	await RenderingServer.frame_post_draw
	for item: Array in [
		["station", &"medium", "Near", false],
		["station", &"medium", "Near", true],
		["station", &"low", "Near", false],
		["station", &"low", "Near", true],
		["station", &"medium", "Far", false],
		["station", &"medium", "Far", true],
		["chapter-1", &"medium", "Near", false],
		["chapter-1", &"medium", "Near", true],
		["station", &"medium", "Near", true],
	]:
		lens.name = item[2]
		_progress.clear()
		await warmup.prepare(item[0], scene, lens, item[1])
		var data: Dictionary = warmup.summary().to_dict()
		var label: String = "%s/%s/%s" % [item[0], item[1], item[2]]
		data["case"] = label
		data["progress"] = _progress.duplicate()
		_receipts.append(data)
		_check(data.plan_cache_hit == item[3], "plan identity " + label)
		_check(not data.skipped_headless and not data.cancelled and not data.timed_out, "normal completion " + label)
		_check(not data.session_started and not warmup.is_running(), "no admission " + label)
		_check(data.must_warm_completed == data.must_warm_total and data.must_warm_total > 0, "all materials " + label)
		_check(not _progress.is_empty() and _progress.back() == data.must_warm_total and _progress.size() == data.must_warm_batches, "draw batches " + label)
		_check(lens.current and scene.is_visible_in_tree(), "camera restored " + label)
		await RenderingServer.frame_post_draw
	warmup.queue_free()
	scene.queue_free()
	await process_frame
	await process_frame
	var file := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
	if file == null:
		push_error("No result file for plan validation")
		quit(2)
		return
	file.store_string(JSON.stringify({"data": {"passes": _checks - _failures.size(), "failures": _failures, "receipts": _receipts}, "ok": _failures.is_empty()}))
	file.close()
	print("CAMPAIGN_PLAN_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	quit(0 if _failures.is_empty() else 1)
