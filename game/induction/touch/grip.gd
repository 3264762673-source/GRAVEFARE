extends RefCounted
## Layout in safe-area fractions. The 720-unit canvas covers a 360-point
## short edge.

## Reference fractions and tap diameters. Actual coordinates follow the safe area.
const SLOTS := {
	&"fire_left": [Vector2(0.16, 0.36), 144.0],
	&"fire": [Vector2(1070, 482) / Vector2(1280, 720), 144.0],
	&"melee": [Vector2(1216, 498) / Vector2(1280, 720), 112.0],
	&"throw": [Vector2(1216, 216) / Vector2(1280, 720), 112.0],
	&"dodge": [Vector2(1216, 344) / Vector2(1280, 720), 112.0],
	&"reload": [Vector2(1070, 184) / Vector2(1280, 720), 112.0],
	&"swap": [Vector2(940, 184) / Vector2(1280, 720), 112.0],
	&"aim": [Vector2(1070, 312) / Vector2(1280, 720), 112.0],
	&"interact": [Vector2(940, 312) / Vector2(1280, 720), 112.0],
}
const PANELS := [&"quest", &"minimap"]
const OVERLAP := 10.0
var panel_sizes := {&"quest": Vector2(472, 84), &"minimap": Vector2(186, 112)}
const GAP: float = 16.0
const STICK := &"stick"
const MIN_ALPHA: float = 0.35
const MAX_SCALE: float = 1.3
const MIN_SCALE: float = 0.85
const STICK_REST := Vector2(0.16, 0.74)
const STICK_DIAMETER: float = 180.0
# Both lower readouts start well below the lowest allowed touch.
const TRAY_TOP: float = 128.0
const TRAY_BOTTOM: float = 140.0

var safe: Rect2
var tray: Rect2
var centers: Dictionary[StringName, Vector2] = {}
var radii: Dictionary[StringName, float] = {}
var alphas: Dictionary[StringName, float] = {}
var trace: bool = false
var cancel_center: Vector2
var cancel_radius: float = 56.0
var _view: Vector2


func _radius(action: StringName) -> float:
	if action in PANELS:
		return panel_sizes[action].y * 0.5
	return STICK_DIAMETER * 0.5 if action == STICK else float(SLOTS[action][1]) * 0.5


# Two regular columns beside the scope. Pause occupies the upper right
# corner, so the outer column starts one notch lower. Leave the space
# below Use empty for unbroken horizontal tracking.
func _positions(r: float, extra: float) -> Dictionary[StringName, Vector2]:
	var pitch := r * 2.0 + GAP
	var outer := tray.end.x - r
	var middle := outer - pitch - extra - 2.0
	var inner := maxf(tray.position.x + r, middle - pitch - 2.0)
	var top := tray.position.y + r
	var base := maxf(top + 2.0 * pitch + extra, safe.end.y - 238.0)
	return {
		STICK: Vector2(safe.position.x + safe.size.x * STICK_REST.x, safe.end.y - 202.0),
		&"fire_left": safe.position + safe.size * SLOTS[&"fire_left"][0],
		&"quest": safe.position + Vector2(24, 14) + panel_sizes[&"quest"] * 0.5,
		&"minimap": Vector2(safe.end.x - 102, safe.position.y + 8) + Vector2(-93, 56),
		&"fire": Vector2(middle, base),
		&"melee": Vector2(outer, base + extra),
		&"throw": Vector2(outer, top + 32.0),
		&"dodge": Vector2(outer, top + 32.0 + pitch),
		&"swap": Vector2(inner, top),
		&"reload": Vector2(middle, top),
		&"aim": Vector2(middle, top + pitch),
		&"interact": Vector2(inner, top + pitch),
	}


func configure(view: Vector2, insets: Vector4, saved: Dictionary) -> void:
	_view = view
	safe = Rect2(
			Vector2(insets.x, insets.y),
			(view - Vector2(insets.x + insets.z, insets.y + insets.w)).max(Vector2.ONE)
	)
	tray = Rect2(view.x * 0.5 + 118.0, safe.position.y + TRAY_TOP, 0.0, 0.0)
	tray.end = safe.end - Vector2(8.0, TRAY_BOTTOM)
	panel_sizes[&"quest"].x = clampf(view.x * 0.5 - insets.x - 162.0, 376.0, 472.0)
	var defaults := _positions(56.0, 16.0)
	centers.clear()
	radii.clear()
	alphas.clear()
	var tracing: Variant = saved.get("trace", false)
	trace = tracing if tracing is bool else false
	for action: StringName in PANELS + [STICK] + SLOTS.keys():
		var entry: Variant = saved.get(String(action))
		var target: Vector2 = defaults[action]
		var factor: float = 1.0
		alphas[action] = 1.0
		if entry is Vector4 and entry.is_finite():
			target = safe.position + Vector2(entry.x, entry.y).clamp(Vector2.ZERO, Vector2.ONE) * safe.size
			factor = clampf(entry.z, MIN_SCALE, MAX_SCALE)
			alphas[action] = clampf(entry.w, MIN_ALPHA, 1.0)
		var r: float = _radius(action) * factor
		var center: Vector2 = _nearest(action, target, r)
		if not center.is_finite():
			center = target.clamp(safe.position, safe.end)
		radii[action] = r
		centers[action] = center
	_set_cancel()


# The objective can wrap after a language or mission change. Keep its
# upper corner stable and refit the frame without moving active controls.
func measure_quest(extent: Vector2) -> void:
	var key := &"quest"
	if extent.is_equal_approx(panel_sizes[key]):
		return
	var factor := scale_for(key)
	var origin := rect(key).position
	panel_sizes[key] = extent
	radii[key] = _radius(key) * factor
	centers.erase(key)
	var target := origin + extent * factor * 0.5
	var point := _nearest(key, target, radii[key])
	centers[key] = point if point.is_finite() else target
	_set_cancel()


func _extent(action: StringName, r: float) -> Vector2:
	if action in PANELS:
		return panel_sizes[action] * (r / panel_sizes[action].y)
	return Vector2.ONE * r


func rect(action: StringName) -> Rect2:
	var half := _extent(action, radii[action])
	return Rect2(centers[action] - half, half * 2.0)


func _rim(action: StringName, r: float) -> float:
	return r - 2.0 if SLOTS.has(action) else r


# Signed edge distance. A circle against a panel uses its nearest point,
# including the rounded path traced by the circle around each corner.
func separation(action: StringName, at: Vector2, r: float, other: StringName) -> float:
	var delta := (at - centers[other]).abs()
	var reach := 0.0
	if action in PANELS:
		delta -= _extent(action, r)
	else:
		reach += _rim(action, r)
	if other in PANELS:
		delta -= _extent(other, radii[other])
	else:
		reach += _rim(other, radii[other])
	return delta.max(Vector2.ZERO).length() + minf(0.0, maxf(delta.x, delta.y)) - reach


func pick(point: Vector2, candidates: Array) -> StringName:
	var best := &""
	var score := INF
	for action: StringName in candidates:
		var relative := (point - centers[action]).abs()
		var distance := relative.length() / _rim(action, radii[action])
		if action in PANELS:
			var ratio := relative / _extent(action, radii[action])
			distance = maxf(ratio.x, ratio.y)
		if distance <= 1.0 and distance < score:
			best = action
			score = distance
	return best


func _fits(action: StringName, at: Vector2, r: float) -> bool:
	var half := _extent(action, r) if action in PANELS else Vector2.ZERO
	var radius := 0.0 if action in PANELS else r
	var pause := Vector2(safe.end.x - 52.0, safe.position.y + 112.0)
	if pause.distance_to(pause.clamp(at - half, at + half)) < 32.0 + radius + GAP:
		return false
	var focus := _view * 0.5
	if focus.distance_to(focus.clamp(at - half, at + half)) < _view.y * 0.09 + radius:
		return false
	for other: StringName in centers:
		if action == other:
			continue
		var limit := GAP + 2.0 if action == &"cancel" else -OVERLAP
		if separation(action, at, r, other) < limit:
			return false
	return true


func _nearest(action: StringName, requested: Vector2, r: float) -> Vector2:
	var half := _extent(action, r)
	var low := safe.position + half
	var high := safe.end - half
	if action == STICK:
		high.x = _view.x * 0.5 - r
	var wanted := requested.clamp(low.min(high), high)
	if _fits(action, wanted, r):
		return wanted
	# During a drag stop at the boundary instead of jumping across a neighbour.
	if centers.has(action):
		var start := centers[action].clamp(low.min(high), high)
		if not _fits(action, start, r):
			return Vector2.INF
		for step in 12:
			var mid := start.lerp(wanted, 0.5)
			if _fits(action, mid, r):
				start = mid
			else:
				wanted = mid
		return start
	# Only loading an incompatible saved layout needs a wider search.
	for step in range(1, 81):
		for i in 32:
			var pos := wanted + Vector2.from_angle(TAU * i / 32.0) * (step * 12.0)
			if pos == pos.clamp(low.min(high), high) and _fits(action, pos, r):
				return pos
	return Vector2.INF


func _set_cancel() -> void:
	# Prefer a vertical gesture. All action circles stay reserved even if
	# the scope or interaction currently has no offer.
	var relay: Vector2 = centers[&"throw"]
	var reach: float = radii[&"throw"] + cancel_radius + GAP + 0.1
	for step: int in 40:
		for n: int in 36:
			var angle: float = ceilf(n * 0.5) * PI / 18.0
			var ray: Vector2 = Vector2.UP.rotated(angle if n % 2 == 0 else -angle)
			var candidate: Vector2 = relay + ray * (reach + step * 16.0)
			if _cancel_fits(candidate):
				cancel_center = candidate
				return
	# On short displays the free segment between Pause and the objective
	# can be narrower than one polar sample. Search it along its edge.
	for inset: int in range(108, 288, 4):
		var top := Vector2(safe.end.x - inset, safe.position.y + cancel_radius + 10.0)
		if _cancel_fits(top):
			cancel_center = top
			return
	# A custom layout may consume the right half. The left edge of the
	# clear band still works without taking the movement contact.
	cancel_center = _nearest(&"cancel", relay, cancel_radius)


func _cancel_fits(point: Vector2) -> bool:
	if not safe.grow(-cancel_radius - 6.0).has_point(point):
		return false
	if point.x < _view.x * 0.5 + 98.0 + cancel_radius:
		return false
	var pause := Vector2(safe.end.x - 52.0, safe.position.y + 112.0)
	if point.distance_to(pause) < 32.0 + GAP + cancel_radius:
		return false
	if (
			point.y - cancel_radius < safe.position.y + 118.0
			and point.x - cancel_radius < _view.x * 0.5 + 314.0
	):
		return false
	if point.y + cancel_radius > safe.end.y - TRAY_BOTTOM:
		return false
	return _fits(&"cancel", point, cancel_radius)


func configure_action(action: StringName, point: Vector2, scale: float, alpha: float) -> bool:
	var r: float = _radius(action) * clampf(scale, MIN_SCALE, MAX_SCALE)
	var adjusted: Vector2 = _nearest(action, point, r)
	if not adjusted.is_finite():
		return false
	centers[action] = adjusted
	alphas[action] = clampf(alpha, MIN_ALPHA, 1.0)
	radii[action] = r
	_set_cancel()
	return true


func normalized_layout() -> Dictionary:
	var layout: Dictionary = { "trace": trace }
	for action: StringName in centers:
		var xy: Vector2 = (centers[action] - safe.position) / safe.size
		layout[String(action)] = Vector4(xy.x, xy.y, scale_for(action), alphas[action])
	return layout


func scale_for(action: StringName) -> float:
	return radii[action] / _radius(action)
