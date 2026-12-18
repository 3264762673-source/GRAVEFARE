@tool
extends Control
## Four direction arrows inside the mobile virtual stick ring (SQ-UIART, HUD downgrade 6).
## Add as a full-rect child of the stick panel, below the knob.

@export var arrow: Texture2D
@export var tint: Color = Color(1, 1, 1, 0.55)
@export var arrow_size: float = 22.0
## Distance of the arrow centres from the ring edge, in pixels.
@export var edge_inset: float = 16.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	if arrow == null:
		return
	var center: Vector2 = size * 0.5
	var dist: float = minf(size.x, size.y) * 0.5 - edge_inset
	var half := Vector2(arrow_size, arrow_size) * 0.5
	for i in 4:
		var angle: float = -PI * 0.5 + PI * 0.5 * float(i)
		var at: Vector2 = center + Vector2(cos(angle), sin(angle)) * dist
		draw_set_transform(at, angle + PI * 0.5, Vector2.ONE)
		draw_texture_rect(arrow, Rect2(-half, half * 2.0), false, tint)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
