class_name SquadMarkers
extends Control
## Objective minimap / compass of the squad HUD (references/guidance-and-quests.md §2: a large
## map needs a minimap or a compass objective icon). It reads only the authoritative
## SquadObjectiveState (group `squad_objective`) and the live 3D camera, so the ring, bearing tick,
## distance and the red revive state always match the single objective — never a copied text or a
## hard-coded coordinate. Independent node under HudLayer (SQ-M2): it reuses the PC HUD's Minimap
## top-right band and hides itself while the mobile HUD is the visible variant. Visual polish
## stays with SQ-HUD.

const CYAN := Color("#74d7e3")
const DANGER := Color("#e85663")
const INK := Color("#d9f4f6")

@export var ring_radius: float = 72.0
@export var show_distance: bool = true

var _objective: SquadObjectiveState


func _enter_tree() -> void:
	add_to_group(&"squad_markers")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	visible = _pc_hud_active()
	queue_redraw()


# --- Public read model (checks) -----------------------------------------------------------------

## Bearing of the objective relative to the camera forward, in radians (0 = straight ahead).
func bearing() -> float:
	var obj: SquadObjectiveState = _state()
	var cam: Camera3D = get_viewport().get_camera_3d()
	if obj == null or not obj.has_target() or cam == null:
		return 0.0
	return _relative_angle(obj.target_position() - cam.global_position, cam)


## Straight-line distance from the camera to the objective target, in metres.
func target_distance() -> float:
	var obj: SquadObjectiveState = _state()
	var cam: Camera3D = get_viewport().get_camera_3d()
	if obj == null or not obj.has_target() or cam == null:
		return -1.0
	return cam.global_position.distance_to(obj.target_position())


func showing() -> bool:
	var obj: SquadObjectiveState = _state()
	return visible and obj != null and obj.has_target()


func _draw() -> void:
	var obj: SquadObjectiveState = _state()
	var cam: Camera3D = get_viewport().get_camera_3d()
	if obj == null or not obj.has_target() or cam == null:
		return
	var center: Vector2 = size * 0.5
	var revive: bool = obj.step == SquadObjectiveState.STEP_REVIVE
	var color: Color = DANGER if revive else CYAN
	draw_arc(center, ring_radius, 0.0, TAU, 48, Color(color, 0.5), 2.0, true)
	draw_arc(center, ring_radius * 0.62, 0.0, TAU, 36, Color(color, 0.18), 1.0, true)
	var rel: float = _relative_angle(obj.target_position() - cam.global_position, cam)
	# signed_angle_to about +Y is positive for a left turn; screen rotation is positive clockwise, so
	# negate it to draw a target on the camera's right to the right (SQ-HUD2, matches MinimapRoute).
	var tick: Vector2 = center + Vector2(0.0, -1.0).rotated(-rel) * (ring_radius - 12.0)
	draw_line(center, tick, color, 3.0, true)
	draw_circle(tick, 5.0, color, true)
	HintIcon.paint(self, center, 30.0, HintIcon.objective_kind(obj.step), Color(color, 0.8), 2.0)
	if show_distance:
		var font: Font = ThemeDB.fallback_font
		var text: String = "%dm" % int(round(cam.global_position.distance_to(obj.target_position())))
		var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 16).x
		draw_string(font, center + Vector2(-width * 0.5, ring_radius - 2.0), text,
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, 16, INK)


func _state() -> SquadObjectiveState:
	if _objective == null or not is_instance_valid(_objective):
		_objective = get_tree().get_first_node_in_group(&"squad_objective") as SquadObjectiveState
	return _objective


func _pc_hud_active() -> bool:
	var parent: Node = get_parent()
	if parent == null:
		return true
	var pc: Node = parent.get_node_or_null(^"SquadHudPc")
	if pc == null:
		return true
	return (pc as CanvasItem).is_visible_in_tree()


static func _relative_angle(to_target: Vector3, cam: Camera3D) -> float:
	var flat: Vector3 = Vector3(to_target.x, 0.0, to_target.z)
	if flat.length_squared() < 0.0001:
		return 0.0
	var forward: Vector3 = -cam.global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		return 0.0
	return forward.normalized().signed_angle_to(flat.normalized(), Vector3.UP)
