extends SceneTree
## Stand-alone rear coach inserts. Never change scene, request access or load a profile.
const CheckUtil = preload("res://tests/doom/check_util.gd")
const COACH := "res://game/greyline/coach/"
const LOCKS := {
	"Bay": "1c22098fc4bc00d70524b123af9403ec0e2757b2e9fb60b22b99df9dd1e83492",
	"Bench": "5ed4c949692d98b17b468b8e6a490be31e81f410ef5e95d1db94924402b8b97f",
	"Reach": "a3a70278f13a2bf5ae38669e8d5aa1ce0869cd833477e685469cf56386eabf75",
	"Satchel": "96eecb5b8719e420f69ae120c41fbd1f0f2d3d102461ab66c860be40d7a340d5",
	"Strap": "252ff0b571ce7cef6e613fc453abebb6e63f25d7601e46e9dca2b316ae8df817",
}
const STAGE := "res://tests/cinematics/mercer/coach/Coach.tscn"
var study: Node3D
var actor: Node3D
var shot := "F08"
var width: int = 2560
var mode := "beauty"
var frames := PackedInt32Array()
var gate: SubViewport
var u := CheckUtil.new(self)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for label: String in ["Bay", "Bench", "Satchel", "Strap"]:
		u.check(FileAccess.get_sha256(COACH + label + ".res") == LOCKS[label], "Input " + label)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("width="):
			width = int(arg.trim_prefix("width="))
		if arg.begins_with("view="):
			mode = arg.trim_prefix("view=")
		if arg.begins_with("shot="):
			shot = arg.trim_prefix("shot=")
		if arg.begins_with("frames="):
			for frame in arg.trim_prefix("frames=").split(",", false):
				frames.append(int(frame))
	gate = SubViewport.new()
	gate.size = Vector2i(width, roundi(float(width) * 9.0 / 16.0))
	gate.own_world_3d = true
	gate.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(gate)
	study = load(STAGE).instantiate()
	study.set("autoplay", false)
	actor = study.get_node("Crossing")
	var map: Dictionary = study.get_script().get_script_constant_map()
	var options: Dictionary = map["INSERTS"]
	var views: Dictionary = map["VIEWS"]
	if not options.has(shot) or not (views.has(mode) or mode == "geometry"):
		u.check(false, "Only the assigned camera studies and known views")
		study.free()
		gate.free()
		u.finish("CG_COACH_RESULT")
		return
	var count: int = options[shot][0]
	if frames.is_empty():
		frames = PackedInt32Array(range(count))
	study.set("shot", shot)
	gate.add_child(study)
	(
			u.data["lens"]
	) = {
		"shot": shot,
		"sensor_mm": [36, 20.25],
		"lens_mm": options[shot][1],
		"size": [gate.size.x, gate.size.y],
		"fps": 30,
		"view": mode,
	}
	var samples: Array = []
	var location := u.out_dir.path_join(mode)
	if mode != "geometry":
		study.call("review_mode", mode)
		u.check(DirAccess.make_dir_recursive_absolute(location) == OK, "New review directory")
	for frame in frames:
		if frame < 0 or frame >= count:
			u.check(false, "Outside authorised frame range")
			break
		var row := _pose((frame + 0.5) / 30.0)
		row["frame"] = frame
		if mode != "geometry":
			await process_frame
			await RenderingServer.frame_post_draw
			var bitmap := gate.get_texture().get_image()
			var dest := location.path_join("%06d.png" % frame)
			u.check(bitmap.get_size() == gate.size, "Native dimensions")
			u.check(bitmap.save_png(dest) == OK, "Capture " + str(frame))
			row["sha256"] = FileAccess.get_sha256(dest)
		samples.append(row)
	u.data["samples"] = samples
	if mode == "geometry":
		var edges: Array = [_pose(0.0), _pose(count / 30.0)]
		u.data["edges"] = edges
		u.check(edges[0] == _pose(0.0), "Deterministic absolute seek")
	if mode == "clay":
		study.call("review_mode", "beauty")
		await process_frame
		await RenderingServer.frame_post_draw
	gate.free()
	u.finish("CG_COACH_RESULT")


func _v(p: Vector3) -> Array:
	return [p.x, p.y, p.z]


func _pose(t: float) -> Dictionary:
	study.call("sample", t)
	var camera: Camera3D = study.get_node("Camera")
	var head: Transform3D = actor.get("head_anchor")
	var root_node: Node3D = actor.get_node("Ward")
	var rifle: Node3D = actor.get_node("SevenGun")
	var barrel: Node3D = rifle.get_node("Muzzle")
	var rig: Skeleton3D = actor.get("rig")
	var heel: Array = []
	var slip: Array = []
	var contact: Array = []
	var reach: Array = []
	for side: int in 2:
		var leg: RefCounted = actor.get("hands")[side + 3]
		var arm: RefCounted = actor.get("hands")[side + 1]
		var ankle := rig.to_global(rig.get_bone_global_pose(leg.end).origin)
		var pin: Vector3 = actor.get("pins")[side]
		var hand: Skeleton3D = rifle.get_node(
				"RifleHands/Trigger" if side == 0 else "RifleHands/Support"
		)
		var target := hand.to_global(Vector3.LEFT * 1.8)
		var wrist := rig.to_global(rig.get_bone_global_pose(arm.end).origin)
		heel.append(_v(ankle))
		slip.append(ankle.distance_to(pin))
		contact.append(target.distance_to(wrist))
		reach.append(_v(target))
	var screen := camera.unproject_position(head.origin + Vector3.UP * 0.12) / Vector2(gate.size)
	var centre: Node3D = study.get_node("Bay0")
	var worn: Node3D = study.get_node("Bay1")
	u.check(
			centre.position == Vector3.ZERO and is_equal_approx(worn.position.x, -1.6),
			"Separate panes"
	)
	u.check(head.origin.z < 0.0 and root_node.position.z < 0.0, "Ward stays outside")
	u.check(study.get_node("Bag").visible == (shot == "F08"), "Satchel state")
	return {
		"t": t,
		"cue": study.get("seconds"),
		"camera": _v(camera.position),
		"fov": camera.fov,
		"face_xy": [screen.x, screen.y],
		"head": _v(head.origin),
		"actor": _v(root_node.position),
		"head_yaw": actor.get("head_yaw"),
		"turn": actor.get("body_yaw"),
		"pitch": actor.get("pitch"),
		"heel": heel,
		"lift": actor.get("lifts").duplicate(),
		"ankle_error": slip,
		"wrists": reach,
		"wrist_error": contact,
		"muzzle": _v(barrel.global_position),
		"ribbon": _v(study.get_node("Binding").get("hem")[-1]),
		"focus": study.get("focus"),
	}
