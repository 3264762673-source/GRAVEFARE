extends MeshInstance3D
## F09. Preserve the imported 63 strips, two piped sides and both lug attachments.
## Resolve slack independently on either side of the fingers. Length is measured
## along the neutral axis, from this exact mesh, not from projected endpoints.
const ROWS := 64
const CENTER := 30
const FIRST := 28
const LAST := 32
const WIDTH := [-0.016, -0.014, 0.014, 0.016]

var rest := PackedVector3Array()
var terminal_edges := PackedVector3Array()
var neutral := PackedVector3Array()
var arc := PackedFloat32Array()
var indices := PackedInt32Array()
var points := PackedVector3Array()
var normals := PackedVector3Array()
var original: Array
var output := ArrayMesh.new()
var lengths := Vector2.ZERO
var arc_used := Vector2.ZERO
var loaded: float = 0.0
var hook := Vector3.ZERO


func _ready() -> void:
	original = mesh.surface_get_arrays(0)
	indices = original[Mesh.ARRAY_INDEX]
	points = original[Mesh.ARRAY_VERTEX]
	normals = original[Mesh.ARRAY_NORMAL]
	var length: float = 0.0
	for i in ROWS:
		var slot: int = mini(i, ROWS - 2) * 18
		var left: int = slot + (4 if i == ROWS - 1 else 0)
		var right: int = slot + (13 if i == ROWS - 1 else 14)
		var centre := 0.5 * (points[indices[left]] + points[indices[right]])
		if i > 0:
			length += centre.distance_to(rest[-1])
		rest.append(centre)
		terminal_edges.append((points[indices[left]] - centre).normalized())
		arc.append(length)
	neutral = rest.duplicate()
	lengths = Vector2(arc[CENTER], length - arc[CENTER])
	mesh = output


func _chain(left: bool, pull: float, swing: float, slack: float) -> PackedVector3Array:
	var side: float = -1.0 if left else 1.0
	var start: Vector3 = rest[0] if left else rest[-1]
	var end := hook + Vector3.RIGHT * (arc[FIRST if left else LAST] - arc[CENTER])
	# The near shell has a 157 mm deep pocket. The ribbon leaves from
	# its outside lug and rounds that pocket before reaching the hand.
	var high := smoothstep(0.078, 0.421, hook.y)
	var cheek := Vector3(
			side * (0.203 + 0.019 * slack),
			lerpf(0.154, 0.254, high) - slack * 0.044,
			0.106
	)
	var turn := Vector3(
			side * (0.165 + 0.047 * slack),
			lerpf(0.095, 0.318, high) - slack * 0.059,
			0.175 + 0.017 * slack
	)
	var low := Vector3(
			side * 0.115,
			lerpf(0.068, 0.366, high) - slack * 0.048,
			0.202 + 0.041 * slack
	)
	low.y = minf(low.y, hook.y - 0.015)
	low.z += 0.044 * sin(PI * pull) + swing * side
	var lead := end + Vector3(side * 0.026, -0.010 - 0.019 * high, -0.010)
	# When the load transfers from cushion to hand the free length
	# rises over the pocket and closes above the bag mass.
	(
			cheek
	) = cheek.lerp(
			Vector3(side * (0.214 + 0.015 * slack), 0.267 - slack * 0.008, 0.028 + 0.013 * slack),
			loaded
	)
	(
			turn
	) = turn.lerp(
			Vector3(side * (0.187 + 0.023 * slack), 0.339 - 0.005 * slack, 0.046 + 0.018 * slack),
			loaded
	)
	(
			low
	) = low.lerp(
			Vector3(
					side * (0.113 + 0.017 * slack),
					0.427 - 0.012 * slack,
					0.050 + 0.035 * slack + side * swing
			),
			loaded
	)
	lead = lead.lerp(end + Vector3(side * 0.024, -0.047, 0.004), loaded)
	var controls := PackedVector3Array([start, cheek, turn, low, lead, end])
	var path := PackedVector3Array([start])
	for i in controls.size() - 1:
		var a := controls[maxi(i - 1, 0)]
		var b := controls[i]
		var c := controls[i + 1]
		var d := controls[mini(i + 2, controls.size() - 1)]
		for section in range(1, 9):
			path.append(b.cubic_interpolate(c, a, d, float(section) / 8.0))
	return path


func _relax(left: bool, pull: float, swing: float) -> void:
	var available: float = arc[FIRST] if left else arc[-1] - arc[LAST]
	var lo: float = -0.15
	var hi: float = 1.35
	var path := PackedVector3Array()
	var cumulative := PackedFloat32Array()
	var total: float = 0.0
	for iteration in 12:
		var k := (lo + hi) * 0.5
		path = _chain(left, pull, swing, k)
		total = 0.0
		cumulative = PackedFloat32Array([0.0])
		for i in range(1, path.size()):
			total += path[i - 1].distance_to(path[i])
			cumulative.append(total)
		if total < available:
			lo = k
		else:
			hi = k
	var segment: int = 1
	for i in range(1, FIRST if left else ROWS - 1 - LAST):
		var row: int = i if left else ROWS - 1 - i
		var distance: float = (arc[row] if left else arc[-1] - arc[row]) * total / available
		while cumulative[segment] < distance and segment < path.size() - 1:
			segment += 1
		var w := inverse_lerp(cumulative[segment - 1], cumulative[segment], distance)
		neutral[row] = path[segment - 1].lerp(path[segment], w)


func pose(anchor: Vector3, pull: float, curl: float, swing: float, load_phase: float) -> void:
	loaded = load_phase
	hook = anchor
	for row in range(FIRST, LAST + 1):
		neutral[row] = hook + Vector3.RIGHT * (arc[row] - arc[CENTER])
	_relax(true, pull, swing)
	_relax(false, pull, swing)
	arc_used = Vector2.ZERO
	var strip := PackedVector3Array()
	var face := PackedVector3Array()
	for i in ROWS:
		var tangent := (neutral[mini(i + 1, ROWS - 1)] - neutral[maxi(i - 1, 0)]).normalized()
		if i >= FIRST and i <= LAST:
			tangent = Vector3.RIGHT
		var d := absf(arc[i] - arc[CENTER])
		var pinch := (1.0 - smoothstep(0.044, 0.106, d)) * curl
		var edge := Vector3.BACK.cross(tangent).normalized()
		if i == 0 or i == ROWS - 1:
			edge = terminal_edges[i]
		strip.append(edge * (1.0 - 0.59 * pinch))
		face.append(tangent.cross(edge).normalized())
		if i:
			var interval := neutral[i].distance_to(neutral[i - 1])
			if i <= CENTER:
				arc_used.x += interval
			else:
				arc_used.y += interval
	for i in ROWS - 1:
		for band in 3:
			var slot: int = i * 18 + band * 6
			_write(slot, i, band, strip, face)
			_write(slot + 2, i, band + 1, strip, face)
			_write(slot + 4, i + 1, band, strip, face)
			_write(slot + 1, i + 1, band + 1, strip, face)
	original[Mesh.ARRAY_VERTEX] = points
	original[Mesh.ARRAY_NORMAL] = normals
	output.clear_surfaces()
	output.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, original)


func _write(
		slot: int,
		row: int,
		col: int,
		strip: PackedVector3Array,
		face: PackedVector3Array
) -> void:
	var vi: int = indices[slot]
	points[vi] = neutral[row] - WIDTH[col] * strip[row]
	normals[vi] = face[row]
