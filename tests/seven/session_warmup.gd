extends SceneTree
## Rendered regression for the optional 3D World join path. Use a disposable
## profile, no host or direct-mode arguments, and optionally set CHECK_OUT.
## Exercise Main.join/leave, its actual HUD and the installed shader coordinator.

const MARKER: String = "SESSION_WARMUP_RESULT"


# Keep all production join, cancellation and viewport handling. An attempted
# handoff is a test failure, even if a real connection would have failed too.
# No GameSession or transport double is constructed.
class OfflineEntry extends "res://client/session_root.gd":
	var configurations: int = 0
	var handoffs: int = 0

	func _configure_shader_warmup(options: RefCounted) -> void:
		super._configure_shader_warmup(options)
		configurations += 1
		options.set("enable_plan_cache", false)

	func _start_session() -> GameSession:
		handoffs += 1
		return null


var _entry: OfflineEntry
var _warmup: Node
var _checks: int = 0
var _errors: Array[String] = []
var _batches: Array[Vector2i] = []
var _session_signals: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_errors.append(label)
		push_error(MARKER + " " + label)


func _finish() -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	if out.is_absolute_path():
		DirAccess.make_dir_recursive_absolute(out)
		var file: FileAccess = FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		_check(file != null, "writable check output")
		if file != null:
			var data: Dictionary = { "checks": _checks, "failures": _errors, "batches": _batches }
			file.store_string(JSON.stringify({ "ok": _errors.is_empty(), "data": data }))
			file.close()
	print(
			"%s checks=%d failures=%d rendered_batches=%d"
			% [MARKER, _checks, _errors.size(), _batches.size()]
	)
	quit(0 if _errors.is_empty() else 1)


func _add_geometry() -> void:
	var camera: Camera3D = Camera3D.new()
	_entry.add_child(camera)
	camera.make_current()
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.position = Vector3(0, 0, -3)
	mesh.mesh = BoxMesh.new()
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.emission_enabled = true
	material.emission = Color(0.25, 0.6, 0.4)
	mesh.material_override = material
	_entry.add_child(mesh)


func _watch_child(child: Node) -> void:
	if child.name != &"ShaderWarmup":
		return
	_check(not is_instance_valid(_warmup), "one coordinator for all join attempts")
	_warmup = child
	child.connect(&"progress_changed", _cancel_on_draw)
	child.connect(&"session_start_triggered", _record_start)


func _record_start(_session: Variant) -> void:
	_session_signals += 1


func _cancel_on_draw(done: int, total: int) -> void:
	# The SDK has submitted a real batch and has not passed control to the
	# session callback yet. Cancel inline, before it can advance the attempt.
	_batches.append(Vector2i(done, total))
	_check(done > 0 and done <= total and _warmup.is_running(), "rendered a live warmup batch")
	_check(_entry.session == null and GameSession.instance() == null, "no premature session")
	_check(root.disable_3d, "host viewport remains suspended until cancellation")
	_entry.leave()


func _check_idle(previous: bool) -> void:
	_check(root.disable_3d == previous, "restored the previous viewport state")
	_check(not _warmup.is_running() and not _warmup.is_background_running(), "no background warmup")
	_check(_entry.session == null and GameSession.instance() == null, "no late session")
	_check(_entry.handoffs == 0 and _session_signals == 0, "no late session handoff")
	var hud: Control = _entry._hud
	_check(
			hud._status_value == "offline" and not hud._join.disabled and hud._leave.disabled,
			"HUD returned to offline and permits retry"
	)


func _draw_and_cancel(previous: bool, attempt: int) -> void:
	root.disable_3d = previous
	var before: int = _batches.size()
	var drawn: int = Engine.get_frames_drawn()
	_entry.join()
	_entry.join()
	if not is_instance_valid(_warmup):
		_check(false, "3D join created a shader coordinator")
		return
	_check(_entry.configurations == attempt and _warmup.is_running(), "duplicate join ignored")
	_check(
			_entry._hud._join.disabled and not _entry._hud._leave.disabled,
			"HUD offers cancellation"
	)
	_check(
			_entry.submit_input({ "move": Vector2.ZERO }) == ERR_UNAVAILABLE,
			"no input before readiness"
	)
	var deadline: int = Time.get_ticks_msec() + 10000
	while _batches.size() == before and _warmup.is_running() and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(
			_batches.size() == before + 1 and Engine.get_frames_drawn() > drawn,
			"one real batch reached cancellation"
	)
	if _warmup.is_running():
		_entry.leave()
	for _frame: int in 8:
		await process_frame
	_check_idle(previous)
	_check(
			_warmup.find_children("*", "SubViewport", true, false).is_empty(),
			"temporary viewports retired"
	)


func _run() -> void:
	_check(DisplayServer.get_name() != "headless", "rendered viewport required")
	var args: PackedStringArray = OS.get_cmdline_user_args()
	_check(
			"--local-direct" not in args and "--server" not in args,
			"use standalone client arguments"
	)
	_check(GameSession.instance() == null, "fresh process with no session")
	if not _errors.is_empty():
		_finish()
		return
	var initial: bool = root.disable_3d
	var initial_quit: bool = auto_accept_quit
	var main: Node = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	main.set_script(OfflineEntry)
	_entry = main as OfflineEntry
	# Like the template's own HUD tests, attach Main without making it the
	# campaign's current_scene. Never request a hosted identity.
	# Do not enqueue optional remote bold fonts in an offline test profile.
	var heading: FontVariation = (
			ThemeDB.get_project_theme().get_font("font", "Heading") as FontVariation
	)
	var remote: bool = heading != null and heading.has_meta("remote_fonts")
	var fonts: Variant = heading.get_meta("remote_fonts") if remote else null
	if remote:
		heading.remove_meta("remote_fonts")
	root.add_child(_entry)
	if remote:
		heading.set_meta("remote_fonts", fonts)
	_entry.child_entered_tree.connect(_watch_child)
	_check(_entry._hud != null and not main.has_node("GameRoot"), "World HUD branch")
	_check(not main.has_node("ShaderWarmup"), "2D menu has no eager warmup")
	_add_geometry()
	await process_frame
	await _draw_and_cancel(false, 1)
	if is_instance_valid(_warmup):
		# Cancel before the first submit and retry without waiting for the
		# previous coroutine. The old continuation must not reset the new HUD.
		root.disable_3d = true
		_entry.join()
		_check(_warmup.is_running() and _entry.configurations == 2, "fresh retry started")
		_entry.leave()
		_check_idle(true)
		await _draw_and_cancel(true, 3)
		_entry.leave()
		_check_idle(true)
		root.disable_3d = false
		_entry.join()
		_check(
				_entry.configurations == 4 and _warmup.is_running() and root.disable_3d,
				"exit during entry"
		)
	root.remove_child(main)
	_check(not root.disable_3d, "tree exit restored the viewport")
	if is_instance_valid(_warmup):
		_check(
				not _warmup.is_running() and not _warmup.is_background_running(),
				"exit cancelled outstanding work"
		)
	for _frame: int in 8:
		await process_frame
	_check(
			_entry.handoffs == 0 and _session_signals == 0 and _batches.size() == 2,
			"exit fenced late callbacks"
	)
	main.free()
	await process_frame
	_check(
			not is_instance_valid(_warmup) and GameSession.instance() == null,
			"no retained coordinator or session"
	)
	root.disable_3d = initial
	auto_accept_quit = initial_quit
	_finish()
