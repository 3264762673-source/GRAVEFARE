extends "res://tests/induction/cg_reel.gd"
## Private set only. opt_in=1 samples all 501 frame centres without rendering.
## A rendered check with shots=0,36,42,51,277 instead saves the requested
## views in the isolated check output. Use shot_ms=1700,2380,2570 for
## exact gesture instants. Neither mode loads a game or a profile.

const KEY_TIMES := [
	0,
	520,
	1199,
	1200,
	1201,
	1400,
	1480,
	1699,
	1700,
	1701,
	1860,
	1910,
	2000,
	2090,
	2180,
	2220,
	2270,
	3056,
	3399,
	3400,
	3401,
	3840,
	4700,
	6950,
	7000,
	8880,
	9240,
	9380,
	9570,
	9920,
	10270,
	11300,
	11580,
	12030,
	13730,
	14400,
	15300,
	16700,
]
const PADS := [16582, 16452, 16445, 16466, 16495]
const PLATES := [8906, 10122, 9806, 9527, 9300]
const BENCH_VIEWS := ["front", "side", "near", "track", "right", "oblique"]
const OTHER_NORMAL := Vector3(-0.83703, 0.15675, -0.52423)
const SEAM := 4313
const RESULT := "CG_BENCH_RESULT"

var coach: Node3D
var actor: Node3D
var rig: Skeleton3D
var hand: Skeleton3D
var body: MeshInstance3D
var fare: MeshInstance3D
var leather: ShaderMaterial
var base_act: SkeletonModifier3D
var body_skin: Surface
var glove_skin: Surface
var free_skin: Surface
var supported_skin: Surface
var free_gear: Surface
var rest_gear: Surface
var right_glove := PackedInt32Array()
var right_plates := PackedInt32Array()
var gear: MeshInstance3D
var floor_y: float
var contact_plane: Plane
var panel := PackedVector2Array()
var knee_guard := PackedInt32Array()
var soles := PackedInt32Array()
var sole_start := PackedVector3Array()
var seat_scan := PackedInt32Array()
var outlets := PackedInt32Array()
var fingers := PackedInt32Array()
var grip_edges := PackedInt32Array()
var grip_vertices := PackedVector3Array()
var palm_limit: float = INF
var lip: float
var stamp: float
var request: bool
var right_focus: Vector3
var measured: Dictionary
var observations: Array[Dictionary] = []
var instants: Dictionary = {}
var extrema: Dictionary = {}


func _run() -> void:
	u = Util.new(self)
	u.check(
			_arg("opt_in", "0") == "1" and not u.out_dir.is_empty(),
			"Private opt-in and isolated output required"
	)
	if not u.failures.is_empty():
		u.finish(RESULT)
		return
	seed(122315)
	event_id = 53
	_open_coach_set()
	lens = film.get_node("Camera")
	coach = stage_fixture.get_node("RailSet")
	actor = film.get_node("Stage")
	rig = actor.get_node("Marine/Model/Armature/Skeleton3D")
	hand = rig.get_node("HandAct/Wrist/Fingers")
	body = rig.get_node("char1")
	fare = rig.get_node("HandAct/Wrist/Fare")
	leather = coach.get_node("Seat0").material_override
	_sample(0.0)
	await u.frames(4)
	u.check(is_equal_approx(film._duration, 16.7) and game == null, "Isolated authored duration")
	if _arg("shots", "").is_empty() and _arg("shot_ms", "").is_empty():
		_prepare()
		rig.skeleton_updated.connect(_observe)
		await _validate()
		base_act.free()
	else:
		await _inspect()
	stage_fixture.queue_free()
	await u.frames(4)
	u.finish(RESULT)


func _prepare() -> void:
	base_act = load("res://game/induction/acting.gd").new()
	gear = rig.get_node("Harness/Fittings")
	free_skin = Surface.new(body)
	free_gear = Surface.new(gear)
	body_skin = free_skin
	for i: int in free_skin.positions.size():
		if free_skin.bones[i * 4] >= 24 or free_skin.bones[i * 4] == 15:
			right_glove.append(i)
	for i: int in free_gear.positions.size():
		if free_gear.bones[i * 4] >= 24 or free_gear.bones[i * 4] == 15:
			right_plates.append(i)
	u.check(right_glove.size() >= 545 and right_plates.size() > 1200, "Live right glove and armour")
	glove_skin = Surface.new(hand.get_node("Glove"))
	var original: Array = actor._walking_mesh.surface_get_arrays(0)
	u.check(body_skin.positions == original[Mesh.ARRAY_VERTEX], "Original body vertices")
	u.check(body_skin.indices == original[Mesh.ARRAY_INDEX], "Original body faces")
	u.check(body_skin.slots.size() == 38 and free_gear.slots.size() == 38, "Finger joints")
	u.check(
			leather.resource_local_to_scene and leather.get_shader_parameter(&"motion") == 3,
			"Local pad material"
	)
	for i: int in range(1, 5):
		var neighbour: ShaderMaterial = coach.get_node("Seat%d" % i).material_override
		u.check(
				neighbour != leather and neighbour.get_shader_parameter(&"motion") == 0,
				"Fixed neighbour"
		)
	var pad: Array = coach.get_node("Seat0").mesh.surface_get_arrays(0)
	var points: PackedVector3Array = pad[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = pad[Mesh.ARRAY_INDEX]
	var groups: PackedVector2Array = pad[Mesh.ARRAY_TEX_UV2]
	var supports := Vector2i.ZERO
	for v: Vector3 in points:
		if absf(v.y) < 0.00001:
			supports[int(v.x > 0.0)] += 1
	var a: int = indices[3490 * 3]
	var b: int = indices[3490 * 3 + 1]
	var c: int = indices[3490 * 3 + 2]
	contact_plane = Plane(points[a], points[b], points[c])
	u.check(supports.x > 0 and supports.y > 0, "Both original support feet")
	for id: int in [a, b, c]:
		var v: Vector3 = points[id]
		panel.append(Vector2(v.x, v.z))
		u.check(
				groups[id].y == 4.0 and v.x > 0.0 and v.z > 0.27 and v.y >= 0.45 and v.y < 0.47,
				"Loaded leather triangle"
		)
	u.check(is_equal_approx(points[b].y, 0.4665), "Bench crown")
	var deck: Array = coach.get_node("Saloon").mesh.surface_get_arrays(0)
	var floor_points: PackedVector3Array = deck[Mesh.ARRAY_VERTEX]
	var floor_indices: PackedInt32Array = deck[Mesh.ARRAY_INDEX]
	floor_y = floor_points[floor_indices[66 * 3]].y
	u.check(is_equal_approx(floor_y, -0.001), "Original floorboard")
	for i: int in body_skin.positions.size():
		var v: Vector3 = body_skin.positions[i]
		if v.x > 0.0 and v.y > 0.42 and v.y < 0.75 and v.z > 0.037:
			knee_guard.append(i)
		if v.y < 0.002:
			soles.append(i)
		if absf(v.x) < 0.22 and v.y < 0.90 and v.y > 0.70 and v.z < -0.01:
			seat_scan.append(i)
		if v.z < -0.30 and v.y > 1.57:
			outlets.append(i)
	u.check(
			SEAM in seat_scan and soles.size() > 280 and outlets.size() > 80,
			"Measured support regions"
	)
	var ticket: Array = fare.mesh.surface_get_arrays(0)
	var paper: PackedVector3Array = ticket[Mesh.ARRAY_VERTEX]
	for p: Vector3 in paper:
		lip = maxf(lip, p.x)
		if p.z > 0.0:
			stamp = maxf(stamp, p.x)
		p.z += _warp(p)
		palm_limit = minf(palm_limit, p.dot(OTHER_NORMAL))
	u.check(
			is_equal_approx(lip, 0.079) and is_equal_approx(stamp, 0.0731),
			"Actual fare and embossing"
	)
	for i: int in glove_skin.positions.size():
		var bone: int = glove_skin.dominant(i)
		fingers.append(1 if bone >= 13 else (-1 if bone in [1, 2, 3] else 0))
	grip_vertices.resize(fingers.size())
	u.data["geometry"] = {
		"right_skin_vertices": right_glove.size(),
		"right_fitting_vertices": right_plates.size(),
		"sole_vertices": soles.size(),
		"support_vertices": [supports.x, supports.y],
		"seat_vertices": seat_scan.size(),
		"outlet_vertices": outlets.size(),
		"glove_vertices": fingers.size(),
		"ticket_vertices": paper.size(),
		"plane_mm": points[b].y * 1000.0,
		"floor_mm": floor_y * 1000.0,
	}


func _warp(p: Vector3) -> float:
	# At this time the original paper material has flutter=0, slip=1.
	return (p.x + 0.08) * (p.x + 0.08) * 0.021 + 0.0035 * p.y


func _check_hand() -> Dictionary:
	glove_skin.refresh(fare.transform.affine_inverse() * hand.transform)
	var spare: float = INF
	var gaps := Vector2(INF, INF)
	for i: int in fingers.size():
		var v: Vector3 = glove_skin.point(i)
		if fingers[i] == 0:
			spare = minf(spare, palm_limit - v.dot(OTHER_NORMAL))
			continue
		grip_vertices[i] = v
		if v.x <= lip:
			if fingers[i] > 0:
				gaps.x = minf(gaps.x, v.z - _warp(v) - (0.0025 if v.x <= stamp else 0.0))
			else:
				gaps.y = minf(gaps.y, _warp(v) - v.z)
	if grip_edges.is_empty():
		_find_rim_edges()
	for pair: int in range(0, grip_edges.size(), 2):
		var i: int = grip_edges[pair]
		var a: Vector3 = grip_vertices[i]
		var b: Vector3 = grip_vertices[grip_edges[pair + 1]]
		for x: float in [lip, stamp]:
			if minf(a.x, b.x) > x or maxf(a.x, b.x) < x or a.x == b.x:
				continue
			var edge: Vector3 = a.lerp(b, (x - a.x) / (b.x - a.x))
			if fingers[i] > 0:
				gaps.x = minf(gaps.x, edge.z - _warp(edge) - (0.0025 if x == stamp else 0.0))
			else:
				gaps.y = minf(gaps.y, _warp(edge) - edge.z)
	var scale_mm: float = fare.global_basis.x.length() * 1000.0
	return {
		"thumb_mm": gaps.x * scale_mm,
		"index_mm": gaps.y * scale_mm,
		"other_mm": spare * scale_mm,
	}


func _find_rim_edges() -> void:
	# Both pinching digits are locked relative to the ticket. Clip their
	# actual mesh edges to the rim and the bounds of its embossed face.
	var idx: PackedInt32Array = glove_skin.indices
	for k: int in idx.size():
		var i: int = idx[k]
		var j: int = idx[k - 2 if k % 3 == 2 else k + 1]
		if fingers[i] == 0 or fingers[j] != fingers[i]:
			continue
		var a: float = grip_vertices[i].x
		var b: float = grip_vertices[j].x
		if minf(a, b) < lip + 0.0001 and maxf(a, b) > stamp - 0.0001:
			grip_edges.append(i)
			grip_edges.append(j)
	u.check(not grip_edges.is_empty(), "Actual rim edges")


func _joint(key: StringName) -> Vector3:
	return rig.get_bone_global_pose(rig.find_bone(key)).origin


func _knee(prefix: String) -> float:
	var knee: Vector3 = _joint(prefix + "Leg")
	return rad_to_deg((_joint(prefix + "UpLeg") - knee).angle_to(_joint(prefix + "Foot") - knee))


func _binding_check(opened: Surface, closed: Surface) -> void:
	u.check(
			opened.positions == closed.positions and opened.indices == closed.indices
			and opened.source.surface_get_material(0) == closed.source.surface_get_material(0),
			"Unchanged surface, topology and material"
	)
	var changed: int = 0
	var untouched: bool = true
	var valid: bool = closed.slots.size() == 24 and closed.slots[15] == rig.find_bone(&"RightHand")
	for i: int in closed.positions.size():
		var k: int = i * 4
		if closed.bones[k] != 15:
			for j: int in range(k, k + 4):
				if closed.bones[j] != opened.bones[j] or closed.weights[j] != opened.weights[j]:
					untouched = false
			continue
		if opened.bones[k] >= 24 or opened.bones[k + 2] >= 24:
			changed += 1
		var total: float = 0.0
		for j: int in range(k, k + 4):
			var slot: int = opened.bones[j]
			if slot == 15 or slot >= 24:
				total += opened.weights[j]
			elif opened.bones[j] != closed.bones[j] or opened.weights[j] != closed.weights[j]:
				valid = false
		if absf(total - closed.weights[k]) > 0.00004:
			valid = false
	u.check(untouched and valid and changed > 0, "Only the right wrist share moves to the digits")
	u.data.geometry["remapped_glove" if opened == free_skin else "remapped_fittings"] = changed


func _observe() -> void:
	# Modifier poses are restored after skinning. Sample inside the final
	# skeleton signal, including the actual weight on each side of a seam.
	if not request:
		return
	request = false
	var mount: Transform3D = coach.global_transform.affine_inverse() * rig.global_transform
	if film.elapsed >= 3.4:
		if supported_skin == null:
			supported_skin = Surface.new(body)
			rest_gear = Surface.new(gear)
			var original: Array = actor._walking_mesh.surface_get_arrays(0)
			u.check(supported_skin.bones == original[Mesh.ARRAY_BONES], "Original bone assignments")
			u.check(
					body.mesh == actor._seated_mesh and gear.mesh == actor._fingers.reach_fittings,
					"Restored original knee-support surfaces"
			)
			_binding_check(free_skin, supported_skin)
			_binding_check(free_gear, rest_gear)
		body_skin = supported_skin
	else:
		body_skin = free_skin
	body_skin.refresh(mount)
	var depth: float = leather.get_shader_parameter(&"rider_depth")
	var gap: float = INF
	var bottom: Vector3 = body_skin.point(SEAM)
	for i: int in seat_scan:
		var v: Vector3 = body_skin.point(i)
		if v.x > 0.045 and v.x < 0.54 and v.z > 0.27 and v.z < 0.593:
			var gap_y: float = contact_plane.distance_to(v) / contact_plane.normal.y + depth
			gap = minf(gap, gap_y)
	if film.elapsed >= 1.2:
		var p := Vector2(bottom.x, bottom.z)
		u.check(
				Geometry2D.point_is_inside_triangle(p, panel[0], panel[1], panel[2]),
				"Loaded triangle"
		)
	var pack: float = 0.0
	for i: int in outlets:
		pack += body_skin.point(i).y
	var slide: float = 0.0
	var deep: float = INF
	var tread := Vector4(INF, INF, INF, INF)
	for j: int in soles.size():
		var i: int = soles[j]
		var v: Vector3 = body_skin.point(i)
		var rest: Vector3 = body_skin.positions[i]
		var group: int = 2 * int(rest.x > 0.0) + int(rest.z > 0.10)
		tread[group] = minf(tread[group], v.y - floor_y)
		deep = minf(deep, v.y - floor_y)
		if sole_start.size() <= j:
			sole_start.append(v)
		var delta: Vector3 = v - sole_start[j]
		slide = maxf(slide, Vector2(delta.x, delta.z).length())
	var reach: Vector3 = _joint(&"Head").direction_to(_joint(&"headfront"))
	var pitch: float = rad_to_deg(asin(-reach.y))
	var seconds: float = film.elapsed
	base_act.sample_role(&"home", minf(5.2, seconds * 5.2 / 6.0), 5.2, seconds / film._duration)
	var gaze: Vector3 = actor._acting._gaze - base_act._gaze
	var chest: Vector3 = actor._acting._torso - base_act._torso
	var shrug: Vector2 = actor._acting._lift - base_act._lift
	var hips: Vector3 = mount * _joint(&"Hips")
	var head: Vector3 = mount * _joint(&"Head")
	var shoulder: Vector3 = mount * _joint(&"LeftArm")
	var shutter: ColorRect = film.get_node("HudLayer/Film/Shutter")
	var eye: Vector3 = coach.to_local(lens.global_position)
	var profile: float = (
			(contact_plane.distance_to(bottom) / contact_plane.normal.y + depth)
			* 1000.0
	)
	var original: MeshInstance3D = coach.get_node("Ticket")
	var metal: ShaderMaterial = fare.material_override
	u.check(fare.visible and not original.visible, "One fare")
	u.check(fare.mesh == original.mesh and metal == original.material_override, "Original ticket")
	u.check(is_zero_approx(metal.get_shader_parameter(&"flutter")), "Flutter has ended")
	u.check(is_equal_approx(metal.get_shader_parameter(&"slip"), 1.0), "Original curl")
	measured = {
		"seconds": seconds,
		"shutter": shutter.color.a,
		"seat_gap_mm": gap * 1000.0,
		"seam_mm": profile,
		"seat_x": bottom.x,
		"seat_z": bottom.z,
		"depth_mm": depth * 1000.0,
		"heel_low_mm": deep * 1000.0,
		"heel_high_mm": maxf(tread.x, tread.z) * 1000.0,
		"sole_high_mm": maxf(tread.y, tread.w) * 1000.0,
		"slide_mm": slide * 1000.0,
		"left_angle": _knee("Left"),
		"right_angle": _knee("Right"),
		"pack_y": pack / outlets.size(),
		"hips_y": hips.y,
		"head_y": head.y,
		"shoulder_y": shoulder.y,
		"eye_y": eye.y,
		"fov": lens.fov,
		"pitch": pitch,
		"gaze_x": gaze.x,
		"gaze_y": gaze.y,
		"torso_y": chest.y,
		"shoulder_relax": shrug.y,
		"warm": actor._key.light_color.g,
		"sun": leather.get_shader_parameter(&"sun"),
		"bag_pressure": leather.get_shader_parameter(&"pressure"),
	}
	measured.merge(_check_hand())
	measured.merge(_project(mount))
	_free_metrics(mount)


# The original right glove has one skinning slot for the palm. Compare
# each actual animated pad and fitting with the folded original at the
# same wrist transform. Arm travel alone cannot satisfy these checks.
func _free_metrics(mount: Transform3D) -> void:
	var moving: bool = film.elapsed < 3.4
	var current: Surface = free_gear if moving else rest_gear
	u.check(
			body.skin == body_skin.skin and gear.skin == current.skin
			and body.mesh == body_skin.source and gear.mesh == current.source,
			"Visible skin pair follows the clock"
	)
	var wrist: Vector3 = mount * _joint(&"RightHand")
	var elbow: Vector3 = mount * _joint(&"RightForeArm")
	var upper: Vector3 = mount * _joint(&"RightArm")
	var forearm: Basis = body_skin.palette[14].basis.orthonormalized()
	var palm: Basis = body_skin.palette[15].basis.orthonormalized()
	var angle: float = forearm.get_rotation_quaternion().angle_to(palm.get_rotation_quaternion())
	measured["wrist_flex"] = rad_to_deg(angle)
	measured["wrist_chest_mm"] = (wrist.y - (mount * _joint(&"Spine")).y) * 1000.0
	measured["elbow_angle"] = rad_to_deg((upper - elbow).angle_to(wrist - elbow))
	_free_vector("wrist", wrist)
	_free_vector("elbow", elbow)
	_free_vector("palm", palm.x)
	_free_vector("back", palm.y)
	current.refresh(mount)
	for i: int in PADS.size():
		var pad: int = PADS[i]
		var plate: int = PLATES[i]
		var tip: Vector3 = body_skin.point(pad)
		var shell: Vector3 = current.point(plate)
		_free_vector("tip%d" % i, tip)
		_free_vector("plate%d" % i, shell)
		measured["pad_mm%d" % i] = tip.distance_to(body_skin.folded(pad)) * 1000.0
		measured["plate_mm%d" % i] = shell.distance_to(current.folded(plate)) * 1000.0
		measured["fit_mm%d" % i] = tip.distance_to(shell) * 1000.0
	if film.elapsed > 3.4:
		return
	var to_lens: Transform3D = lens.global_transform.affine_inverse() * coach.global_transform
	var tangent: float = tan(deg_to_rad(lens.fov) * 0.5)
	var left: Transform3D = mount * rig.get_bone_global_pose(rig.find_bone(&"LeftHand"))
	var token: Transform3D = left * fare.transform
	var ticket: Transform3D = token.affine_inverse()
	var clearance: float = INF
	var far_right: float = 0.0
	var far_left: float = 1.0
	var base: float = 0.0
	var top: float = 1.0
	for side: int in 2:
		var probe: Surface = body_skin if side == 0 else current
		var region: PackedInt32Array = right_glove if side == 0 else right_plates
		for id: int in region:
			var world: Vector3 = probe.point(id)
			var p: Vector3 = to_lens * world
			var x: float = 0.5 - p.x * (9.0 / 16.0) / (2.0 * tangent * p.z)
			var y: float = 0.5 + p.y / (2.0 * tangent * p.z)
			far_left = minf(far_left, x)
			far_right = maxf(far_right, x)
			base = maxf(base, y)
			top = minf(top, y)
			var local: Vector3 = (ticket * world).abs() - Vector3(lip, 0.043, 0.0065)
			clearance = minf(clearance, local.max(Vector3.ZERO).length_squared())
	var token_left: float = 1.0
	for x: float in [-lip, lip]:
		for y: float in [-0.043, 0.043]:
			var corner := Vector3(x, y, 0.0)
			corner.z = _warp(corner)
			var p: Vector3 = to_lens * token * corner
			token_left = minf(token_left, 0.5 - p.x * (9.0 / 16.0) / (2.0 * tangent * p.z))
	measured["free_ticket_mm"] = sqrt(clearance) * token.basis.x.length() * 1000.0
	measured["free_ticket_dx"] = token_left - far_right
	measured["free_bottom"] = base
	measured["free_top"] = top
	measured["free_left"] = far_left
	measured["free_right"] = far_right


func _free_vector(key: String, p: Vector3) -> void:
	measured[key + "_x"] = p.x
	measured[key + "_y"] = p.y
	measured[key + "_z"] = p.z


func _read_vector(row: Dictionary, key: String) -> Vector3:
	return Vector3(row[key + "_x"], row[key + "_y"], row[key + "_z"])


func _project(mount: Transform3D) -> Dictionary:
	var loaded: Vector3 = 0.40 * body_skin.point(11433)
	loaded += 0.45 * body_skin.point(18906) + 0.15 * body_skin.point(18905)
	var brace_mm: float = 1000.0 * loaded.distance_to(body_skin.point(16497))
	var left: Vector3 = _joint(&"LeftArm")
	var right: Vector3 = _joint(&"RightArm")
	var hand_left: Vector3 = _joint(&"LeftHand")
	var hand_right: Vector3 = _joint(&"RightHand")
	var left_span: float = (
			left.distance_to(_joint(&"LeftForeArm"))
			+ _joint(&"LeftForeArm").distance_to(hand_left)
	)
	var right_span: float = (
			right.distance_to(_joint(&"RightForeArm"))
			+ _joint(&"RightForeArm").distance_to(hand_right)
	)
	var reach: float = maxf(
			left.distance_to(hand_left) / left_span,
			right.distance_to(hand_right) / right_span
	)
	var lens_space: Transform3D = lens.global_transform.affine_inverse() * fare.global_transform
	var tangent: float = tan(deg_to_rad(lens.fov) * 0.5)
	var lower: float = 0.0
	var upper: float = 1.0
	var outer: float = 0.0
	for x: float in [-lip, lip]:
		for y: float in [-0.043, 0.043]:
			var v := Vector3(x, y, 0)
			v.z = _warp(v)
			var projected: Vector3 = lens_space * v
			var h: float = 0.5 + projected.y / (2.0 * tangent * projected.z)
			lower = maxf(lower, h)
			upper = minf(upper, h)
			outer = maxf(outer, absf(projected.x / (tangent * projected.z)) * 9.0 / 16.0)
	var mount_hand: Transform3D = mount * rig.get_bone_global_pose(rig.find_bone(&"LeftHand"))
	var to_ticket: Transform3D = (mount_hand * fare.transform).affine_inverse()
	var knee_mm: float = INF
	for i: int in knee_guard:
		var local: Vector3 = to_ticket * body_skin.point(i)
		var d := Vector3(
				maxf(absf(local.x) - lip, 0),
				maxf(absf(local.y) - 0.043, 0),
				maxf(absf(local.z) - 0.0065, 0)
		)
		knee_mm = minf(knee_mm, d.length_squared())
	return {
		"knee_clearance_mm": sqrt(knee_mm) * fare.global_basis.x.length() * 1000.0,
		"brace_mm": brace_mm,
		"reach": reach,
		"ticket_bottom": lower,
		"ticket_top": upper,
		"ticket_x": outer,
	}


func _measure_set(seconds: float) -> Dictionary:
	request = true
	_sample(seconds)
	await process_frame
	if request:
		await process_frame
	u.check(not request, "Skin updates at %.4f" % seconds)
	return measured


func _range(key: String, value: float) -> void:
	var bounds: Array = extrema.get(key, [INF, -INF])
	bounds[0] = minf(bounds[0], value)
	bounds[1] = maxf(bounds[1], value)
	extrema[key] = bounds


func _validate() -> void:
	var first_loaded: int = -1
	var low: int = 0
	var pack_low: int = 0
	var head_low: int = 0
	var peak_pitch: int = 210
	var hits: int = 0
	var previous: float = 0.0
	for frame: int in 501:
		var t: float = (frame + 0.5) / FPS
		var row: Dictionary = await _measure_set(t)
		observations.append(row)
		for key: String in [
			"heel_low_mm",
			"heel_high_mm",
			"sole_high_mm",
			"slide_mm",
			"thumb_mm",
			"index_mm",
			"other_mm",
			"bag_pressure",
			"knee_clearance_mm",
			"reach",
			"ticket_top",
			"ticket_bottom",
			"ticket_x",
		]:
			_range(key, row[key])
		if t < 3.4:
			_range("withdrawal_mm", row.brace_mm)
			for key: String in [
				"free_ticket_mm", "free_ticket_dx", "free_left", "free_right", "free_top",
				"free_bottom", "wrist_flex", "elbow_angle"
			]:
				_range(key, row[key])
			if t < 1.7:
				_range("free_opening", row.free_bottom)
		else:
			_range("brace_mm", row.brace_mm)
		if t < 1.2:
			_range("unloaded_mm", row.seat_gap_mm)
			_range("before_mm", row.depth_mm)
		else:
			_range("supported_mm", row.seat_gap_mm)
			_range("contact_mm", row.seam_mm)
			if t >= 1.7:
				_range("settled_mm", row.depth_mm)
		if t < 1.7:
			_range("opening_bottom", row.ticket_bottom)
		elif t >= 7.0 and t <= 11.3:
			_range("reply_bottom", row.ticket_bottom)
		if first_loaded < 0 and row.depth_mm > 0.0:
			first_loaded = frame
		if row.depth_mm > observations[low].depth_mm:
			low = frame
		if frame <= 51:
			if row.pack_y < observations[pack_low].pack_y:
				pack_low = frame
			if row.head_y < observations[head_low].head_y:
				head_low = frame
		if frame >= 210 and frame < 339:
			if row.pitch > observations[peak_pitch].pitch:
				peak_pitch = frame
			if row.gaze_x > 9.001 and previous <= 9.001:
				hits += 1
			previous = row.gaze_x
		if not u.failures.is_empty():
			break
	u.data["samples"] = observations.size()
	u.data["bounds"] = extrema
	var counters: Dictionary = {
		"first_loaded": first_loaded,
		"low": low,
		"pack_low": pack_low,
		"head_low": head_low,
		"peak_pitch": peak_pitch,
		"nod_count": hits,
	}
	u.data["frames"] = counters
	if observations.size() != 501:
		u.check(false, "Expected 501 samples")
		return
	for ms: int in KEY_TIMES:
		instants[ms] = await _measure_set(ms * 0.001)
	for i: int in range(KEY_TIMES.size() - 1, -1, -1):
		var ms: int = KEY_TIMES[i]
		var copy_row: Dictionary = await _measure_set(ms * 0.001)
		for key: String in copy_row:
			_range("reverse_delta", absf(copy_row[key] - instants[ms][key]))
	_save_json(
			u.out_dir.path_join("physical.json"),
			{ "rows": observations, "instants_ms": instants }
	)
	_checks()
	await _recover()


func _checks() -> void:
	u.check(
			extrema.unloaded_mm[0] > 0 and extrema.before_mm[1] == 0,
			"Clear leather before first contact"
	)
	u.check(
			extrema.supported_mm[0] > -0.6 and extrema.supported_mm[1] < 0.6,
			"Loaded seam within 0.6 mm"
	)
	u.check(
			extrema.heel_low_mm[0] > -0.5
			and extrema.heel_high_mm[1] < 0.8
			and extrema.sole_high_mm[1] < 1.65,
			"Both heels and soles planted"
	)
	u.check(extrema.slide_mm[1] < 0.5, "Stationary boot treads")
	u.check(extrema.thumb_mm[0] > 0 and extrema.thumb_mm[1] < 1.0, "Thumb pad at edge")
	u.check(extrema.index_mm[0] > 0 and extrema.index_mm[1] < 1.0, "Index pad behind edge")
	u.check(extrema.other_mm[0] > 0.0, "No palm or other finger through paper")
	u.check(extrema.bag_pressure[1] == 0.0, "Satchel load has cleared")
	u.check(extrema.reverse_delta[1] < 0.05, "Absolute reverse seeks")
	u.check(instants[1700].brace_mm > 300.0, "Free hand already raised at the cut")
	u.check(instants[3400].brace_mm < 0.5, "Free hand reaches its knee by 3.400 s")
	u.check(extrema.brace_mm[1] < 0.5, "Other hand supported on actual knee")
	u.check(extrema.reach[1] < 0.99, "No arm clamps at full extension")
	u.check(extrema.knee_clearance_mm[0] > 0, "Ticket clear of raised knee guard")
	u.check(
			extrema.ticket_x[1] < 1.0
			and extrema.ticket_bottom[1] < 1.0
			and extrema.ticket_top[0] > 0.0,
			"All corners inside lens"
	)
	u.check(extrema.opening_bottom[1] < 0.8, "Room below original gesture")
	u.check(extrema.reply_bottom[1] < 0.90, "Room below answer")
	u.check(u.data.frames.nod_count == 1, "One answer")
	u.check(u.data.frames.peak_pitch in range(277, 283), "Lowest visor during hold")

	_free_motion()
	_check_clock()


func _free_motion() -> void:
	var chest: Dictionary = instants[1700]
	var relaxed: Dictionary = instants[1860]
	var home: Dictionary = instants[3400]
	u.check(
			absf(chest.wrist_chest_mm) < 50 and chest.brace_mm > 400
			and chest.tip1_y > chest.wrist_y + 0.14 and chest.back_z < -0.60,
			"Open acknowledgement at chest height on the original clock"
	)
	u.check(
			relaxed.wrist_flex < chest.wrist_flex - 2.0
			and absf(relaxed.wrist_y - chest.wrist_y) < 0.01,
			"Release the wrist before lowering the arm"
	)
	var tracks: Array[String] = ["wrist", "elbow"]
	var half_pad: Array[int] = []
	var half_plate: Array[int] = []
	for digit: int in PADS.size():
		var pad: String = "pad_mm%d" % digit
		var shell: String = "plate_mm%d" % digit
		var fit: String = "fit_mm%d" % digit
		tracks.append("tip%d" % digit)
		tracks.append("plate%d" % digit)
		u.check(
				chest[pad] > (15.0 if digit == 0 else 50.0)
				and chest[shell] > (7.0 if digit == 0 else 20.0)
				and absf(relaxed[pad] - chest[pad]) < 0.01
				and absf(relaxed[shell] - chest[shell]) < 0.01,
				"Wrist leads the visible finger and fitting %d" % digit
		)
		var pad_frame: int = -1
		var plate_frame: int = -1
		for frame: int in range(51, 103):
			var row: Dictionary = observations[frame]
			var prev: Dictionary = observations[frame - 1]
			if pad_frame < 0 and row[pad] <= chest[pad] * 0.5:
				pad_frame = frame
			if plate_frame < 0 and row[shell] <= chest[shell] * 0.5:
				plate_frame = frame
			_range("reopening_mm", maxf(row[pad] - prev[pad], row[shell] - prev[shell]))
			_range("fit_drift_mm", absf(row[fit] - chest[fit]))
		u.check(
				pad_frame > 57 and abs(pad_frame - plate_frame) <= 1
				and (digit == 0 or (pad_frame > half_pad[-1] and plate_frame > half_plate[-1])),
				"Ordered pad and plate closure %d" % digit
		)
		u.check(
				instants[3056][pad] < 0.01 and instants[3056][shell] < 0.01
				and home[pad] == 0 and home[shell] == 0,
				"Folded before support %d" % digit
		)
		half_pad.append(pad_frame)
		half_plate.append(plate_frame)
	for frame: int in range(1, 104):
		var row: Dictionary = observations[frame]
		var prev: Dictionary = observations[frame - 1]
		var step: float = 0.0
		var acceleration: float = 0.0
		for name: String in tracks:
			var delta: Vector3 = _read_vector(row, name) - _read_vector(prev, name)
			step = maxf(step, delta.length())
			if frame >= 2:
				var before: Vector3 = _read_vector(observations[frame - 2], name)
				var old_delta: Vector3 = _read_vector(prev, name) - before
				acceleration = maxf(acceleration, delta.distance_to(old_delta))
		_range("gesture_step_mm", 1000.0 * step)
		_range("gesture_accel_mm", 1000.0 * acceleration)
		for basis: String in ["palm", "back"]:
			var angle: float = _read_vector(prev, basis).angle_to(_read_vector(row, basis))
			_range("palm_step_deg", rad_to_deg(angle))
		if frame >= 52 and frame <= 102:
			_range("rise_mm", (row.wrist_y - prev.wrist_y) * 1000.0)
			_range("return_mm", row.brace_mm - prev.brace_mm)
	for ms: int in [1700, 3400]:
		for name: String in tracks:
			var before: Vector3 = _read_vector(instants[ms - 1], name)
			var mark: Vector3 = _read_vector(instants[ms], name)
			var after: Vector3 = _read_vector(instants[ms + 1], name)
			var step: float = maxf(before.distance_to(mark), mark.distance_to(after))
			_range("boundary_step_mm", 1000.0 * step)
	u.check(extrema.reopening_mm[1] < 0.01, "Single monotonic finger closure")
	u.check(extrema.fit_drift_mm[1] < 2.0, "Pads and their joint plates move together")
	u.check(extrema.rise_mm[1] <= 0.0 and extrema.return_mm[1] < 0.0, "One withdrawal")
	u.check(
			extrema.gesture_step_mm[1] < 30.0 and extrema.gesture_accel_mm[1] < 5.0
			and extrema.palm_step_deg[1] < 4.0 and extrema.boundary_step_mm[1] < 0.5,
			"Continuous elbow, wrist, pads and plates through both handoffs"
	)
	u.check(
			extrema.free_ticket_mm[0] > 70.0 and extrema.free_ticket_dx[0] > 0.025
			and extrema.free_left[0] > 0 and extrema.free_top[0] > 0
			and extrema.free_bottom[1] < 0.90 and extrema.free_opening[1] < 0.80,
			"Glove reads to the left of the ticket, with space below the opening"
	)
	u.check(
			extrema.wrist_flex[1] < 52 and extrema.elbow_angle[0] > 50
			and extrema.elbow_angle[1] < 130,
			"Forearm and wrist remain in anatomical range"
	)
	u.data["acknowledgement"] = {
		"wrist_height_m": chest.wrist_y,
		"wrist_chest_mm": chest.wrist_chest_mm,
		"raised_deg": chest.wrist_flex,
		"relaxed_deg": relaxed.wrist_flex,
		"pad_half_frames": half_pad,
		"plate_half_frames": half_plate,
		"support_mm": home.brace_mm,
	}


func _check_clock() -> void:
	var start: Dictionary = instants[0]
	var touch: Dictionary = instants[1200]
	var deep: Dictionary = instants[1400]
	var last: Dictionary = instants[1700]
	var lowest: int = u.data.frames.low
	u.check(instants[1199].seam_mm > 0.1 and instants[1199].depth_mm == 0, "Unloaded at 1199 ms")
	u.check(absf(touch.seam_mm) < 0.1 and touch.depth_mm == 0, "Contact at 1200 ms")
	u.check(
			instants[1201].depth_mm > 0 and u.data.frames.first_loaded == 36,
			"Load starts after contact"
	)
	u.check(
			absf(deep.depth_mm - 23.0) < 0.01 and absf(last.depth_mm - 16.0) < 0.01,
			"Compression and rebound"
	)
	u.check(lowest == 42 and u.data.frames.head_low in range(40, 44), "One weighted landing")
	u.check(
			u.data.frames.pack_low > lowest and u.data.frames.pack_low <= lowest + 3,
			"Delayed pack"
	)
	u.check(
			start.left_angle > touch.left_angle + 20.0
			and start.right_angle > touch.right_angle + 20.0,
			"Both knees bend before loading"
	)
	u.check(
			start.hips_y > touch.hips_y + 0.14 and deep.hips_y < last.hips_y,
			"Hip flex and recovery"
	)
	u.check(
			deep.head_y < last.head_y and deep.shoulder_y < last.shoulder_y,
			"Helmet and shoulder recover"
	)
	for i: int in range(1, observations.size()):
		var change: float = observations[i].depth_mm - observations[i - 1].depth_mm
		u.check(
				change >= -0.00001 if i <= lowest else change <= 0.00001,
				"No secondary compression"
		)
	u.check(
			absf(start.eye_y - last.eye_y - 0.22) < 0.0001 and absf(start.fov - 38.0) < 0.3,
			"Authored dolly"
	)
	u.check(start.shutter == 1.0 and instants[520].shutter == 0.0, "Original fade-in")
	u.check(instants[15300].shutter == 0.0 and instants[16700].shutter == 1.0, "Original fade-out")
	u.check(instants[4700].gaze_y == 0.0 and is_equal_approx(instants[6950].gaze_y, 18.0), "Listen")
	u.check(
			is_equal_approx(instants[8880].gaze_x, 9.0)
			and is_equal_approx(instants[9920].gaze_x, 9.0),
			"Nod bounds"
	)
	u.check(
			is_equal_approx(instants[9240].gaze_x, 23.0)
			and is_equal_approx(instants[9380].gaze_x, 23.0),
			"Nod hold"
	)
	u.check(absf(instants[9240].pitch - instants[9380].pitch) < 0.1, "Measured visor hold")
	u.check(instants[9570].shoulder_relax == 0.0 and instants[9920].shoulder_relax < 0.0, "Release")
	u.check(
			is_equal_approx(instants[9920].sun, start.sun) and instants[11300].sun > start.sun,
			"Light follows reply"
	)
	u.check(
			is_equal_approx(instants[11580].gaze_y, 18.0) and instants[12030].gaze_y < 18.0,
			"Head leads"
	)
	u.check(
			is_equal_approx(instants[12030].torso_y, 7.0)
			and is_equal_approx(instants[13730].gaze_y, -12.0),
			"Torso waits"
	)
	u.check(is_equal_approx(instants[14400].torso_y, -2.0), "Shoulder turn")
	var timing: Dictionary = {
		"contact_s": touch.seconds,
		"low_s": deep.seconds,
		"depth_mm": deep.depth_mm,
		"settled_s": last.seconds,
		"settled_mm": last.depth_mm,
		"hips_drop_mm": (start.hips_y - deep.hips_y) * 1000.0,
		"knee_start_deg": [start.left_angle, start.right_angle],
		"knee_contact_deg": [touch.left_angle, touch.right_angle],
		"visor_hold_deg": [instants[9240].pitch, instants[9380].pitch],
	}
	u.data["timing"] = timing


func _recover() -> void:
	actor.reset()
	u.check(
			not actor.visible and body.mesh == actor._fingers.ORIGINAL_BODY and not fare.visible,
			"Restored actor and hand"
	)
	u.check(
			gear.mesh == actor._fingers.ORIGINAL_GEAR and gear.skin == rest_gear.skin
			and body.skin == supported_skin.skin,
			"Skip during gesture restores both skins"
	)
	u.check(is_zero_approx(leather.get_shader_parameter(&"rider_depth")), "Reset leather")
	for tag: StringName in [&"reserved", &"window", &"seat", &"tunnel"]:
		coach.frame(lens, tag, 0.0)
		u.check(is_zero_approx(leather.get_shader_parameter(&"rider_depth")), "Clear " + tag)
		var expected: float = 0.0 if tag == &"seat" else 1.0
		u.check(
				is_equal_approx(leather.get_shader_parameter(&"pressure"), expected),
				"Original bag " + tag
		)
	actor.begin()
	var again: Dictionary = await _measure_set(1.4)
	u.check(absf(again.seam_mm - instants[1400].seam_mm) < 0.05, "Restart contact")
	u.check(absf(again.pad_mm1 - instants[1400].pad_mm1) < 0.01, "Restart raised hand")
	var jump: Dictionary = await _measure_set(9.38)
	u.check(jump.brace_mm < 0.5 and jump.pad_mm1 == 0.0, "Direct seek into original support")


func _aim_free_hand() -> void:
	var wrist: Transform3D = rig.get_bone_global_pose(rig.find_bone(&"RightHand"))
	var palm: Transform3D = rig.global_transform * wrist * body.skin.get_bind_pose(15)
	right_focus = palm * Vector3(-0.803, 1.358, 0.08)


func _inspect() -> void:
	u.check(DisplayServer.get_name() != "headless", "Private stills require rendered mode")
	var exact: bool = not _arg("shot_ms", "").is_empty()
	u.check(not exact or _arg("shots", "").is_empty(), "One time unit per still check")
	var key: String = "shot_ms" if exact else "shots"
	for token: String in _arg(key, "").split(","):
		var frame: int = token.to_int()
		u.check(
				token.is_valid_int() and frame >= 0 and frame < (16701 if exact else 501)
				and not samples.has(frame),
				"Unique film frame"
		)
		samples.append(frame)
	u.check(not samples.is_empty(), "At least one selected pose")
	if not u.failures.is_empty():
		return
	_open_gate()
	gate.size = Vector2i(1280, 720)
	rig.skeleton_updated.connect(_aim_free_hand)
	for frame: int in samples:
		await process_frame
		_sample(frame * 0.001 if exact else (frame + 0.5) / FPS)
		await RenderingServer.frame_post_draw
		for shot: String in BENCH_VIEWS:
			_sync_camera(lens)
			if shot == "right" or shot == "oblique":
				var position := Vector3(-0.13, 0.031, 0.56)
				if shot == "oblique":
					position = Vector3(-0.393, 0.072, 0.421)
				copy.global_position = right_focus + coach.global_basis * position
				copy.look_at(right_focus, Vector3.UP)
				copy.set_perspective(36.0, 0.01, 4.0)
			elif shot == "near":
				var point: Vector3 = fare.to_global(Vector3(0.068, 0.0, 0.0))
				var normal: Vector3 = fare.global_basis.z.normalized()
				var edge: Vector3 = fare.global_basis.x.normalized()
				copy.global_position = point + normal * 0.245 - edge * 0.295
				copy.look_at(point, fare.global_basis.y.normalized())
				copy.set_perspective(32.0, 0.01, 4.0)
			elif shot == "front" or shot == "side":
				var centre := Vector3(0.215, 0.884, 0.76)
				var offset := Vector3(0, 0, 1.78) if shot == "front" else Vector3(-1.34, 0, 0)
				copy.global_position = coach.to_global(centre + offset)
				copy.look_at(coach.to_global(centre), Vector3.UP)
				copy.set_orthogonal(1.98, 0.01, 3.2)
			gate.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
			var photo: Image = gate.get_texture().get_image()
			var pattern: String = "%s_%05dms.png" if exact else "%s_%03d.png"
			var name: String = pattern % [shot, frame]
			u.check(
					photo.get_size() == gate.size
					and photo.save_png(u.out_dir.path_join(name)) == OK,
					name
			)
	u.data[key] = samples
	u.data["views"] = BENCH_VIEWS
	gate.queue_free()


class Surface:
	var positions: PackedVector3Array
	var indices: PackedInt32Array
	var bones: PackedInt32Array
	var weights: PackedFloat32Array
	var source: ArrayMesh
	var skeleton: Skeleton3D
	var skin: Skin
	var slots := PackedInt32Array()
	var palette: Array[Transform3D] = []

	func _init(mesh: MeshInstance3D) -> void:
		source = mesh.mesh
		skeleton = mesh.get_node(mesh.skeleton)
		skin = mesh.skin
		var arrays: Array = mesh.mesh.surface_get_arrays(0)
		positions = arrays[Mesh.ARRAY_VERTEX]
		indices = arrays[Mesh.ARRAY_INDEX]
		bones = arrays[Mesh.ARRAY_BONES]
		weights = arrays[Mesh.ARRAY_WEIGHTS]
		for b: int in skin.get_bind_count():
			var key: StringName = skin.get_bind_name(b)
			slots.append(skeleton.find_bone(key) if key else skin.get_bind_bone(b))
		palette.resize(slots.size())

	func refresh(mount: Transform3D) -> void:
		for b: int in slots.size():
			palette[b] = mount * skeleton.get_bone_global_pose(slots[b]) * skin.get_bind_pose(b)

	func point(i: int) -> Vector3:
		var p := Vector3.ZERO
		for j: int in 4:
			var k: int = i * 4 + j
			if weights[k] > 0.0:
				p += (palette[bones[k]] * positions[i]) * weights[k]
		return p

	func folded(i: int) -> Vector3:
		var p := Vector3.ZERO
		for k: int in range(i * 4, i * 4 + 4):
			if weights[k] > 0.0:
				var slot: int = bones[k] if bones[k] < 24 else 15
				p += (palette[slot] * positions[i]) * weights[k]
		return p

	func dominant(i: int) -> int:
		var slot: int = i * 4
		for j: int in range(slot + 1, slot + 4):
			if weights[j] > weights[slot]:
				slot = j
		return slots[bones[slot]]
