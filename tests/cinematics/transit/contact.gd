extends RefCounted
## Lowbank witness marker IDs and closest-triangle test in rifle space.
const FRONT := [1041, 1482, 2156, 2856, 3469, 4468]

var gun_faces: PackedVector3Array
var near: Array[PackedVector3Array] = []
var start: Array[Vector3] = []
var current: Array[float] = []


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
