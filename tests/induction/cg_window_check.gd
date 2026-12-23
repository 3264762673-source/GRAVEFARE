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
var contact: RefCounted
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
	contact = load("res://tests/cinematics/mercer/window/contact.gd").new(study)
	var allowed: Dictionary = study.get_script().get_script_constant_map()["VIEWS"]
	u.check(mode in ["geometry","isolations"] or allowed.has(mode), "Known review mode")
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
	elif mode=="isolations":
		var masks:Dictionary = {}
		for layer:String in ["cloth","strap","bag","bench","pane","reflection","clay"]:
			mode = layer
			study.call("review_mode",mode)
			await _capture()
			masks[layer] = u.data["samples"]
		u.data["isolation"] = masks
	elif allowed.has(mode):
		study.call("review_mode", mode)
		await _capture()
	if mode=="clay":
		study.call("review_mode","beauty")
		await process_frame
		await RenderingServer.frame_post_draw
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
		"measurement": contact.call("measure"),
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
		0.935,
		0.98,
		1.04,
		1.075,
		1.1,
		1.115,
		1.12,
		1.125,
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
		1.66,
		1.69,
		1.7,
		1.82,
		2.083333,
		2.1,
		2.3,
		2.9,
		3.52,
		3.6,
		4.1,
	]:
		samples.append(_sample(t))
	u.data["samples"] = samples
	_sweep()
	_validate(samples)
	u.check(
			samples.size() > 20 and samples[-1].has("measurement"),
			"Geometry measurements generated"
	)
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
		_probe_frame(row)
		var dest := folder.path_join("%06d.png" % frame)
		u.check(bitmap.get_size() == gate.size, "Native dimensions")
		u.check(bitmap.save_png(dest) == OK, "Capture frame %d" % frame)
		row["frame"] = frame
		row["sha256"] = FileAccess.get_sha256(dest)
		samples.append(row)
	u.data["samples"] = samples


func _sweep() -> void:
	var ticks: Dictionary = {}
	for i in 493:
		ticks[roundi(float(i) * 1000000.0 / 120.0)] = true
	for i in range(1020, 1140):
		ticks[i * 1000] = true
	var keys: Array = ticks.keys()
	keys.sort()
	var rows: Array = []
	var bad: Array = []
	var arm := Vector3.ONE * 10.0
	var min_hem: float = 100.0
	var max_gap: float = 0.0
	var min_pad: float = 100.0
	var peak_error: float = 0.0
	for stamp: int in keys:
		var t := float(stamp) * 0.000001
		var row := _sample(t)
		var m: Dictionary = row["measurement"]
		if not m["surface_hits"].is_empty():
			bad.append(t)
		var g: Array = m["rail_gap"]
		arm = arm.min(Vector3(g[0], g[1], g[2]))
		min_hem = minf(min_hem, m["border"])
		min_pad = minf(min_pad, m["seat_envelope"])
		(
				peak_error
		) = maxf(peak_error, maxf(absf(row["arc_error_mm"][0]), absf(row["arc_error_mm"][1])))
		if t >= 1.13:
			max_gap = maxf(max_gap, m["tips"])
		rows.append(row)
	var f := FileAccess.open(u.out_dir.path_join("trajectory.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(rows))
	f.close()
	(
			u.data["sweep"]
	) = {
		"count": rows.size(),
		"crossings": bad,
		"rail": _v(arm),
		"border": min_hem,
		"tip_gap": max_gap,
		"seat_gap": min_pad,
		"strain_mm": peak_error,
	}

	u.check(bad.is_empty(), "No two-sided crossings outside original anchors")
	u.check(arm.x > 0.0 and arm.y > 0.0 and arm.z > 0.0, "Conservative rail clearance throughout")
	u.check(min_hem > 1.0, "Every open sleeve endpoint stays right of the 50 mm gate")
	u.check(max_gap < 0.000010, "Fingertips support the strap after the hook")
	u.check(min_pad > 0.0, "Glove and shoulder ribbon clear the loaded cushion")
	u.check(peak_error < 3.0, "Each shoulder line within three millimetres of source")
	u.check(rows.size() >= 493, "120 Hz sweep and millisecond contact probes")


func _probe_frame(row: Dictionary) -> void:
	var m: Dictionary = row["measurement"]
	var pins: Array = m["pin_gap"]
	u.check(m["surface_hits"].is_empty(), "No crossing at " + str(row["clock"]))
	u.check(maxf(pins[0], pins[1]) < 0.000002, "Both original lugs pinned")
	if float(row["clock"]) >= 1.13:
		u.check(m["tips"] < 0.000010, "Sustained fingertip contact")
	if mode == "beauty" or mode == "geometry":
		u.check(m["border"] > 1.0, "No sleeve termination inside gate")
	if float(row["clock"]) <= 1.69:
		var support: Dictionary = m["pad"]
		u.check(support["gap"] != null and absf(support["gap"]) < 0.00001, "Real satchel support")


func _validate(samples: Array) -> void:
	var first: Dictionary = samples[0]
	var final: Dictionary = samples[-1]
	var positions: Dictionary = {}
	for row: Dictionary in samples:
		positions[roundi(row["clock"] * 1000.0)] = row
		_probe_frame(row)
	u.check(absf(first["fov"] - rad_to_deg(2.0 * atan(0.36))) < 0.0001, "50 mm width gate")
	u.check(absf(first["press"] - 0.012) < 0.000001, "12 mm load at entry")
	u.check(positions[1075]["measurement"]["tips"] > 0.001, "Approach before load")
	u.check(positions[1700]["measurement"]["pad"]["gap"] > 0.00006, "Bag separates after load")
	u.check(positions[1820]["measurement"]["pad"]["gap"] > 0.012, "Confirmed lift")
	u.check(positions[3600]["eye"] == final["eye"], "Stationary last half-second")
	u.check(is_equal_approx(positions[3600]["focus"], final["focus"]), "Focus settled")
	u.check(is_equal_approx(final["nod"], 1.0) and final["head"][2] < 0.0, "Nod remains outside")
	u.check(final["focus"] > first["focus"], "Empty-seat rack")
	u.check(absf(final["press"]) < 0.000001, "Cushion settles")
	u.check(
			(study.get_node("Pane") as Node3D).position == Vector3(0, 1.58, 0.014),
			"Intact original pane"
	)
	u.check((study.get_node("Bay1") as Node3D).position.x < -1.59, "Bay1 remains a separate window")
