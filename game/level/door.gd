class_name Door
extends Node3D
## Sliding door. The leaf (an AnimatableBody3D) slides along the door's local X into the wall.
## Normal doors open on interact (players) or when an enemy walks up; they close again after
## `auto_close_delay` once the doorway is empty. Locked doors need the matching access token.

signal opened()
signal closed()
signal access_denied(key: StringName)

## Empty for normal doors; &"red" or &"blue" for locked doors.
@export var required_key: StringName = &""
## Slide distance: far enough that the leaf hides fully inside the neighbouring wall.
@export var open_distance: float = 2.9
@export var open_time: float = 0.55
## Seconds the doorway must stay empty before the door closes; <= 0 keeps it open.
@export var auto_close_delay: float = 3.0
## +1 slides toward local +X, -1 toward local -X (the generator picks the solid side).
@export var slide_sign: float = 1.0
@export var leaf_path: NodePath = ^"Leaf/Panel"
## D40-TEXT wording of locked doors: &"classic" (security door / access token, classic chapters)
## or &"v2" (seal door / sigil, V2 levels; set by the V2 level generators).
@export var text_style: StringName = &"classic"

var is_open: bool = false
## 0 = closed, 1 = fully open.
var openness: float = 0.0
var _leaf: Node3D
var _leaf_closed: Vector3
var _close_timer: float = 0.0
var _trigger: Area3D


func _ready() -> void:
	add_to_group(&"door")
	add_to_group(&"interactable")
	_leaf = get_node_or_null(leaf_path) as Node3D
	if _leaf != null:
		_leaf_closed = _leaf.position
	_trigger = get_node_or_null("Trigger") as Area3D
	if _trigger != null:
		_trigger.body_entered.connect(_on_body_entered)
	# Audio hook (AUD-01): the bus has no door_closed / door_locked events, so the door asks the
	# AudioDirector for those cues directly.
	closed.connect(func() -> void: _play_cue(&"door_close"))
	access_denied.connect(func(_key: StringName) -> void: _play_cue(&"door_locked"))


func _play_cue(cue: StringName) -> void:
	var director := get_tree().get_first_node_in_group(&"audio_director")
	if director != null and director.has_method(&"play_cue"):
		director.call(&"play_cue", cue, global_position + Vector3(0, 1.5, 0))


func is_locked() -> bool:
	return required_key != &""


## Player interaction. Returns true when the door reacted (opened or reported a lock).
func interact(actor: Node) -> bool:
	if is_open:
		return false
	if is_locked():
		var keys: Dictionary = GameState.keys
		if not keys.get(required_key, false):
			access_denied.emit(required_key)
			if text_style == &"v2":
				GameState.notify(&"v2.door.denied", "Sealed: needs the {color} sigil", {"color": KeyToken.color_label.bind(required_key)})
			else:
				GameState.notify(&"door.denied", "Access denied: needs the {color} access token", {"color": KeyToken.color_label.bind(required_key)})
			return true
	open_door()
	return true


func interact_prompt() -> String:
	if is_open:
		return ""
	if not is_locked():
		return GameText.text("prompt.open_door", "Open door", {})
	if text_style == &"v2":
		return GameText.text("v2.prompt.open_locked", "Open the {color} seal door", {"color": _key_label()})
	return GameText.text("prompt.open_locked", "Open the {color} security door", {"color": _key_label()})


func _key_label() -> String:
	return KeyToken.color_label(required_key)


func open_door() -> void:
	if is_open:
		return
	is_open = true
	_close_timer = auto_close_delay
	CombatEvents.door_opened.emit(self)
	opened.emit()


func close_door() -> void:
	if not is_open:
		return
	is_open = false
	closed.emit()


func _on_body_entered(body: Node) -> void:
	# Enemies open unlocked doors on their way; players use interact.
	if not is_open and not is_locked() and body.is_in_group(&"enemy"):
		open_door()


func _doorway_occupied() -> bool:
	return _trigger != null and _trigger.has_overlapping_bodies()


func _physics_process(delta: float) -> void:
	if is_open and auto_close_delay > 0.0 and openness >= 1.0:
		if _doorway_occupied():
			_close_timer = auto_close_delay
		else:
			_close_timer -= delta
			if _close_timer <= 0.0:
				close_door()
	var target: float = 1.0 if is_open else 0.0
	if is_equal_approx(openness, target):
		return
	if not is_open and _doorway_occupied():
		# Never crush anyone: reopen while the doorway is occupied.
		is_open = true
		_close_timer = auto_close_delay
		return
	openness = move_toward(openness, target, delta / maxf(open_time, 0.01))
	if _leaf != null:
		_leaf.position = _leaf_closed + Vector3(open_distance * slide_sign * _ease(openness), 0.0, 0.0)


func _ease(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)
