extends Control
## SQ-FEEL crosshair hit marker (docs/art/d35_reference_board.md §2.3 「准星命中标记」). Lives under a
## squad HUD's Center/Crosshair and covers the crosshair rect. Shows on the player hero's hits only
## (SquadRoot.player_hero; AI teammates never trigger it):
##   - hit: four white diagonal ticks (light hits);
##   - heavy: the same ticks in red (melee, weak point);
##   - kill: a larger red cross (killing blows, boss blows).
## Each appearance pops from `pop_scale` to 1.0 and fades out over `life` real seconds (slow motion
## does not stretch it). Drawn procedurally; never takes mouse input or focus.

const FeelRules = preload("res://game/squad/feel/feel_rules.gd")

const KIND_NONE := &""
const KIND_HIT := &"hit"
const KIND_HEAVY := &"heavy"
const KIND_KILL := &"kill"
const RANK: Dictionary = {&"": 0, &"hit": 1, &"heavy": 2, &"kill": 3}

## Tick geometry in pixels from the crosshair centre.
@export var tick_inner: float = 6.0
@export var tick_outer: float = 13.0
@export var line_width: float = 2.0
## Size multiplier of the kill cross relative to the ticks.
@export var kill_size: float = 1.35
@export var hit_color: Color = Color(1.0, 1.0, 1.0, 0.95)
@export var heavy_color: Color = Color(1.0, 0.24, 0.2, 1.0)
@export var kill_color: Color = Color(1.0, 0.16, 0.12, 1.0)
## Dark outline under every stroke so the marker reads on bright backgrounds.
@export var outline_color: Color = Color(0.0, 0.0, 0.0, 0.55)
@export var outline_width: float = 1.5
## Real seconds a marker stays (hit / heavy) and a kill cross stays.
@export var life: float = 0.22
@export var kill_life: float = 0.32
## Scale at the start of the pop and real seconds it takes to settle to 1.0.
@export var pop_scale: float = 1.3
@export var pop_time: float = 0.06
## Real seconds at full opacity before the fade starts.
@export var hold_time: float = 0.04

## Kind currently shown (KIND_NONE when hidden) and how many markers were shown, for checks.
var kind: StringName = KIND_NONE
var shown_count: int = 0
var _start_usec: int = 0
var _squad_root: Node = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	var combat: Node = get_node_or_null(^"/root/CombatEvents")
	if combat != null:
		combat.connect(&"hit_landed", _on_hit_landed)
	set_process(false)


## Show a marker of `marker_kind` (KIND_HIT / KIND_HEAVY / KIND_KILL). A weaker marker does not
## replace a stronger one during its first half; otherwise the newest marker restarts the pop.
func show_marker(marker_kind: StringName) -> void:
	if not RANK.has(marker_kind) or marker_kind == KIND_NONE:
		return
	if kind != KIND_NONE and int(RANK[marker_kind]) < int(RANK[kind]) and progress() < 0.5:
		return
	kind = marker_kind
	_start_usec = Time.get_ticks_usec()
	shown_count += 1
	set_process(true)
	queue_redraw()


## 0 at the start of the current marker, 1 when it is gone (1 when hidden).
func progress() -> float:
	if kind == KIND_NONE:
		return 1.0
	var age: float = float(Time.get_ticks_usec() - _start_usec) / 1000000.0
	return clampf(age / maxf(_life_of(kind), 0.01), 0.0, 1.0)


## Current {"kind", "scale", "alpha"} for checks.
func marker_state() -> Dictionary:
	var age: float = float(Time.get_ticks_usec() - _start_usec) / 1000000.0
	return {"kind": kind, "scale": _scale_at(age), "alpha": _alpha_at(age)}


## The marker kind for a resolved hit: kill cross for kills and boss blows, red ticks for melee /
## weak points, white ticks otherwise.
static func kind_for(info: HitInfo) -> StringName:
	var tier: StringName = FeelRules.tier_of(info)
	if tier == FeelRules.TIER_KILL or tier == FeelRules.TIER_BOSS:
		return KIND_KILL
	if tier == FeelRules.TIER_HEAVY:
		return KIND_HEAVY
	return KIND_HIT


func _process(_delta: float) -> void:
	if kind != KIND_NONE and progress() >= 1.0:
		kind = KIND_NONE
		set_process(false)
	queue_redraw()


func _on_hit_landed(info: HitInfo) -> void:
	if info == null or not is_visible_in_tree():
		return
	var player: Node = _player_hero()
	if player == null or info.attacker != player:
		return
	show_marker(kind_for(info))


## SquadRoot.player_hero of the squad this HUD belongs to (found once by walking up the tree).
func _player_hero() -> Node:
	if _squad_root == null or not is_instance_valid(_squad_root):
		_squad_root = null
		var node: Node = get_parent()
		while node != null:
			if &"player_hero" in node:
				_squad_root = node
				break
			node = node.get_parent()
	if _squad_root == null:
		return null
	return _squad_root.get(&"player_hero") as Node


func _life_of(marker_kind: StringName) -> float:
	return kill_life if marker_kind == KIND_KILL else life


func _scale_at(age: float) -> float:
	if kind == KIND_NONE:
		return 1.0
	return lerpf(pop_scale, 1.0, clampf(age / maxf(pop_time, 0.001), 0.0, 1.0))


func _alpha_at(age: float) -> float:
	if kind == KIND_NONE:
		return 0.0
	var total: float = _life_of(kind)
	if age <= hold_time:
		return 1.0
	return clampf(1.0 - (age - hold_time) / maxf(total - hold_time, 0.01), 0.0, 1.0)


func _draw() -> void:
	if kind == KIND_NONE:
		return
	var age: float = float(Time.get_ticks_usec() - _start_usec) / 1000000.0
	var alpha: float = _alpha_at(age)
	if alpha <= 0.0:
		return
	var s: float = _scale_at(age)
	var center: Vector2 = size * 0.5
	var color: Color = hit_color
	var inner: float = tick_inner * s
	var outer: float = tick_outer * s
	var width: float = line_width
	if kind == KIND_HEAVY:
		color = heavy_color
	elif kind == KIND_KILL:
		color = kill_color
		inner = tick_inner * 0.35 * s * kill_size
		outer = tick_outer * s * kill_size
		width = line_width * 1.5
	color.a *= alpha
	var shade: Color = outline_color
	shade.a *= alpha
	for corner: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var dir: Vector2 = corner.normalized()
		var from: Vector2 = center + dir * inner
		var to: Vector2 = center + dir * outer
		draw_line(from, to, shade, width + outline_width * 2.0, true)
	for corner: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var dir: Vector2 = corner.normalized()
		draw_line(center + dir * inner, center + dir * outer, color, width, true)
