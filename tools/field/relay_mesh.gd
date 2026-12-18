extends SceneTree
## Bake the hand lantern as a single opaque surface. Millimetres used in the loft
## are model coordinates, converted once at export. The suit shader reads paint
## and roughness from vertex colours.

const OUTPUT := "res://assets/models/Spanwatch/RelayLight.res"
const SEAL := Color(0.062, 0.070, 0.10, 0.82)
const BODY := Color(0.103, 0.34, 0.36, 0.52)
const COLD := Color(0.23, 0.225, 0.31, 0.51)
const TRIM := Color(0.56, 0.49, 0.345, 0.36)
const STEEL := Color(0.65, 0.68, 0.67, 0.31)
const IVORY := Color(0.92, 0.86, 0.73, 0.45)
const LIGHT := Color(1.0, 0.70, 0.27, 0.0)
const HOT := Color(1.0, 0.93, 0.69, 0.0)
const SKY := Color(0.48, 0.88, 0.96, 0.0)

var tool := SurfaceTool.new()
var triangles: int = 0


func _initialize() -> void:
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	# The lens is laminated onto the inside of a recessed, ribbed cage.
	_band(-75, 74, 27.0, 27.0, SEAL)
	_band(-43, 18, 28.4, 28.4, BODY)
	_band(-42, -39, 29, 29, IVORY)
	_band(-39, -36, 29.3, 29.3, COLD)
	_band(18, 49, 27.4, 27.4, LIGHT)
	_band(26, 39, 27.8, 27.8, HOT)
	for i: int in 12:
		var index: float = float(i) * TAU / 12.0
		_panel(index, 31, 28, 5.5, 39, 4.6, COLD)
		_panel(index, 32, 30.4, 3.4, 31, 2.0, STEEL if i % 3 == 0 else BODY)
		_panel(index, -18, 27.9, 8.3, 30, 2.6, COLD)
		_panel(index, -18, 29.3, 5.8, 26, 2.9, BODY)
		_panel(index, -10, 31, 4.8, 3.6, 0.9, IVORY if i % 3 == 0 else SEAL)
	for z: int in [-66, -60, -54, -48, 12, 50, 60]:
		_bezel(z, 30.6, 3.9, TRIM if z in [-54, 12, 50] else STEEL)
	for z: int in [-64, -45, 7, 56, 64]:
		_band(z, z + 2.0, 28.7, 28.7, SKY if z == 7 else COLD)
	for sign_z: float in [-1.0, 1.0]:
		_bezel(sign_z * 69, 32, 6.0, BODY)
		_band(sign_z * 72, sign_z * 76, 31.4, 27, STEEL)
		_band(sign_z * 76, sign_z * 76, 27, 22, COLD)
		_band(sign_z * 77, sign_z * 77, 22.2, 18.5, LIGHT)
		_band(sign_z * 75, sign_z * 77, 22.2, 22.2, SEAL)
		_band(sign_z * 77, sign_z * 79, 18.5, 16.0, TRIM)
		_band(sign_z * 79, sign_z * 79, 16, 0, BODY)
		for i: int in 8:
			var theta: float = float(i) * PI / 4.0
			_panel(theta, sign_z * 68, 31.2, 11.4, 10.0, 4.2, COLD)
			_panel(theta, sign_z * 68, 33.0, 4.4, 4.4, 2.6, STEEL)
		# Spanwatch lamp between two unequal bridge spans, inlaid on each cap.
		_panel(0, sign_z * 79, -7.3, 3, 1.7, 9.2, IVORY)
		_panel(0, sign_z * 79, 8.7, 3, 1.7, 5.4, IVORY)
		_panel(0, sign_z * 79.5, 0.8, 8.7, 1.2, 2.4, TRIM)
		_panel(0, sign_z * 80, 0.8, 5.7, 1.0, 4.3, HOT)
	tool.index()
	var mesh: ArrayMesh = tool.commit()
	if triangles < 2000 or mesh.get_surface_count() != 1:
		push_error("Missing lantern triangles")
		quit(1)
		return
	var error: Error = ResourceSaver.save(mesh, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	print(
			"RELAY_MESH_RESULT tris=%s vertices=%s error=%s"
			% [triangles, mesh.surface_get_array_len(0), error]
	)
	quit(error)


func _bezel(z: float, radius: float, width: float, color: Color) -> void:
	var edge: float = width * 0.5
	_band(z - edge - 1.1, z - edge, 27, radius, STEEL)
	_band(z - edge, z + edge, radius, radius, color)
	_band(z + edge, z + edge + 1.1, radius, 27, SEAL)


func _band(a: float, b: float, ra: float, rb: float, color: Color) -> void:
	for i: int in 24:
		var v: Vector3 = Vector3.RIGHT.rotated(Vector3.BACK, TAU * i / 24.0)
		var u: Vector3 = v.rotated(Vector3.BACK, TAU / 24.0)
		var pa: Vector3 = Vector3.BACK * a
		var pb: Vector3 = Vector3.BACK * b
		var hint: Vector3 = (v + u) * absf(a - b) + Vector3.BACK * signf(a + b) * (ra - rb)
		if absf(a - b) > 0.001:
			hint = (v + u) * 0.5 + Vector3.BACK * (ra - rb) / (b - a)
		_quad(pa + v * ra, pa + u * ra, pb + u * rb, pb + v * rb, hint, color)


func _panel(
		angle: float,
		z: float,
		radius: float,
		w: float,
		h: float,
		d: float,
		paint: Color
) -> void:
	var x: Vector3 = Vector3.RIGHT.rotated(Vector3.BACK, angle)
	var y: Vector3 = Vector3.UP.rotated(Vector3.BACK, angle)
	var z_axis: Vector3 = Vector3.BACK
	var center: Vector3 = x * radius + z_axis * z
	var axes: Array[Vector3] = [x * (d * 0.5), y * (w * 0.5), z_axis * (h * 0.5)]
	for k: int in 3:
		for sense: float in [-1.0, 1.0]:
			var p: Vector3 = center + axes[k] * sense
			var u: Vector3 = axes[(k + 1) % 3]
			var v: Vector3 = axes[(k + 2) % 3]
			_quad(p - u - v, p + u - v, p + u + v, p - u + v, axes[k] * sense, paint)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, hint: Vector3, paint: Color) -> void:
	var normal: Vector3 = (b - a).cross(c - a).normalized()
	var reverse: bool = normal.dot(hint) > 0.0
	if not reverse:
		normal = -normal
	var vertices: Array[Vector3] = []
	vertices.assign([a, c, b, a, d, c] if reverse else [a, b, c, a, c, d])
	for i: int in 3 if c.is_equal_approx(d) else 6:
		var v: Vector3 = vertices[i]
		tool.set_normal(normal)
		tool.set_color(paint)
		tool.set_uv(Vector2(v.x * 0.12, (v.z + v.y * 0.2) * 0.1))
		tool.add_vertex(v * 0.001)
		triangles += int(i % 3 == 2)
