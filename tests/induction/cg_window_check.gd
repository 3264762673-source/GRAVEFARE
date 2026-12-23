extends SceneTree
## Independent Mercer study. Never change scene, request access or load a profile.
const CheckUtil = preload("res://tests/doom/check_util.gd")
const COACH := "res://game/greyline/coach/"
const LOCKS := {
	"Bay": "1c22098fc4bc00d70524b123af9403ec0e2757b2e9fb60b22b99df9dd1e83492",
	"Bench": "5ed4c949692d98b17b468b8e6a490be31e81f410ef5e95d1db94924402b8b97f",
	"Reach": "a3a70278f13a2bf5ae38669e8d5aa1ce0869cd833477e685469cf56386eabf75",
	"Satchel": "96eecb5b8719e420f69ae120c41fbd1f0f2d3d102461ab66c860be40d7a340d5",
	"Strap": "252ff0b571ce7cef6e613fc453abebb6e63f25d7601e46e9dca2b316ae8df817",
}
const STAGE := "res://tests/cinematics/mercer/Window.tscn"
var study: Node3D
var width: int = 2560
var mode := "beauty"
var frames := PackedInt32Array()
var gate: SubViewport
var u := CheckUtil.new(self)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_source()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("width="):
			width = int(arg.trim_prefix("width="))
		if arg.begins_with("view="):
			mode = arg.trim_prefix("view=")
		if arg.begins_with("frames="):
			for frame in arg.trim_prefix("frames=").split(",", false):
				frames.append(int(frame))
	if frames.is_empty():
		frames = PackedInt32Array(range(123))
	gate = SubViewport.new()
	gate.size = Vector2i(width, roundi(float(width) * 9.0 / 16.0))
	gate.own_world_3d = true
	gate.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(gate)
	study = load(STAGE).instantiate()
	study.set("autoplay", false)
	gate.add_child(study)
	var allowed: Dictionary = study.get_script().get_script_constant_map()["VIEWS"]
	u.check(mode == "geometry" or allowed.has(mode), "Known review mode")
	(
			u.data["lens"]
	) = {
		"sensor_mm": [36, 20.25],
		"lens_mm": 50,
		"size": [gate.size.x, gate.size.y],
		"fps": 30,
		"view": mode,
	}
	if mode == "geometry":
		_geometry()
	elif allowed.has(mode):
		study.call("review_mode", mode)
		await _capture()
	gate.free()
	u.finish("CG_WINDOW_RESULT")


func _v(p: Vector3) -> Array:
	return [p.x, p.y, p.z]


func _source() -> void:
	var pieces: Dictionary = {}
	for label: String in ["Reach", "Bench", "Strap", "Satchel", "Bay"]:
		var file := COACH + label + ".res"
		var mesh := load(file) as ArrayMesh
		u.check(mesh != null, label + " original mesh")
		var a := mesh.surface_get_arrays(0)
		var pts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var tags: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
		var tri: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var summary := {
			"sha256": FileAccess.get_sha256(file),
			"vertices": pts.size(),
			"indices": tri.size(),
		}
		pieces[label] = summary
		u.check(summary["sha256"] == LOCKS[label], label + " authored F09 source")
		if label == "Reach":
			var count: int = 0
			for tag in tags:
				if tag.y == 14.0:
					count += 1
			u.check(count == 600, "All four curled fingers, including their separate tips")
		if label == "Strap":
			var a0 := (pts[tri[0]] + pts[tri[14]]) * 0.5
			var a1 := (pts[tri[1120]] + pts[tri[1129]]) * 0.5
			u.check(a0.distance_to(Vector3(-0.190, 0.194, 0)) < 0.000002, "Left real lug")
			u.check(a1.distance_to(Vector3(0.193, 0.196, 0.001)) < 0.000002, "Right real lug")
	u.data["input"] = pieces
	var kit: Node = load("res://game/greyline/through/ThroughOrders.tscn").instantiate()
	var rig := kit.get_node("Stage/Marine/Model/Armature/Skeleton3D") as Skeleton3D
	for label: String in ["Head", "Spine01"]:
		var fit := rig.get_bone_global_rest(rig.find_bone(label))
		var n: Node = rig
		while n != kit:
			if n is Node3D:
				fit = (n as Node3D).transform * fit
			n = n.get_parent()
		u.data[label] = [_v(fit.basis.x), _v(fit.basis.y), _v(fit.basis.z), _v(fit.origin)]
	kit.free()


func _sample(t: float) -> Dictionary:
	study.call("sample", t)
	var bag := study.get_node("Bag") as MeshInstance3D
	var strap := study.get_node("Bag/Shoulder") as MeshInstance3D
	var hand := study.get_node("Bag/Glove") as MeshInstance3D
	var cam := study.get_node("Camera") as Camera3D
	var lengths: Vector2 = strap.get("lengths")
	var used: Vector2 = strap.get("arc_used")
	var tip: Vector3 = hand.get("tip")
	var witness := hand.to_global(tip)
	var eye := study.get_node("Ward/Head") as Node3D
	return {
		"clock": t,
		"cue_s": 3.70 + t,
		"eye": _v(cam.position),
		"fov": cam.fov,
		"focus": study.get("focus"),
		"bag": _v(bag.position),
		"strap": _v(bag.to_global(study.get("anchor"))),
		"arc_error_mm": [(used.x - lengths.x) * 1000.0, (used.y - lengths.y) * 1000.0],
		"curl": hand.get("curl"),
		"tip": _v(witness) if tip.y > -0.08 else [],
		"press": study.get("press"),
		"swing": study.get("swing"),
		"head": _v(eye.global_position),
		"nod": study.get("nod"),
	}


func _geometry() -> void:
	var samples: Array = []
	for t: float in [
		0.0,
		0.88,
		0.98,
		1.1,
		1.12,
		1.13,
		1.14,
		1.20,
		1.30,
		1.34,
		1.38,
		1.42,
		1.44,
		1.46,
		1.48,
		1.50,
		1.52,
		1.54,
		1.58,
		1.69,
		1.7,
		1.82,
		2.1,
		2.3,
		2.9,
		3.52,
		3.6,
		4.1,
	]:
		samples.append(_sample(t))
	u.data["samples"] = samples
	u.check(samples[0] == _sample(0.0), "Absolute seeking")


func _capture() -> void:
	var folder := u.out_dir.path_join(mode)
	u.check(DirAccess.make_dir_recursive_absolute(folder) == OK, "Create review output")
	var samples: Array = []
	for frame in frames:
		if frame < 0 or frame >= 123:
			u.check(false, "Frame outside authorised insert")
			break
		var row := _sample((frame + 0.5) / 30.0)
		await process_frame
		await RenderingServer.frame_post_draw
		var bitmap := gate.get_texture().get_image()
		var dest := folder.path_join("%06d.png" % frame)
		u.check(bitmap.get_size() == gate.size, "Native dimensions")
		u.check(bitmap.save_png(dest) == OK, "Capture frame %d" % frame)
		row["frame"] = frame
		row["sha256"] = FileAccess.get_sha256(dest)
		samples.append(row)
	u.data["samples"] = samples
