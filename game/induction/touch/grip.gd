extends RefCounted
## Layout in safe-area fractions. The 720-unit canvas covers a 360-point
## short edge. A fresh combat press can use a quarter of the gap beyond the rim.

## Reference fractions and tap diameters. Actual coordinates follow the safe area.
const SLOTS := {
	&"fire": [Vector2(1070, 482) / Vector2(1280, 720), 144.0],
	&"melee": [Vector2(1216, 498) / Vector2(1280, 720), 112.0],
	&"throw": [Vector2(1216, 216) / Vector2(1280, 720), 112.0],
	&"dodge": [Vector2(1216, 344) / Vector2(1280, 720), 112.0],
	&"reload": [Vector2(1070, 184) / Vector2(1280, 720), 112.0],
	&"swap": [Vector2(940, 184) / Vector2(1280, 720), 112.0],
	&"aim": [Vector2(1070, 312) / Vector2(1280, 720), 112.0],
	&"interact": [Vector2(940, 312) / Vector2(1280, 720), 112.0],
}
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
		STICK: safe.position + safe.size * STICK_REST,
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
	var defaults := _positions(56.0, 16.0)
	centers.clear()
	radii.clear()
	alphas.clear()
	var tracing: Variant = saved.get("trace", false)
	trace = tracing if tracing is bool else false
	for action: StringName in [STICK] + SLOTS.keys():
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
			# A narrow cutout or several enlarged controls can exhaust the
			# irregular gaps. Repack all eight in a predictable thumb arc.
			_pack(saved)
			break
		radii[action] = r
		centers[action] = center
	_set_cancel()


func _pack(saved: Dictionary) -> void:
	# Fit the same columns if a custom layout cannot be placed. The outer
	# row needs 32 extra pixels below Pause. Fire adds 16 to its radius.
	var available := minf(tray.size.x, tray.size.y)
	var small := clampf(floorf((available - 2.0 * GAP - 32.0) / 6.0), 16.0, 56.0)
	var positions := _positions(small, 16.0)
	for action: StringName in SLOTS:
		var entry: Variant = saved.get(String(action))
		alphas[action] = clampf(entry.w, MIN_ALPHA, 1.0) if entry is Vector4 and entry.is_finite() else 1.0
		centers[action] = positions[action]
		radii[action] = small + (16.0 if action == &"fire" else 0.0)


func _fits(action: StringName, at: Vector2, r: float) -> bool:
	var pause := Vector2(safe.end.x - 52.0, safe.position.y + 112.0)
	if at.distance_to(pause) < 32.0 + GAP + r:
		return false
	for other: StringName in centers:
		if action == other or other == STICK:
			continue
		var gap: float = r + radii[other] + GAP
		if at.distance_squared_to(centers[other]) < gap * gap:
			return false
	return true


func _nearest(action: StringName, requested: Vector2, r: float) -> Vector2:
	if action == STICK:
		var low: Vector2 = safe.position + Vector2(r + 8.0, maxf(350.0 + r, safe.size.y * 0.54))
		var high := Vector2(_view.x * 0.5 - r - 118.0, safe.end.y - r - 144.0)
		return requested.clamp(low.min(high), high)
	var bounds: Rect2 = tray.grow(-r)
	if not bounds.has_area():
		return Vector2.INF
	var wanted: Vector2 = requested.clamp(bounds.position, bounds.end)
	# Left of the ammo plate there is more room above the lesson strip.
	if wanted.x + r < safe.end.x - 334.0:
		wanted.y = clampf(requested.y, bounds.position.y, safe.end.y - r - 88.0)
	if _fits(action, wanted, r):
		return wanted
	# Find the closest open point along a neighbouring circle.
	# This runs only on a layout change or a drag in the paused editor.
	var best: Vector2 = Vector2.INF
	var distance: float = INF
	for other: StringName in centers:
		if action == other or other == STICK:
			continue
		var pivot: Vector2 = centers[other]
		var reach: float = r + radii[other] + GAP + 0.05
		for i: int in 36:
			var point: Vector2 = pivot + Vector2.from_angle(TAU * float(i) / 36.0) * reach
			var d: float = point.distance_squared_to(wanted)
			if d < distance and bounds.has_point(point) and _fits(action, point, r):
				best = point
				distance = d
	return best


func _set_cancel() -> void:
	# Prefer a vertical gesture. All eight circles stay reserved even if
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
	cancel_center = Vector2(_view.x * 0.5 - 166.0, safe.position.y + 192.0)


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
