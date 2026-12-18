@tool
extends Control
## Objective route on the PC round minimap (SQ-HUD2). The disc centre is the player (the existing
## Arrow label); this draws an orange dotted path from the centre toward the current objective and a
## white gate icon at the end. Same source as SquadMarkers: the authoritative SquadObjectiveState
## (group `squad_objective`) and the live 3D camera; camera forward is up on the disc and a target
## on the camera's right is drawn to the right. No map texture and no hard-coded coordinates.

@export var path_color: Color = Color("#fc8a1c")
@export var icon_color: Color = Color(1, 1, 1, 0.95)
@export var revive_color: Color = Color("#e85663")
@export var dot_radius: float = 2.2
@export var dot_spacing: float = 8.0
@export var edge_margin: float = 16.0
## Distance (metres) at which the gate icon reaches the rim.
@export var range_m: float = 60.0

var _objective: SquadObjectiveState = null
## Last drawn screen bearing (radians, 0 = up, clockwise positive) and end point, for checks.
var drawn_bearing: float = 0.0
var drawn_end: Vector2 = Vector2.ZERO
var has_route: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		queue_redraw()


## Screen bearing of the objective: 0 = camera forward (up), positive = to the right (clockwise).
func bearing() -> float:
	var obj: SquadObjectiveState = _state()
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if obj == null or cam == null or not obj.has_target():
		return 0.0
	var to_target: Vector3 = obj.target_position() - cam.global_position
	var flat := Vector3(to_target.x, 0.0, to_target.z)
	var forward: Vector3 = -cam.global_transform.basis.z
	forward.y = 0.0
	if flat.length_squared() < 0.0001 or forward.length_squared() < 0.0001:
		return 0.0
	# signed_angle_to about +Y is counter-clockwise seen from above (left turn), so negate it.
	return -forward.normalized().signed_angle_to(flat.normalized(), Vector3.UP)


func _draw() -> void:
	has_route = false
	var obj: SquadObjectiveState = _state()
	var cam: Camera3D = get_viewport().get_camera_3d()
	if obj == null or cam == null or not obj.has_target():
		return
	var center: Vector2 = size * 0.5
	var rim: float = minf(size.x, size.y) * 0.5 - edge_margin
	var dist: float = cam.global_position.distance_to(obj.target_position())
	var reach: float = clampf(dist / range_m, 0.35, 1.0) * rim
	var b: float = bearing()
	var dir := Vector2(sin(b), -cos(b))
	var end: Vector2 = center + dir * reach
	var revive: bool = obj.step == SquadObjectiveState.STEP_REVIVE
	var col: Color = revive_color if revive else path_color
	var d: float = 14.0
	while d < reach - 8.0:
		draw_circle(center + dir * d, dot_radius, col)
		d += dot_spacing
	_draw_gate(end, revive_color if revive else icon_color)
	drawn_bearing = b
	drawn_end = end
	has_route = true


## Small arch (gate) icon: two posts and a rounded top on a dark disc.
func _draw_gate(at: Vector2, col: Color) -> void:
	draw_circle(at, 9.0, Color(0, 0, 0, 0.55))
	draw_arc(at + Vector2(0, 1), 4.5, PI, TAU, 12, col, 2.0, true)
	draw_line(at + Vector2(-4.5, 1), at + Vector2(-4.5, 6), col, 2.0)
	draw_line(at + Vector2(4.5, 1), at + Vector2(4.5, 6), col, 2.0)
	draw_line(at + Vector2(-6.5, 6.5), at + Vector2(6.5, 6.5), col, 1.5)


func _state() -> SquadObjectiveState:
	if (_objective == null or not is_instance_valid(_objective)) and is_inside_tree():
		_objective = get_tree().get_first_node_in_group(&"squad_objective") as SquadObjectiveState
	return _objective
