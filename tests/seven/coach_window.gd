extends "res://tests/seven/through_cameras.gd"
## Replay the real skinned hands, recorded cues and camera at three film
## marks per line, including a silent reverse seek through both knock sets.

const LETTER_LINES: Array[StringName] = [
	&"mail",
	&"crayon",
	&"points",
	&"address",
	&"below",
	&"paint",
	&"promiseback",
	&"boarding",
	&"spring",
]
const READABLE: Array[StringName] = [&"crayon", &"address", &"paint", &"promiseback"]
const POST: Array[float] = [2.66, 2.90, 3.20]
const REPLY: Array[float] = [2.62, 2.86, 3.16]

var _contacts: Array[Dictionary] = []
var _pages: Array[Dictionary] = []


func _camera_marker() -> String:
	u.data["pages"] = _pages
	u.data["contacts"] = _contacts
	return "COACH_WINDOW_RESULT"


func _frame(key: StringName, time: float, suffix: String) -> void:
	await super._frame(key, time, suffix)
	var parcel: Node3D = _play._parcel
	var letter: MeshInstance3D = parcel._letter
	var title: String = "%s.%s" % [key, suffix]
	var carrying: bool = key in [&"code", &"latch", &"takeit"]
	u.check(parcel._press.is_visible_in_tree() == carrying, title + " recorder visibility")
	u.check(
			parcel._window.is_visible_in_tree() == (key == &"answerme"),
			title + " glass visibility"
	)
	if letter.visible:
		u.check(key in LETTER_LINES and letter.is_visible_in_tree(), title + " page visibility")
		_check_page(parcel, title, key in READABLE and suffix == "b")
	elif key in READABLE and suffix == "b":
		u.check(false, title + " missing drawing on main beat")
	if carrying:
		u.check(not mission.core.get_node("Crystal").is_visible_in_tree(), title + " empty stand")
	if suffix == "b" and key in [&"code", &"answerme"]:
		await _knocks(key, time - _play._local_seconds)
	if ((_sweep and suffix == "c") or (not _sweep and suffix == "b")) and key == &"spring":
		_play._skip_age = _play.skip_guard + 0.1
		_play.skip()
		u.check(not _play.active and not _play._stage.visible, "skip released stage")
		u.check(
				not letter.visible and not parcel._press.visible and not parcel._window.visible,
				"skip released all props"
		)


func _check_page(parcel: Node3D, title: String, readable: bool) -> void:
	var letter: MeshInstance3D = parcel._letter
	var fingers: Skeleton3D = parcel._fingers
	var thumb: Vector3 = fingers.get_bone_global_pose(15) * Vector3(1.95, 0, 0)
	var index: Vector3 = fingers.get_bone_global_pose(3) * Vector3(1.78, 0, 0)
	var tip_a: Vector3 = letter.to_local(fingers.to_global(thumb))
	var tip_b: Vector3 = letter.to_local(fingers.to_global(index))
	u.check(tip_a.z < -1.10 and tip_b.z > 1.02, title + " pads astride paper")
	var grasp: Vector3 = tip_a.lerp(tip_b, 0.568)
	u.check(grasp.distance_to(Vector3(9.779, -4.704, 0.0)) < 0.012, title + " seated corner")
	var size: Vector2 = _camera.get_viewport().get_visible_rect().size
	var bounds := Rect2()
	var corners: PackedVector2Array = []
	for corner: Vector2 in [Vector2(-12, -8), Vector2(-12, 8), Vector2(12, 8), Vector2(12, -8)]:
		var at: Vector3 = letter.to_global(Vector3(corner.x, corner.y, 0))
		var pt: Vector2 = _camera.unproject_position(at) / size
		bounds = Rect2(pt, Vector2.ZERO) if corners.is_empty() else bounds.expand(pt)
		corners.append(pt)
	_pages.append({ "name": title, "corners": str(bounds), "thumb": tip_a.z, "index": tip_b.z })
	if readable:
		u.check(Rect2(0.025, 0.143, 0.95, 0.55).encloses(bounds), title + " whole page framed")
		u.check(bounds.size.y > 0.089, title + " roof legible")


## CPU reference for the visible glove. Bone centres can still be several
## centimetres off the prop even with fingertips buried inside the surface.
## Skin only in this check. Production playback samples a small contact track.
func _closest(parcel: Node3D, pane: bool, arrays: Array) -> Vector4:
	var fingers: Skeleton3D = parcel._fingers
	var frame: Node3D = parcel if pane else parcel._sleeve
	var local: Transform3D = frame.global_transform.affine_inverse() * fingers.global_transform
	var poses: Array[Transform3D] = []
	for i: int in fingers.get_bone_count():
		var pose: Transform3D = local * fingers.get_bone_global_pose(i)
		poses.append(pose * fingers.get_bone_global_rest(i).affine_inverse())
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var sleeve: MeshInstance3D = parcel._sleeve.get_node(^"Grooves")
	var body: CylinderMesh = sleeve.mesh
	var drum_scale: float = frame.global_basis.x.length()
	var closest := Vector4(0.0, 0.0, 0.0, INF)
	for k: int in positions.size():
		var point := Vector3.ZERO
		var sum: float = 0.0
		for i: int in range(k * 4, k * 4 + 4):
			if weights[i] > 0.0:
				point += (poses[bones[i]] * positions[k]) * weights[i]
				sum += weights[i]
		if sum <= 0.0:
			continue
		point /= sum
		var gap: float = point.z - parcel.reply_at.z
		if not pane:
			var outside: float = absf(point.y) - body.height * 0.5
			var width: float = Vector2(point.x, point.z).length() - body.top_radius
			(
					gap
			) = (
					minf(maxf(width, outside), 0.0)
					+ Vector2(maxf(width, 0.0), maxf(outside, 0.0)).length()
			)
			gap *= drum_scale
		if gap < closest.w:
			closest = Vector4(point.x, point.y, point.z, gap)
	return closest


func _knocks(key: StringName, start: float) -> void:
	var pane: bool = key == &"answerme"
	var timeline: Array[float] = REPLY if pane else POST
	var parcel: Node3D = _play._parcel
	var glove: MeshInstance3D = parcel._fingers.get_node(^"Glove")
	var arrays: Array = glove.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	u.check(vertices.size() > 4000 and weights.size() == 4 * vertices.size(), "skinned glove")
	var src: Vector3
	for i: int in [0, 1, 2, 0]:
		var local: float = timeline[i]
		var title: String = "%s.%d" % [key, i]
		_play.elapsed = start + local
		_play._sample_timeline(start + local, false)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var hit: Vector4 = _closest(parcel, pane, arrays)
		var hand := Vector3(hit.x, hit.y, hit.z)
		if pane:
			var timer: Vector4 = parcel._glass.get_shader_parameter(&"timecode")
			u.check(absf(timer[i]) < 0.001, title + " glass cue aligned")
			u.check(hand.distance_to(parcel.reply_at) < 0.028, title + " ripple on knuckle")
		else:
			u.check(absf(parcel._sleeve.position.z + 0.009) < 0.0001, title + " drum pulse")
			u.check(absf(hit.y) < 0.287, title + " inside playable drum height")
		u.check(
				hit.w >= -0.002 and hit.w < 0.006,
				title + " surface contact %.2f mm" % (hit.w * 1000.0)
		)
		_contacts.append({ "tag": title, "grip": str(hand), "gap_mm": hit.w * 1000.0 })
		if i == 0 and src.is_zero_approx():
			src = hand
		elif i == 0:
			u.check(src.distance_to(hand) < 0.001, title + " repeatable silent seek")
		if i < 2:
			var pull: float = start + 0.5 * (timeline[i] + timeline[i + 1])
			_play.elapsed = pull
			_play._sample_timeline(pull, false)
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var lift: Vector4 = _closest(parcel, pane, arrays)
			u.check(lift.w > 0.017, title + " rebound between knocks")
