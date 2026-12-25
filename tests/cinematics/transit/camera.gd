extends SceneTree
## Native aperture. Independent of the game root, timeline, HUD and input.
## Capture only from a disposable project created by capture.py.

const TAKES := { "T12": "iron", "T23": "rail", "T34": "shaft", "T45": "daybreak" }
const SHOT_FRAMES := 240
const SHOTS := 3
const SCOUT := [
	0,
	8,
	15,
	16,
	20,
	23,
	25,
	26,
	30,
	34,
	40,
	45,
	46,
	50,
	58,
	60,
	64,
	72,
	80,
	88,
	105,
	120,
	135,
	154,
	165,
	181,
	186,
	188,
	193,
	195,
	207,
	222,
	228,
	239,
]
const CONTACTS := [0, 1, 2, 8, 15, 16, 17, 23, 30, 31]
const EXPOSURE := [8, 16, 181, 182, 183, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238]
const KEEP := [
	0,
	15,
	20,
	25,
	26,
	30,
	34,
	40,
	45,
	46,
	58,
	60,
	64,
	72,
	80,
	105,
	119,
	120,
	135,
	165,
	179,
	180,
	186,
	188,
	195,
	228,
	239,
]
const SIZE := Vector2i(854, 480)
const SEED := 261226
var folder: String
var label: String
var mode: String
var size := SIZE
var checks: int = 0
var errors: Array[String] = []
var info: Dictionary = {}
var record: FileAccess
var written: int = 0
var selection: int = -1


func _initialize() -> void:
	_run.call_deferred()


func _check(valid: bool, reason: String) -> void:
	checks += 1
	if not valid and errors.size() < 24:
		errors.append(reason)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var home := OS.get_user_data_dir()
	var output := OS.get_environment("CHECK_OUT")
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var attempt := project.get_base_dir()
	if args.size() > 1:
		label = args[0]
		mode = args[1]
	if args.size() >= 3:
		selection = args[2].to_int()
	if args.size() >= 4:
		size = Vector2i(args[3].to_int() * 16 / 9, args[3].to_int())
	_check(TAKES.has(label), "Unknown camera")
	_check(mode in ["scout", "film", "proof"], "Unknown mode")
	_check(attempt.get_file().begins_with("engine-" + label + "-"), "Expected a camera check")
	_check(FileAccess.file_exists(attempt.path_join(".native-camera")), "Missing copy marker")
	_check(output.begins_with(project + "/.godot/checks/"), "Expected check output")
	_check(home.begins_with(output + "/"), "Expected an isolated profile, got " + home)
	_check(DisplayServer.get_name() != "headless", "Requires hardware rendering")
	_check(selection >= -1 and selection < 3, "Invalid shot")
	folder = attempt.path_join("frames").path_join("%s-%d" % [mode, selection])
	_check(not DirAccess.dir_exists_absolute(folder), "Use fresh camera storage")
	if errors.is_empty():
		_check(DirAccess.make_dir_recursive_absolute(folder) == OK, "Create folder")
	if errors.is_empty():
		record = FileAccess.open(folder.path_join("lens.csv"), FileAccess.WRITE)
		record.store_line("f,x,y,z,dx,dy,dz,mm,point,px,py,pz,u,v,phase")
		for s: int in SHOTS:
			if selection == -1 or s == selection:
				await _expose(s)
		record.close()
		var count := (
				SHOT_FRAMES if mode == "film"
				else (CONTACTS.size() if mode == "proof" else SCOUT.size())
		)
		_check(written == count * (3 if selection == -1 else 1), "Incomplete cadence")
	info["errors"] = errors
	info["checks"] = checks
	info["frames"] = written
	info["seed"] = SEED
	info["size"] = str(size)
	var result := FileAccess.open(output.path_join("result.json"), FileAccess.WRITE)
	if result != null:
		result.store_string(
				JSON.stringify({ "ok": errors.is_empty(), "data": info }, "\t", true, true)
		)
		result.close()
	print(
			"TRANSIT_CAMERA_RESULT ",
			label,
			" mode=",
			mode,
			" frames=",
			written,
			" checks=",
			checks,
			" failures=",
			errors.size()
	)
	quit(0 if errors.is_empty() else 1)


func _expose(shot: int) -> void:
	seed(SEED + shot)
	var loader: GDScript = load("res://tests/cinematics/transit/" + str(TAKES[label]) + ".gd")
	var unit: RefCounted = loader.new()
	var gate := SubViewport.new()
	gate.own_world_3d = true
	gate.canvas_cull_mask = 0
	gate.size = size
	gate.msaa_3d = Viewport.MSAA_4X
	gate.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(gate)
	var stage := Node3D.new()
	gate.add_child(stage)
	var lens := Camera3D.new()
	stage.add_child(lens)
	lens.make_current()
	unit.set_up(stage, lens, shot, folder)
	unit.frame(0)
	for j: int in 18:
		gate.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
	unit.settle()
	var film: FileAccess
	if mode == "film":
		film = FileAccess.open(folder.path_join("shot%d.rgba" % shot), FileAccess.WRITE)
		_check(film != null, "Open raw frame packet")
	for frame: int in SHOT_FRAMES:
		if mode == "scout" and not SCOUT.has(frame):
			continue
		if mode == "proof" and not CONTACTS.has(frame):
			continue
		var n := shot * SHOT_FRAMES + frame
		unit.frame(frame)
		if mode == "proof" and unit.player != null:
			await _proof(unit, gate, lens, n)
		gate.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var pic := gate.get_texture().get_image()
		_check(
				pic != null and pic.get_size() == size and gate.get_camera_3d() == lens,
				"Lost frame %d" % n
		)
		if pic == null:
			break
		var enamel := mode == "film" and label == "T45" and shot == 0
		if mode != "film" or KEEP.has(frame) or (enamel and EXPOSURE.has(frame)):
			_check(pic.save_png(folder.path_join("F%03d.png" % n)) == OK, "Write still %d" % n)
		if film != null:
			pic.convert(Image.FORMAT_RGBA8)
			if enamel and frame in [8, 16]:
				var saved := Image.load_from_file(folder.path_join("F%03d.png" % n))
				saved.convert(Image.FORMAT_RGBA8)
				_check(saved.get_data() == pic.get_data(), "Film and still match %d" % n)
			film.store_buffer(pic.get_data())
			_check(film.get_error() == OK, "Write frame %d" % n)
		if unit.player != null:
			unit.player.record(stage, n)
		if enamel and frame in [8, 16]:
			# Shoot the unmasked comparison and both orthogonal witnesses
			# from this film exposure, before advancing the pose clock.
			await _proof(unit, gate, lens, n)
		var p: Vector3 = unit.measured
		var dot := lens.unproject_position(p)
		var x := lens.global_position
		var d := -lens.global_basis.z
		record.store_line(
				"%d,%.7f,%.7f,%.7f,%.7f,%.7f,%.7f,%.4f,%s,%.7f,%.7f,%.7f,%.4f,%.4f,%.8f"
				% [
					n,
					x.x,
					x.y,
					x.z,
					d.x,
					d.y,
					d.z,
					unit.lens,
					unit.key,
					p.x,
					p.y,
					p.z,
					dot.x,
					dot.y,
					unit.loop,
				]
		)
		written += 1
	if film != null:
		_check(film.get_position() == size.x * size.y * 4 * SHOT_FRAMES, "Short packet")
		film.close()
	var observations: Dictionary = unit.done()
	info["shot%d" % shot] = observations
	print("TRANSIT_FRAME_END ", shot, " ", observations)
	_check(unit.issues.is_empty(), str(unit.issues))
	gate.queue_free()
	unit = null
	for j: int in 5:
		await process_frame


func _proof(unit: RefCounted, gate: SubViewport, lens: Camera3D, n: int) -> void:
	var pin := lens.global_transform
	var fov := lens.fov
	var layers := lens.cull_mask
	lens.set_cull_mask_value(20, true)
	if layers != lens.cull_mask:
		gate.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var full := gate.get_texture().get_image()
		_check(full.save_png(folder.path_join("full%03d.png" % n)) == OK, "Original foreground")
	var actor: Node3D = unit.player.ward
	var focus := actor.global_position + Vector3.UP * 1.09
	var view := -actor.global_basis.z
	var side := actor.global_basis.x
	unit.field.hide()
	for angle: String in ["front", "side"]:
		var axis := view if angle == "front" else side
		lens.look_at_from_position(focus + axis * 4.75, focus)
		lens.fov = 54.432
		gate.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var frame := gate.get_texture().get_image()
		_check(frame.save_png(folder.path_join("%s%03d.png" % [angle, n])) == OK, "Actor proof")
	unit.field.show()
	lens.cull_mask = layers
	lens.global_transform = pin
	lens.fov = fov
