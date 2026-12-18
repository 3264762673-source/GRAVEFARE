extends RefCounted
## Layout in safe-area fractions. The 720-unit canvas covers a 360-point
## short edge. A fresh combat press can use a quarter of the gap beyond the rim.

const SLOTS := {
	&"fire": [Vector2(0.85, 0.68), 144.0],
	&"melee": [Vector2(0.72, 0.78), 112.0],
	&"throw": [Vector2(0.87, 0.42), 112.0],
	&"dodge": [Vector2(0.94, 0.54), 112.0],
	&"reload": [Vector2(0.74, 0.50), 112.0],
	&"swap": [Vector2(0.66, 0.49), 112.0],
	&"aim": [Vector2(0.71, 0.31), 112.0],
	&"interact": [Vector2(0.65, 0.72), 112.0],
}
const GAP: float = 16.0
const STICK := &"stick"
const MIN_ALPHA: float = 0.35
const MAX_SCALE: float = 1.3
const MIN_SCALE: float = 0.85
const STICK_REST := Vector2(0.16, 0.74)
const STICK_DIAMETER: float = 180.0
# The ammo panel's border extends below the weapon row. Keep a full
# ten canvas units between the panel and the outer trigger ring.
const TRAY_TOP: float = 128.0
const TRAY_BOTTOM: float = 166.0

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


func _anchor(action: StringName) -> Vector2:
	return STICK_REST if action == STICK else SLOTS[action][0]


func configure(view: Vector2, insets: Vector4, saved: Dictionary) -> void:
	_view = view
	safe = Rect2(
			Vector2(insets.x, insets.y),
			(view - Vector2(insets.x + insets.z, insets.y + insets.w)).max(Vector2.ONE)
	)
	tray = Rect2(view.x * 0.5 + 118.0, safe.position.y + TRAY_TOP, 0.0, 0.0)
	tray.end = safe.end - Vector2(8.0, TRAY_BOTTOM)
	centers.clear()
	radii.clear()
	alphas.clear()
	var tracing: Variant = saved.get("trace", false)
	trace = tracing if tracing is bool else false
	for action: StringName in [STICK] + SLOTS.keys():
		var entry: Variant = saved.get(String(action))
		var xy: Vector2 = _anchor(action)
		var factor: float = 1.0
		alphas[action] = 1.0
		if entry is Vector4 and entry.is_finite():
			xy = Vector2(entry.x, entry.y).clamp(Vector2.ZERO, Vector2.ONE)
			factor = clampf(entry.z, MIN_SCALE, MAX_SCALE)
			alphas[action] = clampf(entry.w, MIN_ALPHA, 1.0)
		var r: float = _radius(action) * factor
		var center: Vector2 = _nearest(action, safe.position + xy * safe.size, r)
		if not center.is_finite():
			# A narrow cutout or several enlarged controls can exhaust the
			# irregular gaps. Repack all eight in a predictable thumb arc.
			_pack()
			break
		radii[action] = r
		centers[action] = center
	_set_cancel()


func _pack() -> void:
	var grid := {
		&"aim": Vector2(0.0, 0.0),
		&"reload": Vector2(0.5, 0.0),
		&"throw": Vector2(1.0, 0.5),
		&"swap": Vector2(0.0, 0.5),
		&"dodge": Vector2(1.0, 0.0),
		&"interact": Vector2(0.5, 0.5),
		&"melee": Vector2(0.5, 1.0),
		&"fire": Vector2(1.0, 1.0),
	}
	# Make room for the larger primary on the bottom row without reducing
	# the gap between circles. The first two rows keep their centre spacing.
	var pitch: float = minf(128.0, minf(tray.size.x, tray.size.y) / 3.0)
	pitch = maxf(32.0, pitch)
	var small: float = (pitch - GAP) * 0.5
	var extra: float = clampf((minf(tray.size.x, tray.size.y) - 3.0 * pitch + GAP) * 0.5, 0.0, 16.0)
	var reach: Vector2 = tray.size - Vector2.ONE * (2.0 * small + extra * 2.0)
	for action: StringName in grid:
		var primary: bool = action == &"fire"
		var uv: Vector2 = grid[action]
		if not alphas.has(action):
			alphas[action] = 1.0
		radii[action] = small + (extra if primary else 0.0)
		var edge_shift: Vector2 = Vector2.ONE * extra if primary else Vector2.ZERO
		centers[action] = tray.position + Vector2.ONE * small + uv * reach + edge_shift
	# The bottom row has two controls, leaving space for interaction text.
	# Slide both back along that row towards their saved grip fractions.
	var fire: Vector2 = safe.position + safe.size * _anchor(&"fire")
	var blade: Vector2 = safe.position + safe.size * _anchor(&"melee")
	var step: float = radii[&"fire"] + small + GAP
	var start: float = tray.position.x + small
	var end: float = tray.end.x - radii[&"fire"]
	centers[&"fire"].x = clampf(fire.x, start + step, end)
	centers[&"melee"].x = clampf(blade.x, start, centers[&"fire"].x - step)
	# Clear Pause above the short right column.
	if _fits(&"throw", centers[&"throw"] + Vector2(0.0, 14.0), small):
		centers[&"throw"].y += 14.0
	if _fits(&"dodge", centers[&"dodge"] + Vector2(-18.0, 14.0), small):
		centers[&"dodge"] += Vector2(-18.0, 14.0)
	if not _fits(&"dodge", centers[&"dodge"], small):
		# A one-sided notch can shorten only the last column. Stagger
		# Relay towards the outside edge and lower Dash below Pause.
		var top: float = safe.position.y + 112.0 + 32.0 + GAP + small
		var outer := Vector2(tray.end.x - small, top + 2.0 * small + GAP)
		if _fits(&"throw", outer, small):
			centers[&"throw"] = outer
			centers[&"dodge"].y = top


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
