@tool
extends Control
## Glass highlight over a ProgressBar's fill (SQ-UIART, downgrades 5 and 10): a soft light band on
## the top third of the filled part and a bright hairline, so the flat bars read as raised strips.
## Add as a full-rect child of the ProgressBar.

@export var highlight: Color = Color(1, 1, 1, 0.22)
@export var hairline: Color = Color(1, 1, 1, 0.5)
@export var inset: float = 2.0
## Dark line along the bottom of the fill (inner shadow); alpha 0 turns it off.
@export var shade: Color = Color(0, 0, 0, 0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar: Range = get_parent() as Range
	if bar != null and not bar.value_changed.is_connected(_on_value):
		bar.value_changed.connect(_on_value)


func _on_value(_v: float) -> void:
	queue_redraw()


func _draw() -> void:
	var bar: Range = get_parent() as Range
	if bar == null:
		return
	var span: float = bar.max_value - bar.min_value
	var ratio: float = clampf((bar.value - bar.min_value) / span, 0.0, 1.0) if span > 0.0 else 0.0
	var w: float = (size.x - inset * 2.0) * ratio
	if w < 2.0:
		return
	var h: float = size.y - inset * 2.0
	var r := Rect2(inset + h * 0.3, inset + 1.0, maxf(w - h * 0.6, 1.0), maxf(h * 0.32, 1.0))
	draw_rect(r, highlight)
	draw_line(Vector2(r.position.x, inset + 0.5), Vector2(r.end.x, inset + 0.5), hairline, 1.0)
	if shade.a > 0.0:
		var y: float = size.y - inset - 1.0
		draw_rect(Rect2(inset + 1.0, y, maxf(w - 2.0, 1.0), 1.5), shade)
