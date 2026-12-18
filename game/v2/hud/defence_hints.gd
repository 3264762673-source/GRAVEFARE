extends Node
## D40-ROSTER: one-time defence hints (docs/design_v2.md §16.6). The first blue telegraph, red
## telegraph and finisher marker seen in a V2 mission each show one line through
## GameState.notify, once per session (static: restarts and checkpoints do not repeat them; a new
## game session shows them again). Mounted by v2_hud.gd as a child of the V2 HUD; classic
## chapters (no V2 HUD visible / not v2_mode) never show them.
## When the D40-ARMOR stage hint answers the same cue in the same moment, this line waits
## `armor_hint_delay` seconds so the two notices do not stack in one frame.

const HINTS := {
	&"telegraph_parry": ["v2.hint.parry", "Blue = press Q to parry"],
	&"telegraph_unblockable": ["v2.hint.dodge", "Red can't be blocked = press Space to dodge"],
	&"finisher_ready": ["v2.hint.finisher", "Press F to execute (restores armour, invulnerable)"],
}

@export var armor_hint_delay: float = 1.5

static var _shown: Dictionary = {}

## Hints shown by this node (checks): cue -> session time in ms.
var shown_now: Dictionary = {}
var _armor_hint_ms: int = -100000


func _ready() -> void:
	var bus := get_node_or_null(^"/root/CombatEvents")
	if bus != null:
		bus.connect(&"enemy_cue", _on_enemy_cue)
	var state := get_node_or_null(^"/root/GameState")
	if state != null:
		state.connect(&"notice", _on_notice)


static func was_shown(cue: StringName) -> bool:
	return _shown.has(cue)


## New session / checks: allow the hints again.
static func reset() -> void:
	_shown.clear()


func _on_notice(key: StringName, _text: String) -> void:
	if String(key).begins_with("v2.armor.") and String(key).ends_with(".hint"):
		_armor_hint_ms = Time.get_ticks_msec()


func _on_enemy_cue(_enemy: Node3D, cue: StringName) -> void:
	if not HINTS.has(cue) or _shown.has(cue) or not _in_v2():
		return
	_shown[cue] = true
	# The armour stage hint may answer the same cue in this frame (either listener order):
	# look after the frame and wait when it did.
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var delay := armor_hint_delay if Time.get_ticks_msec() - _armor_hint_ms < 250 else 0.0
	if delay > 0.0:
		await get_tree().create_timer(delay, false).timeout
		if not is_inside_tree():
			return
	var entry: Array = HINTS[cue]
	shown_now[cue] = Time.get_ticks_msec()
	var state := get_node_or_null(^"/root/GameState")
	if state != null:
		state.call(&"notify", StringName(String(entry[0])), String(entry[1]), {})


func _in_v2() -> bool:
	var hud := get_parent() as CanvasItem
	if hud != null and not hud.visible:
		return false
	var root := get_tree().current_scene
	var game := root.get_node_or_null(^"GameRoot") if root != null else null
	return game == null or bool(game.get(&"v2_mode"))
