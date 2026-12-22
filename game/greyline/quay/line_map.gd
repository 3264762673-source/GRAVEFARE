extends Control
## One lamp travels the engraved route. Each of the 47 fares leaves a short cut
## in the left edge, matching the paper ticket on the loading screen.

const PASSENGERS: int = 47

@export var brass: Color = Color("d9a55f")
@export var rail: Color = Color("926c3c")
@export var lamp: Texture2D
@export var travel_seconds: float = 0.14

@onready var _list: VBoxContainer = $"../List"
var _stops: Array[Button] = []
var _selected: Button
var _slide: Tween
var _lamp_y: float = 0.0


func _ready() -> void:
	_list.sort_children.connect(_align)
	visibility_changed.connect(_align)
	resized.connect(_align)
	for cell: Node in _list.get_children():
		var row: Button = cell.get_child(0) as Button
		_stops.append(row)
		row.focus_entered.connect(_move.bind(row))
		row.focus_exited.connect(queue_redraw)


func _position(row: Button) -> Vector2:
	var side: float = row.size.x + 30.0 if is_layout_rtl() else -30.0
	var local: Transform2D = get_global_transform().affine_inverse() * row.get_global_transform()
	return local * Vector2(side, row.size.y * 0.5)


func _align() -> void:
	if _slide != null:
		_slide.kill()
	if is_instance_valid(_selected):
		_lamp_y = _position(_selected).y
	queue_redraw()


func _move(row: Button) -> void:
	var destination: float = _position(row).y
	if _slide != null:
		_slide.kill()
	if _selected == null or travel_seconds <= 0.0:
		_travel(destination)
	else:
		_slide = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_slide.tween_method(_travel, _lamp_y, destination, travel_seconds)
	_selected = row


func _travel(at: float) -> void:
	_lamp_y = at
	queue_redraw()


func _draw() -> void:
	if not is_node_ready():
		return
	var stops: PackedVector2Array = []
	var active: bool = false
	for row: Button in _stops:
		if row.is_visible_in_tree():
			stops.append(_position(row))
			active = active or row.has_focus()
	if stops.size() < 2:
		return
	var start: Vector2 = stops[0]
	var end: Vector2 = stops[-1]
	var outwards: Vector2 = Vector2.RIGHT if is_layout_rtl() else Vector2.LEFT
	draw_line(start, end, rail, 1.6, true)
	for i: int in PASSENGERS:
		var p: Vector2 = start.lerp(end, (i + 0.5) / PASSENGERS)
		var reach: float = 13.0 if i % 5 == 3 else 8.0
		draw_line(p + outwards * 4.0, p + outwards * reach, Color(rail, 0.69), 1.2, true)
	for stop: Vector2 in stops:
		_socket(stop, 8.0, rail)
		draw_circle(stop, 2.6, brass, true, -1, true)
	if active:
		var here: Vector2 = Vector2(start.x, _lamp_y)
		# Warm backlight around the moving station lamp.
		for radius in [29.0, 23.0, 17.0]:
			draw_circle(here, radius, Color("ffae3615"), true, -1, true)
		_socket(here, 20.0, brass)
		draw_line(here - outwards * 19.0, here - outwards * 39.0, brass, 2.0, true)
		if lamp != null:
			draw_texture_rect(lamp, Rect2(here - Vector2(11, 11), Vector2(22, 22)), false)


func _socket(center: Vector2, radius: float, rim: Color) -> void:
	var points: PackedVector2Array = []
	for direction: Vector2 in [Vector2.LEFT, Vector2.UP, Vector2.RIGHT, Vector2.DOWN]:
		points.append(center + direction * radius)
	draw_colored_polygon(points, Color("100d0c"))
	points.append(points[0])
	draw_polyline(points, rim, 2.0, true)
