extends Node
## Touch input logic for the player's SquadHero: the HUD's touch controls (SQ-HUD owns their look
## and layout) call set_move / add_look / press / release; this node turns them into HeroIntent
## while hero.input_owner is &"touch". Adds touch aim assist (6-degree pull) and melee auto-facing.
## Actions: &"primary", &"secondary", &"mobility", &"utility", &"burst", &"jump", &"interact".

const AimAssist := preload("res://game/squad/input/squad_aim_assist.gd")

## Radians of turn per pixel of drag on the look area.
@export var look_sensitivity: float = 0.0045
@export var assist_cone_deg: float = 6.0
@export var assist_strength: float = 0.6
@export var hero_path: NodePath
@export var camera_path: NodePath

var hero: SquadHero
var camera: Node
var blocked: bool = false:
	set(value):
		if value and not blocked:
			reset()
		blocked = value

var _move: Vector2 = Vector2.ZERO
var _held: Dictionary = {}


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


## Stick vector: x right, y forward, length <= 1.
func set_move(v: Vector2) -> void:
	_move = v.normalized() * 0.5 if v.length() > 0.08 else Vector2.ZERO


## Look drag in screen pixels (x right, y down).
func add_look(d: Vector2) -> void:
	if _owns():
		hero.intent.look += d * look_sensitivity


func press(action: StringName) -> void:
	if not _owns():
		return
	_held[action] = true
	var intent: HeroIntent = hero.intent
	match action:
		&"secondary":
			intent.secondary_pressed = true
		&"mobility":
			intent.mobility_pressed = true
		&"utility":
			intent.utility_pressed = true
		&"burst":
			intent.burst_pressed = true
		&"jump":
			intent.jump_pressed = true
		&"interact":
			intent.interact_pressed = true


func release(action: StringName) -> void:
	_held.erase(action)


func is_held(action: StringName) -> bool:
	return _held.has(action)


## Release every finger (focus loss, app pause, control handover).
func reset() -> void:
	_move = Vector2.ZERO
	_held.clear()
	if hero != null and is_instance_valid(hero) and hero.input_owner == &"touch":
		hero.intent.clear()


func _owns() -> bool:
	return hero != null and is_instance_valid(hero) and hero.input_owner == &"touch" and not blocked


func _physics_process(_delta: float) -> void:
	if not _owns():
		return
	var intent: HeroIntent = hero.intent
	intent.move = _move
	intent.primary = _held.has(&"primary")
	intent.interact = _held.has(&"interact")
	hero.aim_assist = true
	if camera != null and is_instance_valid(camera) and camera.has_method(&"aim_point"):
		var aim: Vector3 = camera.call(&"aim_point")
		var origin: Vector3 = (camera as Node3D).global_position if camera is Node3D else hero.aim_origin()
		if camera.has_method(&"get_camera_3d"):
			var cam3d: Camera3D = camera.call(&"get_camera_3d") as Camera3D
			if cam3d != null:
				origin = cam3d.global_position
		intent.aim_point = AimAssist.assist(hero.get_tree(), hero.get_world_3d().direct_space_state, origin, aim, assist_cone_deg, 60.0, assist_strength)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		reset()
