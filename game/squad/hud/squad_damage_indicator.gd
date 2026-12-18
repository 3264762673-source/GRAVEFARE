class_name SquadDamageIndicator
extends Control
## Damage direction indicator of the hero-squad HUD (D36-READ item 1, PT-D36 blind test problem 1:
## "losing health without seeing where it comes from"). When the player's hero takes damage
## (SquadEvents.hero_damaged with its source position) a short danger-red arc wedge appears on a
## ring around the screen centre, pointing at the source relative to the camera, and fades out over
## `fade_seconds`. Hits from about the same direction merge into one thicker wedge. The source is
## shown even when it is on screen. Teammate (bot) damage is ignored.
## There is no reduced-flashing setting in GameSettings; the wedge never blinks either way: its
## alpha only rises during `fade_in_seconds` and then falls.
## Independent full-screen node under HudLayer (visible with both the PC and the mobile HUD);
## mouse ignored, never focused. It only subscribes and never writes gameplay state.
## PT-D36B (second blind test, 2026-11-29): the first version (6 px band, 118 px ring, 0.8 s) was
## present in 62 % of hurt frames (sq_dmgcue_check) yet the tester still reported "no direction
## cue". The band is now thicker and the ring wider, it lingers longer, and each hit also tints the
## matching screen edge (a soft gradient in the same danger red, no blink).

## Seconds from the hit until the wedge is fully transparent.
@export var fade_seconds: float = 1.2
## Seconds of the alpha rise at the start (no blink).
@export var fade_in_seconds: float = 0.05
## Ring radius (px at a 720 px tall viewport; scaled with the viewport height).
@export var radius: float = 150.0
## Angular width of one wedge in degrees.
@export var arc_degrees: float = 44.0
## Band thickness of a single hit (px at 720 p) and the extra thickness per merged hit.
@export var thickness: float = 12.0
@export var thickness_step: float = 4.0
@export var max_stacks: int = 4
## Hits whose directions differ by at most this many degrees merge into one wedge.
@export var merge_degrees: float = 30.0
## Danger red of the squad HUD styles (ui/squad_style_pc.gd and ui/squad_style_mobile.gd "danger").
@export var color: Color = Color("#e2442f")
## Dark backing behind the band so it reads on bright skies and floors.
@export var backing: Color = Color(0.0, 0.0, 0.0, 0.45)
## Screen-edge tint toward the source: depth (px at 720 p) and peak alpha of the gradient.
@export var edge_depth: float = 90.0
@export var edge_alpha: float = 0.35

## Live wedges: {"angle": screen radians clockwise from up, "age": seconds, "stacks": int}.
var _entries: Array[Dictionary] = []


func _enter_tree() -> void:
	add_to_group(&"squad_damage_indicator")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	SquadEvents.hero_damaged.connect(_on_hero_damaged)
	SquadEvents.run_started.connect(_on_run_started)


# --- Public read model (checks) -----------------------------------------------------------------

## Live wedges as {"angle_deg", "alpha", "stacks", "point"}; point is the wedge centre on screen.
func entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in _entries:
		var angle: float = float(entry["angle"])
		out.append(
				{
					"angle_deg": rad_to_deg(angle),
					"alpha": _alpha(float(entry["age"])),
					"stacks": int(entry["stacks"]),
					"point": _point(angle, 0.0, _radius() + _band(int(entry["stacks"])) * 0.5),
				}
		)
	return out


## Highest alpha of any live wedge (0 when none).
func max_alpha() -> float:
	var best: float = 0.0
	for entry in _entries:
		best = maxf(best, _alpha(float(entry["age"])))
	return best


func clear() -> void:
	_entries.clear()
	queue_redraw()


## Screen angle (radians, clockwise from straight up) of `source` seen from `at` through `cam`;
## NAN when the source has no horizontal offset or there is no camera.
static func screen_angle(at: Vector3, source: Vector3, cam: Camera3D) -> float:
	if cam == null:
		return NAN
	var to: Vector3 = source - at
	to.y = 0.0
	if to.length_squared() < 0.0025:
		return NAN
	var forward: Vector3 = -cam.global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		return NAN
	# signed_angle_to about +Y is positive for a left turn; screen angles grow clockwise.
	return -forward.normalized().signed_angle_to(to.normalized(), Vector3.UP)


## Add one hit at a screen angle (radians clockwise from up), merging with a close live wedge.
func add_hit(angle: float) -> void:
	var merge: float = deg_to_rad(merge_degrees)
	for entry in _entries:
		if absf(angle_difference(float(entry["angle"]), angle)) <= merge:
			entry["angle"] = angle
			entry["stacks"] = mini(int(entry["stacks"]) + 1, max_stacks)
			entry["age"] = minf(float(entry["age"]), fade_in_seconds)
			queue_redraw()
			return
	_entries.append({ "angle": angle, "age": 0.0, "stacks": 1 })
	queue_redraw()


# --- Signals ------------------------------------------------------------------------------------


func _on_run_started(_ids: Array[StringName], _difficulty: StringName) -> void:
	clear()


func _on_hero_damaged(hero: Node3D, amount: float, from_position: Vector3) -> void:
	if hero == null or not is_instance_valid(hero) or amount <= 0.0:
		return
	if bool(hero.get(&"is_bot")):
		return
	var angle: float = screen_angle(
			hero.global_position,
			from_position,
			get_viewport().get_camera_3d()
	)
	if is_nan(angle):
		return
	add_hit(angle)


# --- Drawing ------------------------------------------------------------------------------------


func _process(delta: float) -> void:
	if _entries.is_empty():
		return
	for entry in _entries:
		entry["age"] = float(entry["age"]) + delta
	_entries = _entries.filter(func(e: Dictionary) -> bool: return float(e["age"]) < fade_seconds)
	queue_redraw()


func _draw() -> void:
	for entry in _entries:
		var alpha: float = _alpha(float(entry["age"]))
		if alpha <= 0.0:
			continue
		_draw_edge(float(entry["angle"]), alpha * minf(1.0, 0.6 + 0.2 * float(int(entry["stacks"]))))
		_draw_wedge(float(entry["angle"]), _band(int(entry["stacks"])), alpha)


## Soft danger-red gradient on the screen edge the source lies toward (alpha fades to 0 inwards).
func _draw_edge(angle: float, alpha: float) -> void:
	var dir: Vector2 = Vector2(sin(angle), -cos(angle))
	var half: Vector2 = size * 0.5
	if half.x <= 0.0 or half.y <= 0.0:
		return
	# Where the direction ray leaves the screen rectangle.
	var t: float = minf(half.x / maxf(absf(dir.x), 0.0001), half.y / maxf(absf(dir.y), 0.0001))
	var hit: Vector2 = half + dir * t
	var depth: float = edge_depth * _scale()
	var along: float = size.length() * 0.18
	var edge_c: Color = Color(color, edge_alpha * alpha)
	var clear_c: Color = Color(color, 0.0)
	var pts: PackedVector2Array
	if absf(hit.x - 0.0) < 0.5 or absf(hit.x - size.x) < 0.5:
		var x0: float = hit.x
		var x1: float = hit.x + (depth if x0 < 0.5 else -depth)
		pts = PackedVector2Array([Vector2(x0, hit.y - along), Vector2(x0, hit.y + along),
				Vector2(x1, hit.y + along * 0.7), Vector2(x1, hit.y - along * 0.7)])
	else:
		var y0: float = hit.y
		var y1: float = hit.y + (depth if y0 < 0.5 else -depth)
		pts = PackedVector2Array([Vector2(hit.x - along, y0), Vector2(hit.x + along, y0),
				Vector2(hit.x + along * 0.7, y1), Vector2(hit.x - along * 0.7, y1)])
	draw_polygon(pts, PackedColorArray([edge_c, edge_c, clear_c, clear_c]))


func _draw_wedge(angle: float, band: float, alpha: float) -> void:
	var half: float = deg_to_rad(arc_degrees) * 0.5
	var inner: float = _radius()
	var outer: float = inner + band
	var pad: float = 2.0
	draw_colored_polygon(
			_band_points(angle, half + 0.02, inner - pad, outer + pad),
			Color(backing, backing.a * alpha)
	)
	draw_colored_polygon(_band_points(angle, half, inner, outer), Color(color, color.a * alpha))
	# Small tip on the outer edge pointing outwards, so the wedge reads as a direction.
	var tip_len: float = band + 6.0
	var tip_half: float = deg_to_rad(7.0)
	var tip := PackedVector2Array(
			[
				_point(angle, -tip_half, outer),
				_point(angle, 0.0, outer + tip_len),
				_point(angle, tip_half, outer),
			]
	)
	draw_colored_polygon(tip, Color(color, color.a * alpha))


func _band_points(angle: float, half: float, inner: float, outer: float) -> PackedVector2Array:
	var steps: int = 12
	var points := PackedVector2Array()
	for i in steps + 1:
		points.append(_point(angle, lerpf(-half, half, float(i) / float(steps)), outer))
	for i in range(steps, -1, -1):
		points.append(_point(angle, lerpf(-half, half, float(i) / float(steps)), inner))
	return points


func _point(angle: float, offset: float, r: float) -> Vector2:
	var a: float = angle + offset
	return size * 0.5 + Vector2(sin(a), -cos(a)) * r


func _scale() -> float:
	return clampf(size.y / 720.0, 0.6, 1.6)


func _radius() -> float:
	return radius * _scale()


func _band(stacks: int) -> float:
	return (thickness + thickness_step * float(maxi(stacks, 1) - 1)) * _scale()


func _alpha(age: float) -> float:
	if age >= fade_seconds:
		return 0.0
	var rise: float = clampf(age / maxf(fade_in_seconds, 0.001), 0.0, 1.0)
	return rise * (1.0 - age / fade_seconds)
