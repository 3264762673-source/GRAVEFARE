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
const March = preload("res://tests/induction/cg_march_check.gd")
const STAGE := "res://tests/cinematics/mercer/coach/Coach.tscn"
var body: March.SkinProbe
var trim: March.SkinProbe
var shoes: Array = [PackedInt32Array(), PackedInt32Array()]
var barrel_shape := PackedVector3Array()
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
	study.set("autoplay", mode == "live")
	actor = study.get_node("Crossing")
	var map: Dictionary = study.get_script().get_script_constant_map()
	var options: Dictionary = map["INSERTS"]
	var views: Dictionary = map["VIEWS"]
	if not options.has(shot) or not (views.has(mode) or mode in ["geometry", "live"]):
		u.check(false, "Only the assigned camera studies and known views")
		study.free()
		gate.free()
		u.finish("CG_COACH_RESULT")
		return
	var count: int = options[shot][0]
	if frames.is_empty():
		frames = PackedInt32Array(range(count))
	study.set("shot", shot)
	# Let the engine settle its startup jitter correction before timing the scene.
	if mode == "live":
		for beat: int in 8:
			await process_frame
	gate.add_child(study)
	_prepare()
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
	if mode == "live":
		await _watch(count)
		gate.free()
		u.finish("CG_COACH_RESULT")
		return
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
		_probe(row)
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
	if mode == "geometry" and frames.size() == count:
		_ground(samples)
		if shot == "F10":
			_aperture()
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
		"soles": _shoes(),
		"gun_z": _barrel(rifle),
		"witness": _v(rifle.to_local(trim.at(192))),
		"nod": actor.get("nod"),
		"raise": actor.get("raise"),
		"ribbon": _v(study.get_node("Binding").get("hem")[-1]),
		"focus": study.get("focus"),
	}


func _prepare() -> void:
	var rig: Skeleton3D = actor.get("rig")
	body = March.SkinProbe.new(rig.get_node("char1"), rig)
	trim = March.SkinProbe.new(rig.get_node("Gorget/Enamel"), rig)
	for j: int in body.points.size():
		var p: Vector3 = body.points[j]
		if p.y < 0.006:
			shoes[0 if p.x < 0.0 else 1].append(j)
	var gun: Node3D = actor.get_node("SevenGun")
	var model: MeshInstance3D = gun.get_node(
			"Model"
	).find_children("*", "MeshInstance3D", true, false)[0]
	var points: PackedVector3Array = model.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	barrel_shape = (gun.global_transform.affine_inverse() * model.global_transform) * points
	var origin: Vector3 = study.get_node("Plant/Yard/Spawn").global_position
	var waypoint: Vector3 = study.get_node("Plant/Yard/Yard30").global_position
	var direction := origin.direction_to(waypoint)
	u.check(
			origin.distance_to(Vector3(0.003, -0.896, -0.72)) < 0.00001,
			"Spawn translated onto the standing mark"
	)
	(
			u.data["route"]
	) = {
		"start": _v(origin),
		"to": _v(waypoint),
		"bearing": atan2(-direction.x, -direction.z),
		"members": barrel_shape.size(),
		"shoe_vertices": [shoes[0].size(), shoes[1].size()],
	}


func _shoes() -> Array:
	body.evaluate(study)
	trim.evaluate(study)
	var positions: Array = []
	for side: int in 2:
		var low: float = INF
		var center := Vector3.ZERO
		for id: int in shoes[side]:
			var p: Vector3 = body.at(id)
			low = minf(low, p.y)
			center += p
		center /= float(shoes[side].size())
		positions.append_array([low + 0.896, center.x, center.z])
	return positions


func _barrel(gun: Node3D) -> Array:
	var points := gun.global_transform * barrel_shape
	var high: float = -INF
	var low: float = INF
	for p: Vector3 in points:
		high = maxf(high, p.z)
		low = minf(low, p.y)
	return [high, low]


func _probe(row: Dictionary) -> void:
	var f: float = study.get("lens")
	u.check(
			absf(float(row["fov"]) - rad_to_deg(2.0 * atan(18.0 / f))) < 0.0001,
			"Authorised focal length"
	)
	u.check(float(row["wrist_error"].max()) < 0.00001, "Both original hand sockets")
	u.check(float(row["ankle_error"].max()) < 0.00001, "Both ankle targets")
	var pad: Array = row["witness"]
	u.check(
			absf(pad[0] + 0.0304) < 0.0002 and absf(pad[2] - 0.191 + 0.0165 * pad[1]) < 0.0002,
			"Butt against actual gorget rim"
	)
	u.check(
			row["gun_z"][0] < -0.08 and row["gun_z"][1] > -0.81,
			"Rifle mesh clears the car and platform"
	)
	u.check(
			(shot == "F10") == (row["camera"][2] < 0.014) or mode in ["fixed", "side"],
			"Camera on the assigned side"
	)
	for side: int in 2:
		var y: float = row["soles"][side * 3]
		u.check(y > -0.001 and (row["lift"][side] > 0.0001 or y < 0.001), "Tread on the viaduct")


func _ground(samples: Array) -> void:
	var drift: float = 0.0
	for side: int in 2:
		var planted := false
		var p := Vector2.ZERO
		for row: Dictionary in samples:
			var contact: Array = row["soles"]
			if row["lift"][side] > 0.0001:
				planted = false
				continue
			var q := Vector2(contact[3 * side + 1], contact[3 * side + 2])
			if not planted:
				p = q
			else:
				drift = maxf(drift, p.distance_to(q))
			planted = true
	u.data["drift_m"] = drift
	u.check(drift < 0.001, "Stationary tread in the support intervals")


# Exercise the real scene clock once, then compare its rest against a fresh seek.
func _watch(count: int) -> void:
	var before: float = study.get("clock")
	var advances: int = 0
	var expected: float = study.get_process_delta_time()
	var span := float(count) / 30.0
	var peak: float = 0.0
	u.check(study.is_processing() and before == 0.0, "Autoplay at zero")
	for index: int in count + 6:
		await process_frame
		var now: float = study.get("clock")
		u.check(now >= before and now <= span, "Forward playback in bounds")
		u.check(absf(now - minf(span, before + expected)) < 0.000001, "Delivered frame delta")
		expected = study.get_process_delta_time()
		if now > before:
			advances += 1
			peak = maxf(peak, now - before)
		before = now
		if not study.is_processing():
			break
	u.check(absf(before - span) < 0.000001 and not study.is_processing(), "Natural stop")
	u.check(peak <= 0.03334 and advances == count, "Thirty Hz")
	var head: Transform3D = actor.get("head_anchor")
	var weapon: Node3D = actor.get_node("SevenGun")
	var camera: Camera3D = study.get_node("Camera")
	var shoulder: Transform3D = weapon.global_transform
	var lens: Transform3D = camera.global_transform
	await process_frame
	u.check(before == study.get("clock"), "Last pose holds")
	study.call("sample", 0.0)
	var end_pose := _pose(span)
	_probe(end_pose)
	u.check(head.is_equal_approx(actor.get("head_anchor")), "Head seek")
	u.check(shoulder.is_equal_approx(weapon.global_transform), "Stock seek")
	u.check(lens.is_equal_approx(camera.global_transform), "Camera seek")
	u.data["clock"] = { "increments": advances, "peak_s": peak, "rest_s": before, "last": end_pose }


func _aperture() -> void:
	study.call("sample", 0.5 / 30.0)
	var camera: Camera3D = study.get_node("Camera")
	var reflection: Camera3D = study.get_node("Mirror/Silver")
	u.check(reflection.get_viewport().size == gate.size, "Native reflection")
	var head: Transform3D = actor.get("head_anchor")
	var point := head.origin + Vector3.UP * 0.12
	var virtual := point
	virtual.z = 2.0 * study.get_node("Pane").position.z - point.z
	var face := camera.unproject_position(virtual) / Vector2(gate.size)
	var other := reflection.unproject_position(point) / Vector2(reflection.get_viewport().size)
	var diff := Vector2(1.0 - other.x, other.y).distance_to(face)
	u.check(diff < 0.00001 and Rect2(0, 0, 1, 1).has_point(face), "Visor reflection in glass")
	u.data["image"] = { "mirror_error": diff, "position": [face.x, face.y] }
	var sets: Dictionary = {}
	for label: String in ["Seat0", "Bay0", "Saloon"]:
		var piece: MeshInstance3D = study.get_node(label)
		sets[label] = piece.global_transform * piece.mesh.get_faces()
	var beams: Dictionary = {}
	var from := camera.global_position
	var samples := { "cushion": Vector3(0.29, 0.458, 0.38), "emblem": Vector3(0.29, 0.82, 0.196) }
	for key: String in samples:
		var uv := camera.unproject_position(samples[key]) / Vector2(gate.size)
		beams[key] = _intersect(sets, from, samples[key], uv)
	for uv: Vector2 in [Vector2(0.47, 0.751), Vector2(0.65, 0.64), Vector2(0.43, 0.41)]:
		var ray := camera.project_ray_normal(uv * Vector2(gate.size))
		beams[str(uv)] = _intersect(sets, from, from + 6.0 * ray, uv)
	u.data["obstructions"] = beams
	var feet: Dictionary = {}
	for id: String in ["End", "Centre", "Coach"]:
		var leg: MeshInstance3D = study.get_node("Plant/Block/" + id)
		var bounds := leg.global_transform * leg.get_aabb()
		var bottom := bounds.position.y
		var top := bounds.end.y
		u.check(bottom < -0.896 and top > 0.14, "Buried support at " + id)
		feet[id] = [bottom, top]
	u.data["post_heights_m"] = feet


func _intersect(sets: Dictionary, origin: Vector3, target: Vector3, uv: Vector2) -> Dictionary:
	var closest := origin.distance_to(target)
	var winner := "open"
	var front := target
	for label: String in sets:
		var faces: PackedVector3Array = sets[label]
		for k: int in range(0, faces.size(), 3):
			var hit: Variant = Geometry3D.segment_intersects_triangle(
					origin,
					target,
					faces[k],
					faces[k + 1],
					faces[k + 2]
			)
			if hit == null:
				continue
			var gap := origin.distance_to(hit)
			if gap < closest:
				closest = gap
				winner = label
				front = hit
	return { "xy": [uv.x, uv.y], "first": winner, "surface_m": _v(front), "intended_m": _v(target) }
