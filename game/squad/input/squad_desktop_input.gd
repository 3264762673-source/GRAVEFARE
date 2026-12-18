extends Node
## Keyboard and mouse input for the player's SquadHero. Writes `hero.intent` only while
## hero.input_owner is &"desktop"; touch, BotBrain and scripts take over by changing input_owner.
## Pointer lock: the first click captures the mouse and does not attack; Esc ("pause", handled by
## the game root) releases it. Look deltas go to intent.look; the hero turns its view and the
## shoulder camera follows hero.view_yaw / view_pitch. The crosshair point comes from `camera`
## (any node with aim_point() -> Vector3), else the hero falls back to its view direction.

## Radians of turn per pixel of mouse motion.
@export var mouse_sensitivity: float = 0.0024
## The hero to drive. Empty: the parent node.
@export var hero_path: NodePath
## Shoulder camera with aim_point(). Optional.
@export var camera_path: NodePath

var hero: SquadHero
var camera: Node
## Set by the game root while a menu, pause, chat or settings blocks gameplay input.
var blocked: bool = false:
	set(value):
		if value and not blocked and _owns_raw():
			hero.intent.clear()
		blocked = value
## False after the capturing click; a held button must be released before attacking.
var _primary_armed: bool = true


func _ready() -> void:
	process_physics_priority = -10
	if hero == null:
		hero = (get_node_or_null(hero_path) if not hero_path.is_empty() else get_parent()) as SquadHero
	if camera == null and not camera_path.is_empty():
		camera = get_node_or_null(camera_path)


func bind(target: SquadHero, cam: Node = null) -> void:
	hero = target
	if cam != null:
		camera = cam


func _owns_raw() -> bool:
	return hero != null and is_instance_valid(hero) and hero.input_owner == &"desktop"


func _owns() -> bool:
	return _owns_raw() and not blocked


func _pointer_ready() -> bool:
	if DisplayServer.get_name() == "headless" or OS.has_feature("mobile"):
		return true
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if not _owns():
		return
	var intent: HeroIntent = hero.intent
	if event is InputEventMouseMotion:
		if _pointer_ready():
			intent.look += (event as InputEventMouseMotion).screen_relative * mouse_sensitivity
		return
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if not OS.has_feature("mobile") and DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			_primary_armed = false
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("sq_secondary"):
		intent.secondary_pressed = true
	elif event.is_action_pressed("sq_mobility"):
		intent.mobility_pressed = true
	elif event.is_action_pressed("sq_utility"):
		intent.utility_pressed = true
	elif event.is_action_pressed("sq_burst"):
		intent.burst_pressed = true
	elif event.is_action_pressed("jump"):
		intent.jump_pressed = true
	elif event.is_action_pressed("sq_interact"):
		intent.interact_pressed = true


func _physics_process(_delta: float) -> void:
	if not _owns():
		return
	var intent: HeroIntent = hero.intent
	intent.move = Input.get_vector("move_left", "move_right", "move_back", "move_forward")
	var held: bool = Input.is_action_pressed("fire")
	if not held:
		_primary_armed = true
	intent.primary = _pointer_ready() and held and _primary_armed
	intent.interact = Input.is_action_pressed("sq_interact")
	hero.aim_assist = false
	if camera != null and is_instance_valid(camera) and camera.has_method(&"aim_point"):
		intent.aim_point = camera.call(&"aim_point")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _owns_raw():
		hero.intent.clear()
