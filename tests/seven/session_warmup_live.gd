extends SceneTree
## Use a fresh profile and the loopback server started by session_warmup_live.py.
## Exercise the actual join callback with a 3D view. No transport replacement.

var _entry: Node
var _warmup: Node
var _starts := 0
var _ready_count := 0
var _batches := 0
var _at_start := 0
var _during_session := 0
var _start_frame := -1
var _passes := 0
var _errors: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _expect(condition: bool, label: String) -> void:
	if condition:
		_passes += 1
	else:
		_errors.append(label)
		push_error("WARMUP_LIVE_FAILED " + label)


func _observe(child: Node) -> void:
	if child.name != &"ShaderWarmup":
		return
	_expect(_warmup == null, "one coordinator")
	_warmup = child
	child.connect(&"progress_changed", _progress)
	child.connect(&"session_start_triggered", _started)


func _progress(done: int, total: int) -> void:
	_batches += 1
	_expect(done > 0 and done <= total, "valid draw progress")
	if RenderingServer.get_rendering_device() == null:
		_expect(_entry.session == null and _starts == 0, "GLES completes draws before connection")
	elif _batches > 1:
		_during_session += 1
		_expect(_starts == 1 and _entry.session != null, "session active during later batches")
		_expect(Engine.get_process_frames() > _start_frame, "client can poll between batches")
		if _ready_count == 0:
			_expect(_entry.submit_input(_entry.neutral_input()) == ERR_UNAVAILABLE, "wait for admission")


func _started(value: Variant) -> void:
	_starts += 1
	_at_start = _batches
	_start_frame = Engine.get_process_frames()
	_expect(value is GameSession and value == _entry.session, "actual session")
	_expect(_entry.submit_input(_entry.neutral_input()) == ERR_UNAVAILABLE, "no input at start")
	if value is GameSession:
		value.on_ready.connect(_ready_for_input)


func _ready_for_input(_context: GameSessionContext) -> void:
	_ready_count += 1


func _attach_geometry() -> void:
	var camera := Camera3D.new()
	_entry.add_child(camera)
	camera.make_current()
	for index: int in range(12):
		var box := MeshInstance3D.new()
		box.mesh = BoxMesh.new()
		box.position = Vector3(float(index % 4) - 1.5, float(index >> 2) - 1.0, -5.0)
		var material := StandardMaterial3D.new()
		material.emission_enabled = (index & 1) != 0
		material.rim_enabled = (index & 2) != 0
		material.detail_enabled = (index & 4) != 0
		material.clearcoat_enabled = (index & 8) != 0
		box.material_override = material
		_entry.add_child(box)
	# RenderingDevice merges the twelve standard variants into one proxy.
	# Exceed its first batch with distinct visible programs, so starting after
	# batch one cannot pass by waiting until the entire queue is empty.
	if RenderingServer.get_rendering_device() != null:
		for index: int in range(30):
			var shader := Shader.new()
			shader.code = (
					"shader_type spatial; render_mode unshaded; "
					+ "void fragment() { ALBEDO = vec3(%.5f, 0.35, 0.65); }" % (index / 30.0)
			)
			var surface := ShaderMaterial.new()
			surface.shader = shader
			var tile := MeshInstance3D.new()
			tile.mesh = QuadMesh.new()
			tile.material_override = surface
			tile.scale = Vector3.ONE * 0.25
			tile.position = Vector3((index % 6 - 2.5) * 0.4, (floorf(index / 6.0) - 2.0) * 0.4, -3.0)
			_entry.add_child(tile)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_expect("--local-direct" in args and "--server" not in args, "isolated native client")
	_expect(DisplayServer.get_name() != "headless", "rendered client")
	_expect(GameSession.instance() == null, "fresh profile")
	if not _errors.is_empty():
		_finish({})
		return
	var main := load("res://scenes/Main.tscn") as PackedScene
	_entry = main.instantiate()
	_entry.child_entered_tree.connect(_observe)
	_attach_geometry()
	# Keep the loopback test independent of optional remote font services.
	var heading := ThemeDB.get_project_theme().get_font("font", "Heading") as FontVariation
	var remote := heading != null and heading.has_meta("remote_fonts")
	var fonts: Variant = heading.get_meta("remote_fonts") if remote else null
	if remote:
		heading.remove_meta("remote_fonts")
	root.add_child(_entry)
	current_scene = _entry
	if remote:
		heading.set_meta("remote_fonts", fonts)
	_expect(root.disable_3d and _entry.session == null, "join starts under a cover")
	# Main also scheduled a deferred join. Neither caller may open a second one.
	_entry.join()
	_entry.join()
	_expect(_entry.submit_input(_entry.neutral_input()) == ERR_UNAVAILABLE, "no early input")
	var deadline := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline and (_ready_count == 0 or _entry._joining):
		await process_frame
	var receipt: Dictionary = {}
	_expect(is_instance_valid(_warmup), "3D branch selected")
	if is_instance_valid(_warmup):
		receipt = _warmup.summary().to_dict()
		_expect(
				receipt.session_started and not receipt.cancelled and not receipt.timed_out,
				"coordinator completed"
		)
		_expect(
				receipt.must_warm_total > 0
				and receipt.must_warm_completed == receipt.must_warm_total,
				"all required proxies completed"
		)
		_expect(
				receipt.must_warm_batches == _batches
				and receipt.session_started_after_batch == _at_start,
				"observable handoff agrees with SDK"
		)
		if RenderingServer.get_rendering_device() == null:
			_expect(
					receipt.parallel_session_mode == "gles3_serial" and _at_start == _batches,
					"serial GLES policy"
			)
		else:
			_expect(
					receipt.parallel_session_mode == "rd_after_first_batch" and _at_start == 1,
					"RenderingDevice first batch policy"
			)
			_expect(_during_session > 0 and _during_session == _batches - 1, "real multi-batch overlap")
	_expect(_starts == 1 and _ready_count == 1, "one handoff and one admission")
	_expect(not root.disable_3d, "viewport restored")
	_expect(_entry.submit_input(_entry.neutral_input()) == OK, "ready accepts input")
	await _entry.leave()
	_expect(_entry.session == null and _entry._hud._status_value == "offline", "confirmed leave")
	_expect(_entry.submit_input(_entry.neutral_input()) == ERR_UNAVAILABLE, "no late input")
	root.remove_child(_entry)
	_entry.free()
	for _frame: int in 5:
		await process_frame
	_expect(not is_instance_valid(_warmup) and GameSession.instance() == null, "clean teardown")
	_finish(receipt)


func _finish(receipt: Dictionary) -> void:
	print("SESSION_WARMUP_LIVE_RECEIPT ", JSON.stringify(receipt))
	print(
			"SESSION_WARMUP_LIVE_RESULT checks=%d failures=%d"
			% [_passes + _errors.size(), _errors.size()]
	)
	quit(0 if _errors.is_empty() else 1)
