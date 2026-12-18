extends "res://tests/seven/day_flank.gd"
## Observe the live ticket, including its distance, during the two-source turn.
## "bare" suppresses only the destination ink. It keeps all layout and input.

const Ticket = preload("res://game/greyline/wayfinding/route_tag.gd")
var _wide: bool
var _notch: String
var _without: bool
var _route_rows: Array[Dictionary] = []
var _route_tag: String
var _swept: bool


func _subscribe() -> void:
	_notch = _arg("notch", "left")
	_wide = OS.get_cmdline_user_args().has("wide")
	_without = OS.get_cmdline_user_args().has("bare")
	u.check(_notch in ["left", "right", "both"], "cutout orientation")
	if not _wide:
		root.size = Vector2i(640, 360)
	if _notch == "left":
		pad.safe_insets_override = Vector4(68, 0, 0, 24)
	elif _notch == "right":
		pad.safe_insets_override = Vector4(0, 0, 68, 24)
	pad.refresh_layout()
	super()


func _build_pair() -> void:
	u.check(root.size == (Vector2i(844, 390) if _wide else Vector2i(640, 360)), "frame")
	u.data["viewport"] = str(root.size)
	u.data["pad"] = str(pad.size)
	u.data["grip"] = str(pad._resting_stick_center())
	u.data["limits"] = [_hud._bearing_clearance, _hud._stick_clearance]
	u.data["bare"] = _without
	u.data["notch"] = _notch
	for id: StringName in pad.SLOTS:
		u.data.buttons[id] = str(pad.button(id).get_global_rect())
	if _without:
		_hud.marker.modulate.a = 0.0
		_hud.edge_arrow.modulate.a = 0.0
	super()


func _track(tag: String, first: bool, side: float) -> void:
	_route_tag = tag
	await super(tag, first, side)
	u.data["routes"] = _route_rows
	if not _swept and not _timed:
		_swept = true
		_sweep_route("rest")
		var grip: Vector2 = pad._resting_stick_center()
		_tap(0, grip, true)
		u.check(pad._stick_index == 0, "thumb owns the stick during the second sweep")
		_sweep_route("held")
		_tap(0, grip, false)
		u.check(pad._contacts.is_empty(), "sweep released")


func _directions(
		hit: Vector3, second: Vector3, grip: Vector2, finger: Vector2
) -> Array[Dictionary]:
	var state: Dictionary = _hud.objective_screen_state()
	var target: Vector3 = _hud.objective.target_position()
	var kind: StringName = Ticket.symbol(_hud.objective.target, _hud.objective.step_id)
	var at: Vector2
	if state.on_screen:
		at = Ticket.anchor(_hud, state, state.point, kind)
	else:
		state.dir = Ticket.bearing(player.camera, target, state.dir)
		at = _hud.edge_arrow.get_meta(&"position", Vector2.INF)
		var shown: Vector2 = _hud.edge_arrow.get_meta(&"direction", Vector2.ZERO)
		u.check(_hud.edge_arrow.get_meta(&"shown", false), "visible edge arrow")
		u.check(shown.is_equal_approx(state.dir), "current world bearing")
	u.check(is_equal_approx(state.distance, player.global_position.distance_to(target)), "metres")
	u.check(_ticket_clear(at, Ticket.keep_clear(_hud)), "route clears controls, panels and sight")
	_route_rows.append({
		"name": "%s_%03d" % [_route_tag, _presented - 1],
		"distance": state.distance,
		"point": str(state.point),
		"bearing": str(state.dir),
		"edge": not state.on_screen,
		"pos": str(at),
		"kind": kind,
		"stick": str(_hud._field_stick),
		"safe": str(_hud._field_safe),
	})
	return super(hit, second, grip, finger)


func _ticket_clear(at: Vector2, boxes: Array[Rect2]) -> bool:
	if not at.is_finite():
		return false
	var rect: Rect2 = Rect2(at, Vector2.ZERO).grow(Ticket.REACH - 1.0)
	if not pad._grip.safe.encloses(rect):
		return false
	for box: Rect2 in boxes:
		if rect.intersects(box):
			return false
	return true


func _sweep_route(label: String) -> void:
	var view: Vector2 = _hud.size
	var mid: Vector2 = view * 0.5
	var half: Vector2 = mid - Vector2(72, 72)
	var boxes: Array[Rect2] = Ticket.keep_clear(_hud)
	var points: Array = []
	var clear: bool = true
	var side: bool = true
	for step: int in 360:
		var dir: Vector2 = Vector2.from_angle(deg_to_rad(step))
		var state: Dictionary = {
			"point": Vector2.ZERO, "distance": 28.0, "on_screen": false, "dir": dir,
		}
		var ray: float = minf(
				half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001)
		)
		var desired: Vector2 = _hud._field_arrow_position(mid + dir * ray, view)
		var at: Vector2 = Ticket.anchor(_hud, state, desired, &"track")
		clear = clear and _ticket_clear(at, boxes)
		if absf(dir.x) > 0.50:
			side = side and (at.x - mid.x) * dir.x > 0.0
		points.append([at.x, at.y])
	u.check(clear, label + " all anchors fit")
	u.check(side, label + " lateral turn direction")
	u.data[label] = points
