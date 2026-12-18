extends SceneTree
## Regenerate the curved lock casting used by alloy_study.tscn.
## The broad bend, rolled bevels, steps and seams are geometry. Vertex colour
## holds edge, rubbed area, oxidation and local visibility as linear data.

const OUT: String = "res://tests/seven/alloy_cast.res"
const PAINT: int = 0
const STEEL: int = 1
const COPPER: int = 2
const SEAL: int = 3
const BEND: float = 0.101
const LIP_MASK: Array[float] = [0.0, 0.21, 0.81, 1.0, 0.49]

var _surface: SurfaceTool = SurfaceTool.new()
var _part: int
var _origin: Vector2
var _span: Vector2
var _lift: float
var _radius: float
var _lip: float
var _normal: PackedVector2Array
var _corners: PackedVector2Array


func _initialize() -> void:
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_build()
	_surface.index()
	var mesh: ArrayMesh = _surface.commit()
	mesh.resource_name = "Gallery lock casting"
	var arrays: Array = mesh.surface_get_arrays(0)
	var triangles: int = arrays[Mesh.ARRAY_INDEX].size() / 3
	var error: Error = ResourceSaver.save(mesh, OUT, ResourceSaver.FLAG_COMPRESS)
	var good: bool = error == OK and triangles >= 500 and triangles <= 9000
	print("ALLOY_BUILD_RESULT checks=2 failures=", 0 if good else 1, " triangles=", triangles)
	quit(0 if good else 1)


func _build() -> void:
	_panel(PAINT, Vector2.ZERO, Vector2(2.72, 1.52), 0.12, 0.195, 0.061)
	_panel(SEAL, Vector2(0, 0.025), Vector2(2.49, 1.3), 0.147, 0.14, 0.013)
	_panel(PAINT, Vector2(-0.54, 0.03), Vector2(1.34, 1.225), 0.218, 0.137, 0.052)
	_panel(PAINT, Vector2(0.692, 0.03), Vector2(1.027, 1.225), 0.204, 0.128, 0.04)
	# A recessed rubber bellows and a rolled steel latch on the right.
	_panel(SEAL, Vector2(0.682, 0.078), Vector2(0.73, 0.77), 0.227, 0.12, 0.02)
	for i in 6:
		var y: float = 0.338 - 0.101 * i
		_panel(SEAL, Vector2(0.693, y), Vector2(0.59, 0.078), 0.269, 0.037, 0.034, 2)
	_panel(STEEL, Vector2(0.697, -0.42), Vector2(0.71, 0.127), 0.261, 0.058, 0.034)
	# The double return at the top of the hook catches the copper highlight.
	_panel(COPPER, Vector2(-0.546, 0.229), Vector2(0.74, 0.114), 0.269, 0.052, 0.025)
	_panel(COPPER, Vector2(-0.493, 0.044), Vector2(0.138, 0.392), 0.292, 0.047, 0.023)
	_panel(COPPER, Vector2(-0.365, -0.187), Vector2(0.397, 0.136), 0.283, 0.061, 0.027)
	_panel(COPPER, Vector2(-0.814, -0.063), Vector2(0.078, 0.237), 0.266, 0.036, 0.015)
	for x: float in [-1.048, -0.031, 0.316, 1.077]:
		for y: float in [-0.433, 0.492]:
			var pin := Vector2(x, y)
			_panel(STEEL, pin, Vector2(0.106, 0.106), 0.259, 0.050, 0.016, 2)
			_panel(SEAL, pin, Vector2(0.041, 0.041), 0.263, 0.019, 0.003, 1)


func _panel(
		kind: int,
		origin: Vector2,
		extent: Vector2,
		height: float,
		radius: float,
		bevel: float,
		rounds: int = 4
) -> void:
	_part = kind
	_origin = origin
	_span = extent * 0.5
	_lift = height
	_radius = radius
	_lip = bevel
	_normal.clear()
	_corners.clear()
	var corners: Vector2 = _span - Vector2.ONE * radius
	for quadrant in 4:
		var start: float = quadrant * PI * 0.5
		var sign_xy: Vector2 = Vector2.from_angle(start + PI * 0.25).sign()
		for i in rounds + 1:
			var angle: float = start + PI * 0.5 * float(i) / float(rounds)
			_normal.append(Vector2.from_angle(angle))
			_corners.append(corners * sign_xy)
		# Split the long straight runs so highlights follow the casting.
		var tangent: Vector2 = Vector2.from_angle(start + PI * 0.5)
		var run: float = corners.x if quadrant % 2 == 0 else corners.y
		var divisions: int = maxi(1, ceili(run * 9.0))
		for i in range(1, divisions):
			_normal.append(tangent)
			_corners.append(
					corners * sign_xy + tangent.orthogonal() * (-2.0 * run * i / divisions)
			)
	# The first ring is a vertical skirt. The next four form a quarter circle.
	var count: int = _normal.size()
	var back: float = maxf(0.0, _lift - _lip - 0.064)
	for i in count:
		var j: int = (i + 1) % count
		for ring in range(-1, 3):
			_strip(i, j, ring, back)
		if back == 0.0:
			_point(i, -2, back)
			_point(j, -2, back)
			_point(i, -2, back, 0.0)
		for slice in 5 if extent.x > 0.9 else 1:
			var step: float = 0.2 if extent.x > 0.9 else 1.0
			var near: float = 1.0 - step * slice
			var far: float = maxf(0.0, near - step)
			# Front faces wind clockwise in Godot.
			_point(i, 3, back, near)
			_point(j, 3, back, far)
			_point(j, 3, back, near)
			if far > 0.001:
				_point(i, 3, back, near)
				_point(i, 3, back, far)
				_point(j, 3, back, far)


func _strip(i: int, j: int, ring: int, back: float) -> void:
	_point(i, ring, back)
	_point(j, ring + 1, back)
	_point(j, ring, back)
	_point(i, ring, back)
	_point(i, ring + 1, back)
	_point(j, ring + 1, back)


func _point(index: int, ring: int, back: float, radius_scale: float = 1.0) -> void:
	var angle: float = maxi(0, ring) * PI / 6.0
	var rim: float = _radius - _lip * (1.0 - cos(angle))
	var xy: Vector2 = _origin + (_corners[index] + _normal[index] * rim) * radius_scale
	var z: float = back if ring < 0 else _lift - _lip * (1.0 - sin(angle))
	var n: Vector2 = _normal[index] * cos(angle)
	var normal := Vector3(n.x + 2.0 * BEND * xy.x * sin(angle), n.y, sin(angle))
	if ring == -2:
		normal = Vector3(-2.0 * BEND * xy.x, 0.0, -1.0)
	var edge: float = LIP_MASK[maxi(0, ring + 1)] * radius_scale
	if radius_scale < 0.99:
		edge = 0.0
	# Break the rub along the lip. The broad left plate has a long bare nick,
	# while more isolated marks catch on the tips of the copper hook.
	var rub: float = 0.51 + 0.24 * sin(xy.x * 16.7 + xy.y * 10.8)
	rub += 0.22 * sin(xy.x * 11.5 - xy.y * 28.2)
	if xy.x < -0.56 and xy.y > 0.36:
		rub = 0.94
	var tarnish: float = 0.5 + 0.33 * sin(xy.x * 23.0 + xy.y * 8.3) - 0.23 * edge
	var contact: float = 0.53 if ring < 0 else (0.79 if ring == 0 else 1.0)
	_surface.set_color(Color(edge, clampf(rub, 0.0, 1.0), tarnish, contact))
	_surface.set_uv(xy)
	_surface.set_uv2(Vector2(float(_part), 0.0))
	_surface.set_normal(normal.normalized())
	_surface.add_vertex(Vector3(xy.x, xy.y, z - BEND * xy.x * xy.x))
