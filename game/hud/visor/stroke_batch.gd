extends RefCounted
## One indexed, vertex-coloured draw for the strokes of a single instrument.
## CanvasItem retains it until the status or layout changes. There is no
## offscreen target, raster atlas or opaque fill between the lines.

const EDGE := Color("06121e")
const ROW := 6
var _points := PackedVector2Array()
var _colors := PackedColorArray()
var _triangles := PackedInt32Array()
var origin := Vector2.ZERO
var scale := 1.0


func submit(canvas: CanvasItem) -> void:
	if not _triangles.is_empty():
		RenderingServer.canvas_item_add_triangle_array(canvas.get_canvas_item(), _triangles, _points, _colors)


func fill(path: PackedVector2Array, indices: PackedInt32Array, color: Color) -> void:
	var base := _points.size()
	for point: Vector2 in path:
		_points.append(origin + point * scale)
		_colors.append(color)
	for index: int in indices:
		_triangles.append(base + index)


func rail(a: Vector2, b: Vector2, color: Color, width: float) -> void:
	stroke(PackedVector2Array([a, b]), color, width)


func arc(center: Vector2, radius: float, a: float, b: float, color: Color, width: float) -> void:
	var count := maxi(5, ceili(absf(b - a) * sqrt(radius * scale * 0.9)))
	var path := PackedVector2Array()
	path.resize(count + 1)
	for i in count + 1:
		path[i] = center + radius * Vector2.from_angle(lerpf(a, b, float(i) / count))
	stroke(path, color, width)


func stroke(path: PackedVector2Array, color: Color, width: float) -> void:
	# Each point has a solid core, one dark keyline and a transparent
	# fringe on each side. A limited miter keeps acute chevrons compact.
	var shade := Color(EDGE, color.a * 0.72)
	var clear := Color(EDGE, 0.0)
	var tones := PackedColorArray([clear, shade, color, color, shade, clear])
	var half_width := width * scale * 0.5
	var outer := half_width + 1.85
	var rim := half_width + 0.62
	var core := maxf(0.22, half_width - 0.60)
	var closed := path[0].is_equal_approx(path[-1])
	var previous := path[0].direction_to(path[1]).orthogonal()
	if closed:
		previous = path[-2].direction_to(path[0]).orthogonal()
	var base := _points.size()
	var cursor := _triangles.size()
	_triangles.resize(cursor + (path.size() - 1) * (ROW - 1) * 6)
	for i in path.size():
		var point := origin + path[i] * scale
		var normal := previous
		if i + 1 < path.size() or closed:
			var next := path[i + 1] if i + 1 < path.size() else path[1]
			var direction := path[i].direction_to(next).orthogonal()
			normal = (previous + direction) / maxf(0.48, 1.0 + previous.dot(direction))
			previous = direction
		_points.append(point - normal * outer)
		_points.append(point - normal * rim)
		_points.append(point - normal * core)
		_points.append(point + normal * core)
		_points.append(point + normal * rim)
		_points.append(point + normal * outer)
		_colors.append_array(tones)
		if i == 0:
			continue
		for j in ROW - 1:
			var p := base + j
			_triangles[cursor] = p
			_triangles[cursor + 1] = p + 1
			_triangles[cursor + 2] = p + ROW
			_triangles[cursor + 3] = p + 1
			_triangles[cursor + 4] = p + 1 + ROW
			_triangles[cursor + 5] = p + ROW
			cursor += 6
		base += ROW
