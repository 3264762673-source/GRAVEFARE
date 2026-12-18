class_name SquadSupplyMarker
extends Control
## Low-health supply station marker (D36-READ item 2). While the player's hero is below
## `show_below` of max health, the nearest unused supply station (group `squad_supply`) gets a world
## marker in the SquadMarkers style: thin ring, HintIcon glyph and the distance in metres under it.
## Off screen the marker is clamped to the screen edge. It hides again once health is back above
## `hide_above` (hysteresis) or no unused station is left. Visible with both HUD variants.
## Independent full-screen node under HudLayer; reads only, never writes gameplay state.

@export var show_below: float = 0.5
@export var hide_above: float = 0.6
## Marker ring radius (px at 720 p) and the screen margin used when the station is off screen.
@export var ring_radius: float = 20.0
@export var edge_margin: float = 56.0
## Height above the station origin the marker points at (m).
@export var lift: float = 2.2

## SquadMarkers palette (game/squad/hud/squad_markers.gd) and the 修复芯 mint of SquadGuide.
const CYAN := Color("#74d7e3")
const INK := Color("#d9f4f6")
const HEAL_TINT := Color(0.42, 1.0, 0.68)

var _active: bool = false
var _target: Node3D
var _screen: Vector2 = Vector2.ZERO
var _on_screen: bool = false
var _distance: float = 0.0


func _enter_tree() -> void:
	add_to_group(&"squad_supply_marker")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE


# --- Public read model (checks) -----------------------------------------------------------------


func showing() -> bool:
	return _active and _target != null and is_instance_valid(_target)


func target() -> Node3D:
	return _target if showing() else null


func screen_point() -> Vector2:
	return _screen


# --- Update ---------------------------------------------------------------------------------------


func _process(_delta: float) -> void:
	var hero: Node3D = _player_hero()
	var cam: Camera3D = get_viewport().get_camera_3d()
	var ratio: float = 1.0
	if hero != null and bool(hero.call(&"is_alive")):
		ratio = float(hero.get(&"health")) / maxf(1.0, float(hero.call(&"max_health")))
	if ratio < show_below:
		_active = true
	elif ratio > hide_above or hero == null:
		_active = false
	_target = _nearest_unused(hero) if _active else null
	if _target != null and cam != null:
		_project(cam)
	queue_redraw()


func _project(cam: Camera3D) -> void:
	var world: Vector3 = _target.global_position + Vector3.UP * lift
	_distance = cam.global_position.distance_to(world)
	var view: Vector2 = size
	var behind: bool = cam.is_position_behind(world)
	var p: Vector2 = cam.unproject_position(world)
	var inner := Rect2(Vector2.ZERO, view).grow(-edge_margin)
	_on_screen = not behind and inner.has_point(p)
	if _on_screen:
		_screen = p
		return
	var center: Vector2 = view * 0.5
	var dir: Vector2 = p - center
	if behind:
		dir = -dir
	if dir.length() < 0.01:
		dir = Vector2.DOWN
	dir = dir.normalized()
	var half: Vector2 = center - Vector2(edge_margin, edge_margin)
	var s: float = minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
	_screen = center + dir * s


func _draw() -> void:
	if not showing():
		return
	var k: float = clampf(size.y / 720.0, 0.6, 1.6)
	var r: float = ring_radius * k
	draw_circle(_screen, r, Color(0.06, 0.08, 0.12, 0.62), true)
	draw_arc(_screen, r, 0.0, TAU, 40, Color(CYAN, 0.8), 2.0, true)
	draw_arc(_screen, r * 0.62, 0.0, TAU, 32, Color(CYAN, 0.22), 1.0, true)
	HintIcon.paint(self, _screen, r * 1.15, &"health", HEAL_TINT, 2.0)
	var font: Font = get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	var font_size: int = int(round(15.0 * k))
	var text: String = "%dm" % int(round(_distance))
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	var at: Vector2 = _screen + Vector2(-width * 0.5, r + font_size + 2.0)
	draw_string_outline(
			font,
			at,
			text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1.0,
			font_size,
			4,
			Color(0, 0, 0, 0.85)
	)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, INK)


func _nearest_unused(hero: Node3D) -> Node3D:
	if hero == null:
		return null
	var best: Node3D = null
	var best_d: float = INF
	for node in get_tree().get_nodes_in_group(&"squad_supply"):
		var station: Node3D = node as Node3D
		if station == null or bool(station.get(&"used")) or not station.is_inside_tree():
			continue
		var d: float = hero.global_position.distance_squared_to(station.global_position)
		if d < best_d:
			best_d = d
			best = station
	return best


func _player_hero() -> Node3D:
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var hero: Node3D = node as Node3D
		if hero != null and not bool(hero.get(&"is_bot")):
			return hero
	return null
