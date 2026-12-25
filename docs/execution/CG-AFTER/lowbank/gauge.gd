extends RefCounted
## Surface measurements on actual skinned vertices. IDs follow the March
## contact check. Distances in SI units, screen registration in gate pixels.

const Actor = preload("res://docs/execution/CG-AFTER/lowbank/actor.gd")
const FRONT := [1041, 1482, 2156, 2856, 3469, 4468]
const BACK := [951, 2431, 2732, 3745, 4468, 1772]

var gun_faces: PackedVector3Array
var bell_faces: PackedVector3Array
var radius: float
var hand_file: FileAccess
var near: Array[PackedVector3Array] = []
var start: Array[Vector3] = []
var use_scale: float
var clapper: MeshInstance3D
var sight: Camera3D
var current: Array[float] = []
var clapper_gap: float
var body: MeshInstance3D


func configure(directory: String, viewer: Camera3D, hero: Actor, swing: Node3D) -> void:
	sight = viewer
	clapper = swing.get_node("ClapperBall")
	body = swing.get_node("BellBody")
	bell_faces = body.transform * body.mesh.get_faces()
	radius = clapper.mesh.radius * clapper.basis.get_scale().x
	var model: MeshInstance3D = (
			hero
			.gun
			.get_node("Model")
			.find_children("*", "MeshInstance3D", true, false)[0]
	)
	var into := hero.gun.global_transform.affine_inverse() * model.global_transform
	gun_faces = into * model.mesh.get_faces()
	print("SURVEY gun ", gun_faces.size() / 3, " bell ", bell_faces.size() / 3, " ball ", radius)
	hand_file = FileAccess.open(directory.path_join("surfaces.csv"), FileAccess.WRITE)
	hand_file.store_line("n,part,vertex,gun_x,gun_y,gun_z,drift,distance,px,py")


# Narrow phase follows the project's cg_march_check.gd triangle projection.
func _nearest(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var n: Vector3 = (b - a).cross(c - a)
	if (
			n.length_squared() > 1e-20
			and (b - a).cross(p - a).dot(n) >= 0.0
			and (c - b).cross(p - b).dot(n) >= 0.0
			and (a - c).cross(p - c).dot(n) >= 0.0
	):
		return p - n * (p - a).dot(n) / n.length_squared()
	var q: Vector3 = Geometry3D.get_closest_point_to_segment(p, a, b)
	var r: Vector3 = Geometry3D.get_closest_point_to_segment(p, b, c)
	var s: Vector3 = Geometry3D.get_closest_point_to_segment(p, c, a)
	if r.distance_squared_to(p) < q.distance_squared_to(p):
		q = r
	return s if s.distance_squared_to(p) < q.distance_squared_to(p) else q


func _surface(p: Vector3, faces: PackedVector3Array) -> float:
	var d := INF
	for i: int in range(0, faces.size(), 3):
		var a: Vector3 = faces[i]
		var b: Vector3 = faces[i + 1]
		var c: Vector3 = faces[i + 2]
		if p.z + d < minf(a.z, minf(b.z, c.z)) or p.z - d > maxf(a.z, maxf(b.z, c.z)):
			continue
		var q := _nearest(p, a, b, c)
		d = minf(d, p.distance_to(q))
	return d


func _within(p: Vector3, reach: float) -> PackedVector3Array:
	var candidates := PackedVector3Array()
	for i: int in range(0, gun_faces.size(), 3):
		var a := gun_faces[i]
		var b := gun_faces[i + 1]
		var c := gun_faces[i + 2]
		if p.z + reach < minf(a.z, minf(b.z, c.z)) or p.z - reach > maxf(a.z, maxf(b.z, c.z)):
			continue
		if _nearest(p, a, b, c).distance_to(p) < reach:
			candidates.append(a)
			candidates.append(b)
			candidates.append(c)
	return candidates


func _contact(hero: Actor, n: int, p: Vector3, part: String, index: int) -> void:
	var i := current.size()
	if i >= start.size():
		start.append(p)
		near.append(_within(p, 0.102))
	var drift := p.distance_to(start[i])
	var gap := _surface(p, near[i])
	# A pruned triangle cannot be closer by the triangle inequality.
	if drift + gap >= 0.102:
		gap = _surface(p, gun_faces)
	gap *= use_scale
	current.append(gap)
	var pixel := sight.unproject_position(hero.gun.to_global(p))
	hand_file.store_line(
			"%d,%s,%d,%.8f,%.8f,%.8f,%.8f,%.8f,%.4f,%.4f"
			% [n, part, index, p.x, p.y, p.z, drift * use_scale, gap, pixel.x, pixel.y]
	)


func record(hero: Actor, n: int) -> PackedFloat64Array:
	use_scale = hero.gun.global_basis.get_scale().abs().x
	current.clear()
	hero.grip_probe.evaluate(hero.gun)
	hero.pointer.evaluate(hero.gun)
	for id: int in FRONT:
		_contact(hero, n, hero.grip_probe.at(id), "support", id)
	for id: int in BACK:
		_contact(hero, n, hero.pointer.at(id), "grip", id)
	_contact(hero, n, hero.stock, "stock", hero.Hands.SHOULDER_SEAM)
	clapper_gap = _surface(clapper.position, bell_faces) - radius
	var pixel := sight.unproject_position(clapper.global_position)
	var hips := hero.joint(&"Hips")
	var across := hero.joint(&"RightArm") - hero.joint(&"LeftArm")
	var id := hero.rig.find_bone(&"Head")
	var forward := (
			hero.rig.global_basis
			* hero.rig.get_bone_global_pose(id).basis
			* hero.rig.get_bone_global_rest(id).basis.inverse()
			* Vector3.BACK
	)
	var face := rad_to_deg(atan2(-forward.x, -forward.z))
	var yaw := rad_to_deg(atan2(-across.z, across.x))
	return PackedFloat64Array([clapper_gap, pixel.x, pixel.y, hips.x, hips.y, hips.z, face, yaw])


func finish() -> void:
	hand_file.close()
