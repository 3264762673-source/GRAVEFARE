extends RefCounted
## Compare the transformed sphere to every casting face, in the common
## Swing space. This cancels the parent's non-uniform vertical scale.

var _shell: MeshInstance3D
var _ball: MeshInstance3D
var _rod: MeshInstance3D
var _triangles: PackedVector3Array
var _pivot: Vector3
var _radius: float


func bind(bell: Node3D) -> void:
	_shell = bell.get_node("Swing/BellBody")
	_ball = bell.get_node("Swing/ClapperBall")
	_rod = bell.get_node("Swing/ClapperRod")
	_triangles = _shell.mesh.get_faces()
	_pivot = _pin()
	_radius = (_ball.mesh as SphereMesh).radius * _ball.scale.x


func _pin() -> Vector3:
	return _rod.transform * (Vector3.UP * ((_rod.mesh as BoxMesh).size.y * 0.5))


func angle() -> float:
	return rad_to_deg(_rod.rotation.x)


func pin_error() -> float:
	return _pin().distance_to(_pivot)


func gap() -> float:
	var p: Vector3 = _shell.transform.affine_inverse() * _ball.position
	var best := INF
	for i: int in range(0, _triangles.size(), 3):
		var a: Vector3 = _triangles[i]
		var b: Vector3 = _triangles[i + 1]
		var c: Vector3 = _triangles[i + 2]
		if (a - b).cross(a - c).length_squared() < 1.0e-12:
			continue
		var foot: Vector3 = Plane(a, b, c).project(p)
		var uvw: Vector3 = Geometry3D.get_triangle_barycentric_coords(foot, a, b, c)
		if uvw.x >= 0.0 and uvw.y >= 0.0 and uvw.z >= 0.0:
			best = minf(best, foot.distance_squared_to(p))
		else:
			(
					best
			) = minf(best, Geometry3D.get_closest_point_to_segment(p, a, b).distance_squared_to(p))
			(
					best
			) = minf(best, Geometry3D.get_closest_point_to_segment(p, b, c).distance_squared_to(p))
			(
					best
			) = minf(best, Geometry3D.get_closest_point_to_segment(p, c, a).distance_squared_to(p))
	return sqrt(best) - _radius
