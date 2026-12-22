class_name SquadBossHealthStrip
extends Control
## A delayed ivory trail records each hit. Crossing a division flashes the
## lost segments. All fractions come from the boss, never from the artwork.

# The casing's 99-pixel end caps are drawn at 1/6 scale in the 600 x 18 strip.
const GLASS_INSET: Vector2 = Vector2(17.0, 5.0)

@export var segments: int = 10
@export var fill_color: Color = Color("b91f31")
@export var lag_color: Color = Color("ffebc8")
@export var blink_color: Color = Color("ffc561")
@export var back_color: Color = Color("2a111799")
@export var tick_color: Color = Color("140609ef")
@export var glint_color: Color = Color("ff6673")
@export var lag_delay: float = 0.25
@export var lag_drain_per_second: float = 0.6
@export var blink_time: float = 0.45
@export var blink_rate_hz: float = 16.0

var boss: Node3D
var ratio: float = 1.0
var lag_ratio: float = 1.0
## Seconds left of the segment-drop blink and the blinking range (ratio units).
var blink_left: float = 0.0
var blink_from: float = 0.0
var blink_to: float = 0.0
## Segment drops seen since the boss appeared (checks).
var drops: int = 0
var _lag_wait: float = 0.0
var _name_label: Label


func _ready() -> void:
	_name_label = get_node_or_null(^"Name") as Label
	GameText.language_changed.connect(_refresh_name)
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


func track(node: Node3D) -> void:
	boss = node
	ratio = _read()
	lag_ratio = ratio
	blink_left = 0.0
	drops = 0
	_refresh_name()
	visible = true
	set_process(true)
	queue_redraw()


func _refresh_name() -> void:
	if _name_label != null:
		var named: bool = is_instance_valid(boss) and boss.has_method(&"display_name")
		_name_label.text = String(boss.call(&"display_name")) if named else ""


## Called on every hit on the tracked boss.
func on_boss_hit(node: Node3D) -> void:
	if node != boss or node == null:
		track(node)
	var before: float = ratio
	ratio = _read()
	_lag_wait = lag_delay
	var seg: float = 1.0 / float(maxi(segments, 1))
	if floor(before / seg - 0.0001) > floor(ratio / seg - 0.0001) or (ratio <= 0.0 and before > 0.0):
		drops += 1
		blink_left = blink_time
		blink_from = ratio
		blink_to = minf(1.0, ceil(before / seg - 0.0001) * seg)
	queue_redraw()


func stop() -> void:
	boss = null
	visible = false
	set_process(false)


func _read() -> float:
	if boss == null or not is_instance_valid(boss) or not boss.has_method(&"health_ratio"):
		return 0.0
	return clampf(float(boss.call(&"health_ratio")), 0.0, 1.0)


func _process(delta: float) -> void:
	if boss == null or not is_instance_valid(boss):
		stop()
		return
	var previous: float = ratio
	var moving: bool = blink_left > 0.0 or lag_ratio != ratio
	ratio = _read()
	if _lag_wait > 0.0:
		_lag_wait -= delta
	else:
		lag_ratio = maxf(ratio, lag_ratio - lag_drain_per_second * delta)
	blink_left = maxf(0.0, blink_left - delta)
	if moving or ratio != previous:
		queue_redraw()


func _draw() -> void:
	var inner: Rect2 = Rect2(GLASS_INSET, size - 2.0 * GLASS_INSET)
	if not inner.has_area():
		return
	draw_rect(inner, back_color)
	var edge: float = inner.position.x + inner.size.x * ratio
	if lag_ratio > ratio:
		draw_rect(Rect2(edge, inner.position.y, inner.size.x * (lag_ratio - ratio), inner.size.y), lag_color)
	if ratio > 0.0:
		var live: Rect2 = Rect2(inner.position, Vector2(inner.size.x * ratio, inner.size.y))
		draw_rect(live, fill_color)
		draw_rect(Rect2(live.position, Vector2(live.size.x, 2.0)), glint_color)
		draw_rect(Rect2(live.position.x, live.end.y - 2.0, live.size.x, 2.0), fill_color.darkened(0.48))
		if ratio < 1.0:
			var tip: float = minf(2.0, live.size.x)
			draw_rect(Rect2(edge - tip, live.position.y, tip, live.size.y), glint_color)
	if blink_left > 0.0 and int(blink_left * blink_rate_hz) % 2 == 0:
		draw_rect(Rect2(inner.position + Vector2(inner.size.x * blink_from, 0.0),
				Vector2(inner.size.x * (blink_to - blink_from), inner.size.y)), blink_color)
	for i: int in range(1, segments):
		var x: float = inner.position.x + inner.size.x * float(i) / float(segments)
		draw_rect(Rect2(x - 1.0, inner.position.y, 2.0, inner.size.y), tick_color)
