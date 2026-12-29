extends Control
## An orthographic cutaway in a separate, cached world. The bearings and
## floor lights share a walkable plan. Surveying never requests a new path.

const AdaptiveFrame = preload("res://game/hud/adaptive_frame.gd")
const FloorPlan = preload("res://game/greyline/wayfinding/minimap_floor.gd")
const INK := Color("06111bf5")
const Route = preload("res://game/greyline/wayfinding/route_tag.gd")
const GOLD := Route.SIGNAL
const PAPER := Color("fffbe6")
const FOE := Route.THREAT
const SIDE := Route.OPTION
const HOLD := 0.34
const SLOP := 24.0

@export_range(8.0, 30.0, 0.5) var forward_metres := 12.0
@export var desktop_size := Vector2(240, 170)
@export var touch_size := Vector2(186, 112)

@onready var _orders: Node3D = $"../.."
@onready var _lights: MultiMeshInstance3D = $"../../RouteLights"
@onready var _focus: Node = $"../../MissionFocus"
@onready var _model: SubViewport = $SectionView
var _floor := FloorPlan.new()
var _region: NavigationRegion3D
var _center: Vector2
var _finger := -1
var _start: Vector2
var _down := 0.0
var _spent := false
var _touch := false
var _opacity := 1.0
var _frame := Rect2()
var _signal := 0.0
var _previous: StringName
var _legend := 0.0
var _hint := ""
var _clock := 0.0
var _last_fov := 0.0
var _last_plan := -1
var _last_pin := Vector3.INF
var _transition := false
var _pins: Array[Vector2] = [Vector2.INF, Vector2.INF]
var _clipped: Array[bool] = [false, false]


func _ready() -> void:
	_floor.bind(_model)
	_focus.located.connect(_ping)
	$"../Transmission".radio_opened.connect(_ping)
	visibility_changed.connect(_release)
	get_viewport().size_changed.connect(_release)
	GameText.language_changed.connect(_localize)
	_localize()


func _localize() -> void:
	if _touch:
		_hint = GameText.text("field.minimap_hold", "Hold to face route", {})
	else:
		var keys := InputMap.action_get_events(&"field_focus")
		var key := ""
		if not keys.is_empty() and keys[0] is InputEventKey:
			key = OS.get_keycode_string(keys[0].physical_keycode if keys[0].physical_keycode else keys[0].keycode)
		_hint = GameText.text("field.minimap_key", "{key}  Face route", {"key": key})


func _ping() -> void:
	_signal = 0.85


func _release() -> void:
	_finger = -1
	_spent = false
	_down = 0.0
	_last_plan = -1


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		_release()


func _open() -> bool:
	var actor: FpsPlayer = _orders._player
	return (is_instance_valid(actor) and actor.alive and not actor.locked
			and not get_tree().paused and not _orders.blocks_play()
			and _orders._game.gameplay_hud_visible() and not _orders._touch.is_portrait()
			and _orders._touch._fingers.find_key(&"throw") == null)


func capture(event: InputEvent, tab: Button) -> bool:
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventKey):
		return false
	if not visible or not _open() or _orders._touch._blocked():
		return false
	if event is InputEventKey and event.is_action_pressed(&"field_focus", false, true):
		_focus.request()
		return true
	if event is InputEventScreenDrag and event.index == _finger:
		if _start.distance_to(event.position) > SLOP:
			_spent = true
		return true
	if not event is InputEventScreenTouch:
		return false
	var hit := get_global_rect().has_point(event.position)
	if event.pressed and not event.canceled and hit:
		if _finger < 0:
			_finger = event.index
			_start = event.position
			_down = 0.0
			_spent = false
		return true
	if event.index != _finger:
		return false
	var tap: bool = not _spent and not event.canceled and hit and _start.distance_to(event.position) <= SLOP
	_release()
	if tap:
		tab.pressed.emit()
	return true


func _layout() -> void:
	var view := get_viewport_rect().size
	var insets: Vector4 = _orders._touch.safe_insets()
	var frame := AdaptiveFrame.safe_rect(view, insets)
	if frame != _frame:
		_frame = frame
		_release()
	var mobile: bool = _orders._game.hud.is_touch_mode()
	if mobile != _touch:
		_touch = mobile
		_localize()
		_release()
	if _touch and _orders._touch.field_mode:
		var grip: RefCounted = _orders._touch._grip
		var bounds: Rect2 = grip.rect(&"minimap")
		position = bounds.position
		size = bounds.size
		_opacity = grip.alphas[&"minimap"]
		return
	_opacity = 1.0
	var right := frame.end.x - (98.0 if _touch else 26.0)
	var scale_factor: float = _orders._touch.interface_scale()
	var extent := (touch_size if _touch else desktop_size) * minf(scale_factor, 1.24)
	var zone: Control = _orders._game.v2_hud.get_node("ObjectiveZone")
	var room := right - zone.get_global_rect().end.x - 10.0
	extent *= minf(1.0, maxf(room, 116.0) / extent.x)
	size = extent
	position = Vector2(right - extent.x, insets.y + (8.0 if _touch else 18.0)).round()


func _sync_floor() -> void:
	if not is_instance_valid(_region):
		_region = _orders.get_node_or_null(^"../Generated/Navigation")
	if _region != null:
		_floor.sync(_region)


# The cutaway has its own world without the mission lights. Submit its
# actual floor behind the cover without activating the map or any controls.
func prepare_floor(actor: FpsPlayer, mobile: bool) -> void:
	_sync_floor()
	if not is_instance_valid(_region):
		return
	var extent := touch_size if mobile else desktop_size
	var center := (extent * Vector2(0.5, 0.58)).round()
	_floor.follow(actor, extent, center, forward_metres, 0.0, mobile)


func _process(delta: float) -> void:
	visible = _open()
	if not visible:
		return
	_layout()
	_sync_floor()
	var dt := minf(delta / maxf(Engine.time_scale, 0.001), 0.08)
	_clock += dt
	if _finger >= 0 and not _spent:
		_down += dt
		if _down >= HOLD:
			_spent = true
			_focus.request()
	if _previous != _lights.step_id:
		_previous = _lights.step_id
		_ping()
		if _clock < 1.0:
			_legend = 5.0
	_signal = maxf(0.0, _signal - dt)
	_legend = maxf(0.0, _legend - dt)
	# Cache the drawing between map updates when the camera is still. Moving
	# mission targets can change independently of the cached floor path.
	var actor: FpsPlayer = _orders._player
	var fighting := actor.intent.aim or actor.intent.fire
	var alpha := 0.72 if fighting and _signal < 0.1 and _finger < 0 else 1.0
	modulate.a = move_toward(modulate.a, alpha * _opacity, dt * 2.8)
	var stop: Node3D = _lights.live_stop(0)
	var pin := stop.global_position if is_instance_valid(stop) else Vector3.INF
	_center = (size * Vector2(0.5, 0.58)).round()
	var changed: bool = _floor.follow(actor, size, _center, forward_metres, dt, _touch)
	var animated: bool = _signal > 0.0 or (_legend > 0.0 and _legend < 0.4) or _finger >= 0 or _focus.guiding()
	if (animated or _transition or _last_plan != _lights.plan_version or _last_pin != pin
			or changed or _last_fov != actor.camera.fov):
		queue_redraw()
		_last_plan = _lights.plan_version
		_last_pin = pin
		_last_fov = actor.camera.fov
	_transition = animated


func _draw() -> void:
	var player: FpsPlayer = _orders._player
	if not is_instance_valid(player):
		return
	if not _floor._origin.is_finite():
		return
	var origin: Vector3 = _floor._origin
	_cutaway(player)
	for slot: int in [1, 0]:
		var stop: Node3D = _lights.live_stop(slot)
		_pins[slot] = Vector2.INF
		_clipped[slot] = false
		if is_instance_valid(stop):
			_trail(slot, stop)
	# Both distant points can leave the map via the same aisle. Use a
	# fork until there is room to read the two separate directions.
	if _merged():
		_fork(_pins[0].lerp(_pins[1], 0.5))
	else:
		for slot in 2:
			if _pins[slot].is_finite():
				_pin(slot, _lights.live_stop(slot), origin)
	_car_bearing()
	_arrow()
	if _legend > 0.0 and not _focus.guiding():
		_caption()


func _cutaway(player: FpsPlayer) -> void:
	# Cut corners on the receiver, with only two bright locating marks. The
	# geometry and the route carry the information, not a grid of HUD ticks.
	var w := size.x
	var h := size.y
	var lens := PackedVector2Array([
		Vector2(1, 20), Vector2(20, 1), Vector2(w - 19, 1), Vector2(w - 1, 19),
		Vector2(w - 1, h - 24), Vector2(w - 24, h - 1), Vector2(17, h - 1), Vector2(1, h - 17),
	])
	var uv := PackedVector2Array()
	for p: Vector2 in lens:
		uv.append(p / size)
	draw_colored_polygon(lens, Color("07142190"))
	draw_colored_polygon(lens, Color(Color.WHITE, 0.80), uv, _model.get_texture())
	lens.append(lens[0])
	draw_polyline(lens, Color("0a1b28bc"), 3.0, true)
	draw_polyline(lens, Color("bce8ef6b"), 1.35, true)
	var eye := player.camera
	var half := deg_to_rad(eye.fov) * 0.5
	if eye.keep_aspect == Camera3D.KEEP_HEIGHT:
		half = atan(tan(half) * get_viewport_rect().size.aspect())
	var length := minf(size.y * 0.36, size.x * 0.30)
	var cone := PackedVector2Array([_center])
	for i in 13:
		cone.append(_center + Vector2.UP.rotated(lerpf(-half, half, i / 12.0)) * length)
	draw_colored_polygon(cone, Color("c2edff29"))


func _project(p: Vector3) -> Vector2:
	return _floor.project(p)


func _merged() -> bool:
	return (_lights.fork and _clipped[0] and _clipped[1]
			and _pins[0].distance_squared_to(_pins[1]) < 22.0 * 22.0)


func _fork(at: Vector2) -> void:
	var forward := _center.direction_to(at)
	var across := forward.orthogonal() * 6.0
	var top := at + forward * 5.5
	draw_circle(at, 12.5, INK, true, -1, true)
	draw_circle(at, 11.5, GOLD, false, 2.0, true)
	draw_polyline(PackedVector2Array([top - across, at, top + across]), PAPER, 2.8, true)
	draw_line(at, at - forward * 7.0, PAPER, 2.8, true)


func _trail(slot: int, stop: Node3D) -> void:
	var foe := stop.has_method(&"is_alive")
	if foe and not stop.is_alive():
		return
	var side: bool = slot == 1 and not _lights.fork
	var ink := FOE if foe else (SIDE if side else GOLD)
	var path: PackedVector3Array = _lights.trails[slot]
	var area := Rect2(Vector2.ZERO, size).grow(-18.0)
	var pin := _project(stop.global_position)
	var edge := false
	if path.size() >= 2 and not foe:
		var points := PackedVector2Array([_center])
		for i in range(1, path.size()):
			var point := _project(path[i])
			if not area.has_point(point):
				pin = _clip(area, points[-1], point)
				points.append(pin)
				edge = true
				break
			if stop == _floor.car.source and i == path.size() - 1:
				# Leave the roof and the open boarding deck unobscured.
				point = point.move_toward(points[-1], _floor._zoom * 1.65)
			points.append(point)
		draw_polyline(points, Color("000d16df"), 6.7 if not side else 4.2, true)
		if side:
			for i in range(1, points.size()):
				draw_dashed_line(points[i - 1], points[i], ink, 2.5, 5.5, false, true)
		else:
			draw_polyline(points, ink, 3.8, true)
	if not area.has_point(pin):
		pin = _clip(area, _center, pin)
		edge = true
	_pins[slot] = pin
	_clipped[slot] = edge


func _pin(slot: int, stop: Node3D, origin: Vector3) -> void:
	if stop == _floor.car.source and not _clipped[slot]:
		return
	var pin := _pins[slot]
	var edge := _clipped[slot]
	var foe := stop.has_method(&"is_alive")
	var side: bool = slot == 1 and not _lights.fork
	var ink := FOE if foe else (SIDE if side else GOLD)
	var diff := stop.global_position.y - origin.y
	if _lights.fork and _lights.step_id == &"d54_m2_valves":
		diff = -4.0 if stop.name == &"TunnelSouth" else 4.0
	var dir := _center.direction_to(pin)
	var near := pin.distance_squared_to(_center) < 14.0 * 14.0
	if near:
		# A pin at the player's feet becomes a ring, leaving heading readable.
		draw_arc(_center, 14.0, 0.0, TAU, 24, ink, 2.3, true)
		return
	if _signal > 0.0 and _orders._game.settings.flash_strength > 0.0:
		var radius := minf(11.0 + (0.85 - _signal) * 16.0, minf(
				minf(pin.x, size.x - pin.x), minf(pin.y, size.y - pin.y)) - 2.0)
		draw_arc(pin, radius, 0.0, TAU, 24, Color(ink, _signal * 0.83 * _orders._game.settings.flash_strength), 2.0, true)
	if edge:
		var tip := pin + dir * 10.0
		var tick := PackedVector2Array([tip - dir * 5.0 - dir.orthogonal() * 6.0, tip,
				tip - dir * 5.0 + dir.orthogonal() * 6.0])
		draw_polyline(tick, INK, 5.5, true)
		draw_polyline(tick, ink, 2.8, true)
	if stop == _floor.car.source:
		_car_icon(pin, Color("ff7257") if stop.is_disabled() else GOLD)
	elif foe:
		draw_circle(pin, 7.0, INK, true, -1, true)
		draw_circle(pin, 5.0, FOE, true, -1, true)
	elif _lights.hold:
		draw_circle(pin, 8.0, INK, true, -1, true)
		draw_circle(pin, 6.0, GOLD, false, 2.4, true)
	else:
		var r := 6.5 if side else (10.0 if absf(diff) > 2.5 else 7.8)
		var diamond := PackedVector2Array([pin + Vector2.UP * r, pin + Vector2.RIGHT * r,
				pin + Vector2.DOWN * r, pin + Vector2.LEFT * r, pin + Vector2.UP * r])
		draw_colored_polygon(diamond.slice(0, 4), INK)
		draw_polyline(diamond, INK, 5.0, true)
		draw_polyline(diamond, ink, 2.5, true)
		if absf(diff) > 2.5:
			var v := signf(diff)
			var height := PackedVector2Array([pin + Vector2(-4.5, 2.2 * v), pin + Vector2(0, -2.6 * v),
					pin + Vector2(4.5, 2.2 * v)])
			draw_polyline(height, PAPER, 2.6, true)
		elif not side:
			draw_circle(pin, 2.1, PAPER)


# Intersect the next segment with the frame, preserving the corner where
# the route actually leaves the map instead of pointing through a wall.
func _clip(area: Rect2, start: Vector2, end: Vector2) -> Vector2:
	var d := end - start
	var t := 1.0
	for axis in 2:
		if absf(d[axis]) < 0.001:
			continue
		var limit := area.end[axis] if d[axis] > 0.0 else area.position[axis]
		t = minf(t, (limit - start[axis]) / d[axis])
	return start + d * maxf(t, 0.0)


func _car_icon(mark: Vector2, ink: Color) -> void:
	draw_circle(mark, 9, INK)
	draw_rect(Rect2(mark - Vector2(5, 6), Vector2(10, 10)), ink, false, 1.8)
	draw_line(mark + Vector2(-4, 0), mark + Vector2(4, 0), ink, 1.8)
	for x: float in [-3.0, 3.0]:
		draw_circle(mark + Vector2(x, 5), 1.5, ink)


# Keep the switch exactly where its path leaves the frame. Offset only the
# secondary car symbol along that edge, including when both switches merge.
func _car_mark(area: Rect2, at: Vector2) -> Vector2:
	var mark := _clip(area, _center, at)
	var vertical := is_equal_approx(mark.x, area.position.x) or is_equal_approx(mark.x, area.end.x)
	var tangent := Vector2.DOWN if vertical else Vector2.RIGHT
	var merged := _merged()
	for offset: float in [0.0, -24.0, 24.0, -48.0, 48.0]:
		var candidate := mark + tangent * offset
		if not area.grow(0.5).has_point(candidate):
			continue
		if merged:
			if candidate.distance_to(_pins[0].lerp(_pins[1], 0.5)) >= 22.0:
				return candidate
		elif candidate.distance_to(_pins[0]) >= 21.0 and candidate.distance_to(_pins[1]) >= 21.0:
			return candidate
	return mark


func _car_bearing() -> void:
	var car := _floor.car
	if not car.visible or not is_instance_valid(car.source):
		return
	var area := Rect2(Vector2.ZERO, size).grow(-18.0)
	var at := _project(car.position)
	var disabled: bool = car.source.is_disabled()
	var ink := Color("ff7257") if disabled else GOLD
	if not area.has_point(at):
		# A switch or a guard can own the objective while the van waits.
		# Keep the normal route pin if it is already pointing at the car.
		if _lights.live_stop(0) == car.source or not car.source.has_node("LetterBox"):
			return
		_car_icon(_car_mark(area, at), ink)
		return
	var nose := _project(car.transform * Vector3(0, 1.1, -3.65))
	var dir := at.direction_to(_project(car.position - car.basis.z))
	var tip := nose + dir * 5.0
	if disabled:
		draw_circle(at, 7.5, INK)
		draw_line(at - Vector2(4, 0), at + Vector2(4, 0), ink, 2.8)
		draw_line(at - Vector2(0, 4), at + Vector2(0, 4), ink, 2.8)
	elif area.has_point(tip) and tip.distance_to(_center) > 14.0:
		var bar := dir.orthogonal() * 5.0
		var arrow := PackedVector2Array([tip - dir * 4.0 - bar, tip, tip - dir * 4.0 + bar])
		draw_polyline(arrow, INK, 4.5, true)
		draw_polyline(arrow, ink, 2.3, true)


func _arrow() -> void:
	var arrow := PackedVector2Array([_center + Vector2(0, -10), _center + Vector2(8, 8),
			_center + Vector2(0, 5), _center + Vector2(-8, 8)])
	draw_colored_polygon(arrow, PAPER)
	arrow.append(arrow[0])
	draw_polyline(arrow, Color("031320"), 2.2, true)
	if _finger >= 0 and not _spent:
		draw_arc(_center, 15.5, -PI * 0.5, -PI * 0.5 + TAU * _down / HOLD, 32, PAPER, 3.0, true)
	elif _focus.guiding():
		for i in 4:
			draw_arc(_center, 16.0, i * PI * 0.5 - 0.38, i * PI * 0.5 + 0.38, 8, GOLD, 2.5, true)


func _caption() -> void:
	var font := get_theme_font("font")
	var available := size.x - 32.0
	var px := clampi(roundi(size.y * 0.125), 16, 21)
	var w := font.get_string_size(_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	px = clampi(floori(px * available / maxf(1.0, w)), 14, px)
	w = font.get_string_size(_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var ratio := minf(1.0, available / maxf(w, 1.0))
	var a := minf(1.0, _legend * 3.0)
	var y := size.y - 5.0 - font.get_descent(px)
	# Never cover a return bearing with the transient hold instruction.
	for pin in _pins:
		if pin.is_finite() and pin.y > y - px - 14.0:
			return
	draw_set_transform(Vector2(size.x * 0.5, y), 0.0, Vector2(ratio, 1))
	var pen := Vector2(-w * 0.5, 0)
	draw_rect(Rect2(pen - Vector2(5, px), Vector2(w + 10.0, px + 6)), Color(INK, a * 0.62))
	draw_string_outline(font, pen, _hint, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 3, Color(INK, a * 0.8))
	draw_string(font, pen, _hint, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(PAPER, a))
	draw_set_transform(Vector2.ZERO)
