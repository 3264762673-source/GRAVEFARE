extends Control
## Snapshot of the current mission, taken only when the player opens the map.
## Local forward is up. Nothing runs or moves the hero behind this page.
const INK := Color("06191f")
const DECK := Color("24505c")
const BELOW := Color("122e39")
const Route = preload("res://game/greyline/wayfinding/route_tag.gd")
const PATH := Route.SIGNAL
const CHOICE := Route.OPTION
const FOE := Route.THREAT
const WHITE := Color("fff8dd")
const EDGE := 22.0

var _origin: Vector3
var _yaw: float
var _bounds := Rect2()
var _floor: Array[PackedVector2Array] = []
var _dim: Array[PackedVector2Array] = []
var _trails: Array[PackedVector2Array] = []
var _marks := PackedVector2Array()
var _tones: Array[Color] = []
var _height := PackedFloat32Array()
var _valve_fork := false
var _center := Vector2.ZERO
var _zoom := 1.0
var expanded := false


func _local(at: Vector3) -> Vector2:
	var delta := at - _origin
	return Vector2(delta.x, delta.z).rotated(_yaw)


func locate(level: Node3D, info: Dictionary) -> void:
	_floor.clear()
	_dim.clear()
	_trails.clear()
	_marks.clear()
	_height.clear()
	_tones.clear()
	_bounds = Rect2()
	var mission: Node = level.get_node("Mission")
	var player: Node3D = mission.player
	var lights: Node = level.get_node_or_null("Orders/RouteLights")
	var region: NavigationRegion3D = level.get_node_or_null("Generated/Navigation")
	if player == null or lights == null or region == null or region.navigation_mesh == null:
		queue_redraw()
		return
	_origin = player.global_position
	_yaw = player.global_rotation.y
	_ground(region)
	var map := region.get_navigation_map()
	var ready := map.is_valid() and NavigationServer3D.map_get_iteration_id(map) > 0
	var stops: Array[Node3D] = lights.waypoints(info.id, info.target)
	_valve_fork = info.id == &"d54_m2_valves" and info.target == null
	for i in stops.size():
		var mark := stops[i]
		if not is_instance_valid(mark):
			continue
		var end := _local(mark.global_position)
		var foe := mark.has_method(&"is_alive")
		var side: bool = i > 0 and not lights.equal_routes(info.id, stops)
		_marks.append(end)
		# At the fork the pins sit at the ramps. Show the destination floor,
		# even when both entrances are level with the player.
		var destination: Node3D = mark
		if _valve_fork:
			destination = mission.valves[&"low" if mark.name == &"TunnelSouth" else &"high"]
		_height.append(destination.global_position.y - _origin.y)
		_bounds = _bounds.expand(end)
		_tones.append(FOE if foe else (CHOICE if side else PATH))
		var route := PackedVector2Array()
		# Never draw a line through a closed door or a missing bridge. A
		# disconnected destination keeps its pin beyond the reachable floor.
		if ready and not foe and not lights.holding(info.id, mark) and info.id != &"m5_ride":
			var path := NavigationServer3D.map_get_path(map, _origin, mark.global_position, true)
			if not path.is_empty() and _origin.distance_squared_to(path[0]) < 3.24:
				for p in path:
					var point := _local(p)
					if route.is_empty() or route[-1].distance_squared_to(point) > 0.0025:
						route.append(point)
						_bounds = _bounds.expand(point)
		_trails.append(route)
	queue_redraw()


func _ground(region: NavigationRegion3D) -> void:
	var nav := region.navigation_mesh
	var vertices := nav.get_vertices()
	var world := region.global_transform
	for i in nav.get_polygon_count():
		var shape := PackedVector2Array()
		var height := 0.0
		for index in nav.get_polygon(i):
			var p := world * vertices[index]
			shape.append(_local(p))
			height += p.y - _origin.y
		if shape.size() < 3 or absf((shape[1] - shape[0]).cross(shape[2] - shape[0])) < 0.001:
			continue
		if absf(height / shape.size()) > 2.5:
			_dim.append(shape)
		else:
			_floor.append(shape)


func _point(at: Vector2) -> Vector2:
	return _center + at * _zoom


func _draw() -> void:
	var box := Rect2(Vector2.ZERO, size)
	draw_rect(box, INK)
	# Reserve a column for the expand/collapse control. Fit the *whole*
	# route in both modes, including any bends outside its endpoints.
	var area := box.grow_individual(-EDGE, -EDGE, -58, -EDGE)
	var padding := Vector2(4.0, 4.0) if expanded else Vector2.ONE * 0.5
	var fit := area.size / (_bounds.size + padding).max(Vector2(9.0, 7.0))
	_zoom = maxf(0.01, minf(fit.x, fit.y))
	_center = area.get_center() - _bounds.get_center() * _zoom
	draw_set_transform(_center, 0.0, Vector2.ONE * _zoom)
	for shape in _dim:
		draw_colored_polygon(shape, BELOW)
	for shape in _floor:
		draw_colored_polygon(shape, DECK)
	draw_set_transform(Vector2.ZERO)
	var grid := Color(PATH, 0.085)
	for x in range(0, int(size.x), 32):
		draw_line(Vector2(x, 0), Vector2(x, size.y), grid)
	for y in range(0, int(size.y), 32):
		draw_line(Vector2(0, y), Vector2(size.x, y), grid)
	for i in _trails.size():
		var points := _trails[i]
		if points.size() >= 2:
			var track := PackedVector2Array()
			for point in points:
				track.append(_point(point))
			draw_polyline(track, INK, 9, true)
			if _tones[i] == CHOICE:
				for j in range(1, track.size()):
					draw_dashed_line(track[j - 1], track[j], CHOICE, 3.5, 8, false, true)
			else:
				draw_polyline(track, _tones[i], 4.5, true)
	for i in _marks.size():
		_pin(_point(_marks[i]), _tones[i], _height[i])
	# This arrow is always the player, even at a hold or on a moving train.
	var marker_scale := 1.36 if expanded else 1.0
	draw_circle(_center, 14.0 * marker_scale, INK, true, -1.0, true)
	var arrow := PackedVector2Array([Vector2(0, -14), Vector2(10, 10), Vector2(0, 5), Vector2(-10, 10)])
	draw_set_transform(_center, 0, Vector2.ONE * marker_scale)
	draw_colored_polygon(arrow, WHITE)
	draw_set_transform(Vector2.ZERO)
	draw_rect(box.grow(-1.0), Color(PATH, 0.5), false, 2.0)
	_draw_toggle(Vector2(size.x - 31.0, 31.0))


func _draw_toggle(at: Vector2) -> void:
	draw_circle(at, 23.0, Color("07141beb"), true, -1.0, true)
	draw_arc(at, 22.0, 0.0, TAU, 32, Color(CHOICE, 0.7), 1.8, true)
	for sign_xy: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2.ONE, Vector2(-1, 1)]:
		var corner := at + sign_xy * (4.0 if expanded else 11.0)
		var leg := sign_xy * (7.0 if expanded else -7.0)
		draw_polyline(PackedVector2Array([corner + Vector2(leg.x, 0), corner,
				corner + Vector2(0, leg.y)]), WHITE, 2.5, true)


func _pin(at: Vector2, color: Color, height: float) -> void:
	var radius := 17.0 if _valve_fork or at.distance_to(_center) < 18.0 else 10.0
	if expanded:
		radius *= 1.30
	var diamond := PackedVector2Array()
	for v: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]:
		diamond.append(at + v * radius)
	draw_colored_polygon(diamond.slice(0, 4), INK)
	draw_polyline(diamond, color, 4.0, true)
	if _valve_fork or absf(height) > 2.6:
		var offset := signf(height)
		var span := 6.0 if _valve_fork else 4.0
		draw_polyline(PackedVector2Array([at + Vector2(-span, 2 * offset), at - Vector2(0, span * 0.65 * offset), at + Vector2(span, 2 * offset)]), WHITE, 3.0 if _valve_fork else 2.0, true)
	else:
		draw_circle(at, 3.5, color, true, -1.0, true)
