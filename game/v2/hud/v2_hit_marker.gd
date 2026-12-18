extends "res://game/hud/hit_marker.gd"
## D40-HUDHIT V2 crosshair hit marker (docs/execution/D40-HUDHIT.md; independent playtest PT-D40):
## the classic marker's hit logic (reads CombatEvents.hit_landed for the local player's hits,
## never writes gameplay state) with V2 readability: a larger "×" with a dark outline, held
## `hit_time` (0.2 s): white on a hit, yellow on a weak point (head), red and 1.4x with a ring on a
## kill. A miss (wall, bars) shows nothing, so the marker's presence is the hit / miss answer.
## While the V2 HUD shows, the classic marker drawn at the same spot is muted (self_modulate) so
## only one marker reads; it is restored as soon as the V2 HUD is hidden (classic chapters).

@export var hit_color: Color = Color(0.97, 0.98, 0.98)
@export var weak_color: Color = Color(1.0, 0.84, 0.2)
@export var kill_color: Color = Color(1.0, 0.22, 0.16)
## Arm length from the crosshair centre, in pixels (inner gap, outer end) at scale 1.
@export var inner_radius: float = 9.0
@export var outer_radius: float = 22.0
@export var line_width: float = 3.4

var classic: CanvasItem
var _strike_tick: int = -1
var _strike_source: StringName


func _init() -> void:
	hit_time = 0.2


## The classic HUD's marker to mute while this one is shown.
func set_classic(marker: CanvasItem) -> void:
	classic = marker


func _on_hit_landed(info: HitInfo) -> void:
	if _player == null or info == null or info.attacker != _player:
		return
	var tick: int = Engine.get_physics_frames()
	# A sweep can report several recipients before the next draw. Keep one
	# onset and the strongest outcome, independent of their traversal order.
	if (
			_player.field_mode and hit_visible() and tick == _strike_tick
			and info.weapon_id != &"" and info.weapon_id == _strike_source
	):
		_killed = _killed or info.killed
		_weak = _weak or info.is_weakpoint
		_base_scale = 1.4 if _killed else 1.0
		queue_redraw()
		return
	_strike_tick = tick
	_strike_source = info.weapon_id
	super(info)


func marker_color() -> Color:
	if _killed:
		return kill_color
	return weak_color if _weak else hit_color


func marker_is_kill() -> bool:
	return _killed


func _process(delta: float) -> void:
	super(delta)
	if classic != null and is_instance_valid(classic):
		var mute := is_visible_in_tree()
		classic.self_modulate.a = 0.0 if mute else 1.0


func _draw() -> void:
	if _left <= 0.0:
		return
	var center := size * 0.5
	var alpha := marker_alpha()
	var color := marker_color()
	color.a = alpha
	var draw_scale := marker_draw_scale()
	var inner := inner_radius * draw_scale
	var outer := outer_radius * draw_scale
	var width := line_width * (1.25 if _killed else 1.0)
	var dirs: Array[Vector2] = [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]
	for dir in dirs:
		var d := dir.normalized()
		draw_line(
				center + d * inner,
				center + d * outer,
				Color(0, 0, 0, alpha * 0.85),
				width + 3.0,
				true
		)
	for dir in dirs:
		var d := dir.normalized()
		draw_line(center + d * inner, center + d * outer, color, width, true)
	if _killed:
		draw_arc(center, outer + 7.0, 0.0, TAU, 32, Color(0, 0, 0, alpha * 0.5), 3.4, true)
		draw_arc(center, outer + 7.0, 0.0, TAU, 32, Color(color, alpha * 0.8), 2.0, true)
