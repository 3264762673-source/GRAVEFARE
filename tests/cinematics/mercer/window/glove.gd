extends MeshInstance3D
## Reach.res, reskinned in place on a private mesh. Index spans come from the
## original four conduits and their separate hemmed ends. UV2.y=14 throughout.
const DIGITS := 846
const SPAN := 666
const THUMB := 3510
const CUFF := 4386
const CHANNEL := 0.016
const WRIST := Vector3(0.087, 0.011, 0.020)
const AXIS := Vector3(1, 0.14, 0.52)
var source: Array
var output := ArrayMesh.new()
var points := PackedVector3Array()
var normals := PackedVector3Array()
var vertices := PackedVector3Array()
var directions := PackedVector3Array()
var indices := PackedInt32Array()
var tags := PackedInt32Array()
var rings := PackedInt32Array()
var tip := Vector3.ZERO
var curl: float = 0.0
var folded: float = 0.0


func _ready() -> void:
	source = mesh.surface_get_arrays(0)
	vertices = source[Mesh.ARRAY_VERTEX]
	directions = source[Mesh.ARRAY_NORMAL]
	indices = source[Mesh.ARRAY_INDEX]
	points = vertices.duplicate()
	normals = directions.duplicate()
	tags.resize(points.size())
	tags.fill(-1)
	rings.resize(points.size())
	for slot in range(714, DIGITS):
		tags[indices[slot]] = 6
	for finger in 4:
		var channel: int = DIGITS + SPAN * finger
		for band in 11:
			for k in 54:
				var vi: int = indices[channel + band * 54 + k]
				var side: int = 1 if k % 6 in [1, 4, 5] else 0
				rings[vi] = band + side
		for k in range(594, SPAN):
			rings[indices[channel + k]] = 11
	for slot in range(DIGITS, THUMB):
		tags[indices[slot]] = floori(float(slot - DIGITS) / SPAN)
	for slot in range(THUMB, CUFF):
		tags[indices[slot]] = 4
	for slot in range(CUFF, indices.size()):
		tags[indices[slot]] = 5
	mesh = output


func _digit(vi: int, digit: int, close: float) -> void:
	var p := vertices[vi]
	var y := 0.037 - 0.005 * float((digit - 2) * (digit - 2))
	var distal := Vector3(0, -0.007, 0.025)
	var proximal := Vector3(0, y, 0.024)
	var open := 1.0 - close
	var little: float = 1.0 if digit == 0 else 0.0
	var back := smoothstep(0.0, 3.0, float(rings[vi]))
	var front := smoothstep(7.0, 10.0, float(rings[vi]))
	var middle := Basis(Vector3.RIGHT, (-0.30 - 0.88 * open - 0.50 * little) * back)
	var end := Basis(Vector3.RIGHT, (-0.04 - 0.54 * open) * front)
	var q := end * (p - distal) + distal
	q = middle * (q - proximal) + proximal
	q.y += 0.016 * little * smoothstep(0.0, 2.0, float(rings[vi]))
	q.x += open * 0.12 * float(digit - 2) * maxf(0.0, q.z)
	points[vi] = q
	normals[vi] = middle * end * directions[vi]


func _thumb(vi: int, close: float) -> void:
	var pivot := Vector3(0.043, 0.017, -0.018)
	var p := vertices[vi]
	var weight := smoothstep(-0.019, 0.020, p.z)
	var hinge := Basis(Vector3.RIGHT, weight * (-0.17 - 0.56 * (1.0 - close)))
	hinge = Basis(Vector3.UP, weight * (0.12 + 0.26 * (1.0 - close))) * hinge
	points[vi] = hinge * (p - pivot) + pivot + Vector3.UP * 0.020
	normals[vi] = hinge * directions[vi]


func _sleeve(vi: int, advance: float, bend: float) -> void:
	var p := vertices[vi] - WRIST
	var distance := p.dot(AXIS) / AXIS.length_squared()
	var weight := smoothstep(-0.006, 0.114, distance)
	var crease := sin(95.0 * distance + advance) * 0.040 * weight
	var core := distance * AXIS
	var material := core + (p - core) * (1.0 + crease)
	var rotation := Basis(Vector3.BACK, bend * weight) * Basis(Vector3.UP, -0.19 * weight)
	points[vi] = WRIST + rotation * material + Vector3.UP * 0.029
	normals[vi] = rotation * directions[vi]


func _support() -> Vector3:
	# Intersect the *terminal* imported fingertip triangles with the cloth
	# plane. The highest supporting edge fixes the underside of the fold.
	var result := Vector3(0, -1, CHANNEL)
	for finger in range(1, 4):
		var base: int = DIGITS + SPAN * finger
		for j in range(base + 540, base + SPAN, 3):
			for edge in 3:
				var a := points[indices[j + edge]]
				var b := points[indices[j + (edge + 1) % 3]]
				if (a.z - CHANNEL) * (b.z - CHANNEL) > 0.0 or is_zero_approx(a.z - b.z):
					continue
				var hit := a.lerp(b, (CHANNEL - a.z) / (b.z - a.z))
				if hit.y > result.y:
					result = hit
	return result


func pose(time_s: float, anchor: Vector3, lip: float, lag: float) -> void:
	var approach := smoothstep(0.20, 0.963, time_s)
	curl = 0.975 * smoothstep(0.765, 1.13, time_s) + 0.025 * smoothstep(1.13, 1.30, time_s)
	folded = 0.34 + 0.28 * approach - 0.23 * smoothstep(1.21, 1.82, time_s) + lag
	for vi in vertices.size():
		var tag := tags[vi]
		if tag == 6:
			var point := vertices[vi]
			var run := smoothstep(0.014, 0.094, point.x)
			var axis := lerpf(0.016, 0.012, run)
			point.y = axis + lerpf(0.012, 0.028, run) + (point.y - axis) * lerpf(0.56, 0.93, run)
			point.z -= (point.z + 0.011) * 0.23 * (1.0 - run)
			points[vi] = point
		elif tag == 5:
			_sleeve(vi, time_s * 7.4 + lag * 4.0, folded)
		elif tag == 4:
			_thumb(vi, smoothstep(0.81, 1.30, time_s))
		elif tag >= 0:
			var release := smoothstep(0.65, 0.972, curl)
			var delay := 0.028 * absf(float(tag) - 2.0) * (1.0 - release)
			_digit(vi, tag, maxf(curl - delay, 0.0))
	tip = _support()
	var finger_y := lerpf(-0.016, maxf(tip.y, -0.022), smoothstep(0.965, 0.975, curl))
	# Three micrometres of clearance between the measured fingertip plane and
	# the woven lip avoid z-fighting between two simultaneously loaded fingers.
	var thread := (
			0.00165
			* smoothstep(1.081, 1.104, time_s)
			* (1.0 - smoothstep(1.109, 1.13, time_s))
	)
	var palm := Vector3(0.0, finger_y + lip + thread + 0.000003, CHANNEL)
	var hover := Vector3(0.728, 0.327, 0.413) * (1.0 - approach)
	hover += Vector3(-0.098, 0.123, 0.073) * sin(PI * approach)
	hover += Vector3.UP * 0.052 * (1.0 - smoothstep(0.89, 1.122, time_s))
	var wrist := (
			Basis(Vector3.BACK, (1.0 - approach) * 0.20)
			* Basis(Vector3.UP, -0.19 * (1.0 - approach))
	)
	transform = Transform3D(wrist, anchor + hover - wrist * palm)
	source[Mesh.ARRAY_VERTEX] = points
	source[Mesh.ARRAY_NORMAL] = normals
	output.clear_surfaces()
	output.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, source)
