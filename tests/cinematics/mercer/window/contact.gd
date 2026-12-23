extends RefCounted
## Two-sided segment tests on the exact indexed surfaces. No gameplay, collision
## bodies, capture geometry or debug primitives are inserted in the photographed set.
const LEFT := Vector3(-0.190, 0.194, 0)
const RIGHT := Vector3(0.193, 0.196, 0.001)
const WRIST := Vector3(0.087, 0.011, 0.020)
const AXIS := Vector3(1, 0.14, 0.52)
var bag: MeshInstance3D
var strap: MeshInstance3D
var glove: MeshInstance3D
var seat: MeshInstance3D
var camera: Camera3D
var bag_faces := PackedVector3Array()
var frame_faces := PackedVector3Array()
var lower := PackedInt32Array()
var ring := PackedInt32Array()
var mm := Transform3D.IDENTITY.scaled(Vector3.ONE * 1000.0)
var satchel := TriangleMesh.new()
var arm_bounds := AABB()
var pocket := AABB()
var vertex_index: int = -1


func _init(study: Node3D) -> void:
	bag = study.get_node("Bag") as MeshInstance3D
	strap = study.get_node("Bag/Shoulder") as MeshInstance3D
	glove = study.get_node("Bag/Glove") as MeshInstance3D
	seat = study.get_node("Seat0") as MeshInstance3D
	camera = study.get_node("Camera") as Camera3D
	bag_faces = _faces(bag)
	satchel.create_from_faces(mm * bag_faces)
	pocket = bag.mesh.get_aabb()
	var faces := _faces(seat)
	var rail := PackedVector3Array()
	for i in range(0, faces.size(), 3):
		if minf(faces[i].x, minf(faces[i + 1].x, faces[i + 2].x)) < 0.55:
			continue
		if maxf(faces[i].y, maxf(faces[i + 1].y, faces[i + 2].y)) < 0.48:
			continue
		for corner in 3:
			frame_faces.append(faces[i + corner])
			if maxf(faces[i].y, maxf(faces[i + 1].y, faces[i + 2].y)) <= 0.74:
				rail.append(faces[i + corner])
	arm_bounds = _bounds(rail)
	var verts: PackedVector3Array = glove.get("vertices")
	for i in verts.size():
		if (verts[i] - WRIST).dot(AXIS) > 0.549 * AXIS.length_squared():
			ring.append(i)
	var pad: Array = seat.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = pad[Mesh.ARRAY_VERTEX]
	for i in points.size():
		var p := points[i]
		if absf(p.x - 0.293) < 0.00001 and absf(p.z - 0.391) < 0.00001 and p.y > 0.440:
			vertex_index = i
	for finger in range(1, 4):
		for k in range(846 + 666 * finger + 540, 846 + 666 * (finger + 1), 3):
			lower.append(k)


func _faces(item: MeshInstance3D) -> PackedVector3Array:
	var arrays := item.mesh.surface_get_arrays(0)
	var pts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var out := PackedVector3Array()
	out.resize(order.size())
	for i in order.size():
		out[i] = pts[order[i]]
	return out


func _bounds(faces: PackedVector3Array) -> AABB:
	var box := AABB(faces[0], Vector3.ZERO)
	for p in faces:
		box = box.expand(p)
	return box


func _hits(
		faces: PackedVector3Array,
		target: TriangleMesh,
		box: AABB,
		skip_pins: bool
) -> Dictionary:
	var crossings: int = 0
	var first := Vector3.ZERO
	var last := Vector3.ZERO
	var index: int = -1
	for i in range(0, faces.size(), 3):
		var p := faces[i]
		var hull := AABB(p, Vector3.ZERO).expand(faces[i + 1]).expand(faces[i + 2])
		if not box.intersects(hull):
			continue
		for k in 3:
			var hit := target.intersect_segment(mm * faces[i + k], mm * faces[i + (k + 1) % 3])
			if hit.is_empty():
				continue
			var q: Vector3 = Vector3(hit["position"]) * 0.001
			if skip_pins and minf(q.distance_to(LEFT), q.distance_to(RIGHT)) < 0.026:
				continue
			if crossings == 0:
				first = q
				index = i
			crossings += 1
			last = q
	return { "count": crossings, "first": _vec(first), "last": _vec(last), "index": index }


func _vec(q: Vector3) -> Array:
	return [q.x, q.y, q.z]


func _pair(
		a: PackedVector3Array,
		mesh_a: TriangleMesh,
		box_a: AABB,
		b: PackedVector3Array,
		mesh_b: TriangleMesh,
		box_b: AABB,
		skip_pins: bool = false
) -> Dictionary:
	if not box_a.intersects(box_b):
		return {}
	var a_vs_b := _hits(a, mesh_b, box_b, skip_pins)
	var b_vs_a := _hits(b, mesh_a, box_a, skip_pins)
	if int(a_vs_b["count"]) + int(b_vs_a["count"]) > 0:
		return { "a": a_vs_b, "b": b_vs_a }
	return {}


func _frame_clear(faces: PackedVector3Array) -> float:
	# Minimum distance between the axis-aligned box of each moving triangle
	# and the axis-aligned envelope of the rail. A lower bound, not a witness.
	var gap: float = 99.0
	for i in range(0, faces.size(), 3):
		var box := AABB(faces[i], Vector3.ZERO).expand(faces[i + 1]).expand(faces[i + 2])
		var offset: Vector3 = (arm_bounds.position - box.end).max(box.position - arm_bounds.end)
		gap = minf(gap, offset.max(Vector3.ZERO).length())
	return gap


func _tip_gap(fingers: PackedVector3Array, ribbon: PackedVector3Array) -> float:
	var closest: float = 99.0
	var end_a := ribbon[28 * 18 + 14]
	var end_b := ribbon[32 * 18 + 14]
	for tri in lower:
		for k in 3:
			var q := Geometry3D.get_closest_points_between_segments(
					fingers[tri + k] * 1000.0,
					fingers[tri + (k + 1) % 3] * 1000.0,
					end_a * 1000.0,
					end_b * 1000.0
			)
			closest = minf(closest, q[0].distance_to(q[1]) * 0.001)
	return closest


func _sleeve_border() -> float:
	var points: PackedVector3Array = glove.get("points")
	var min_x: float = 99.0
	for i in ring:
		var q := camera.unproject_position(glove.to_global(points[i]))
		min_x = minf(min_x, q.x / float(camera.get_viewport().size.x))
	return min_x


func _foot() -> Dictionary:
	var pad: Array = seat.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = pad[Mesh.ARRAY_VERTEX]
	var center: Vector3 = points[vertex_index]
	var hit := satchel.intersect_segment(
			mm * bag.to_local(center - Vector3.UP * 0.05),
			mm * bag.to_local(center + Vector3.UP * 0.50)
	)
	if hit.is_empty():
		return { "top": center.y, "gap": null }
	var contact: Vector3 = bag.to_global(Vector3(hit["position"]) * 0.001)
	return { "top": center.y, "gap": contact.y - center.y }


func measure() -> Dictionary:
	var fingers := glove.transform * _faces(glove)
	var ribbon := _faces(strap)
	var hand_mesh := TriangleMesh.new()
	var tape_mesh := TriangleMesh.new()
	hand_mesh.create_from_faces(mm * fingers)
	tape_mesh.create_from_faces(mm * ribbon)
	var hand := _bounds(fingers)
	var tape := _bounds(ribbon)
	var shoulder := bag.transform * ribbon
	var cloth := bag.transform * fingers
	var body := bag.transform * bag_faces
	var hits := {}
	hits["glove_strap"] = _pair(fingers, hand_mesh, hand, ribbon, tape_mesh, tape)
	hits["glove_bag"] = _pair(fingers, hand_mesh, hand, bag_faces, satchel, pocket)
	hits["strap_bag"] = _pair(ribbon, tape_mesh, tape, bag_faces, satchel, pocket, true)
	var frame_local := bag.transform.affine_inverse() * frame_faces
	var frame_mesh := TriangleMesh.new()
	frame_mesh.create_from_faces(mm * frame_local)
	var box := _bounds(frame_local)
	hits["arm_bag"] = _pair(frame_local, frame_mesh, box, bag_faces, satchel, pocket)
	hits["arm_glove"] = _pair(frame_local, frame_mesh, box, fingers, hand_mesh, hand)
	hits["arm_strap"] = _pair(frame_local, frame_mesh, box, ribbon, tape_mesh, tape)
	for label: String in hits.keys():
		if hits[label].is_empty():
			hits.erase(label)
	var pad := _foot()
	var min_y: float = minf(_bounds(shoulder).position.y, _bounds(cloth).position.y)
	return {
		"surface_hits": hits,
		"rail_gap": [_frame_clear(body), _frame_clear(cloth), _frame_clear(shoulder)],
		"tips": _tip_gap(fingers, ribbon),
		"pad": pad,
		"hand_low": _bounds(cloth).position.y,
		"strap_low": _bounds(shoulder).position.y,
		"seat_envelope": min_y - maxf(0.4665, pad["top"]),
		"border": _sleeve_border(),
		"pin_gap": [
			(0.5 * (ribbon[0] + ribbon[14])).distance_to(LEFT),
			(0.5 * (ribbon[1120] + ribbon[1129])).distance_to(RIGHT),
		],
	}
