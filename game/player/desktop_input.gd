extends Node
## Keyboard and mouse input layer. Writes the parent FpsPlayer's intent only while the player's
## input_owner is &"desktop"; scripts and touch controls take over by changing input_owner.

## Radians of turn per pixel of mouse motion.
@export var mouse_sensitivity: float = 0.0024

var player: Node
## Set by the game root while a menu or pause blocks gameplay input.
var blocked: bool = false:
	set(value):
		blocked = value
		if value:
			_release_trigger()
## False after the click that captures the pointer; a held button must be released before firing.
var _fire_armed: bool = true


func _release_trigger() -> void:
	if not _owns_desktop_field():
		return
	_fire_armed = false
	player.intent.clear()
	player.weapons.clear_field_requests()


func _owns_desktop_field() -> bool:
	return is_instance_valid(player) and player.field_mode and player.input_owner == &"desktop"


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _owns_desktop_field():
		_release_trigger()
		if not OS.has_feature("mobile"):
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func needs_capture() -> bool:
	return _owns() and _owns_desktop_field() and not _pointer_ready()


func _ready() -> void:
	player = get_parent()
	process_physics_priority = -10


func _owns() -> bool:
	return player != null and player.input_owner == &"desktop" and not blocked


## Fire only while the pointer is captured. The click that captures the mouse must not shoot
## (Input.is_action_pressed polls the global button state even though _unhandled_input returned).
func _pointer_ready() -> bool:
	if DisplayServer.get_name() == "headless" or OS.has_feature("mobile"):
		return true
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if not _owns():
		return
	# The browser may deliver the first finger's mouse echo before the pad
	# takes ownership. Only a physical mouse may capture or steer the view.
	if player.field_mode and event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var intent: PlayerIntent = player.intent
	if event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var motion: Vector2 = (event as InputEventMouseMotion).screen_relative
			if player.has_method(&"apply_look_delta"):
				player.call(&"apply_look_delta", motion * mouse_sensitivity)
			else:
				intent.look += motion * mouse_sensitivity
		return
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		# The first click only captures the pointer so it never fires by accident.
		if not OS.has_feature("mobile") and DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			_fire_armed = false
			get_viewport().set_input_as_handled()
			return
	# V2 missions (player.defence_enabled): Q blocks/parries and Space dodges; the same keys keep
	# kick and jump in classic chapters, so one press never reaches both actions.
	var defence := _defence()
	if defence and (event.is_action("kick") or event.is_action("jump") or event.is_action("block")):
		if event.is_action_pressed("dodge"):
			intent.dodge = true
		return
	if player.field_mode and event.is_action("aim"):
		# Consume only eligible edges. Polling a held button would reopen
		# the sight on resume or immediately after a weapon switch.
		if event.is_action_pressed("aim") and _pointer_ready():
			player.field_aim_edge(true)
		elif event.is_action_released("aim"):
			player.field_aim_edge(false)
		return
	if event.is_action_pressed("fire"):
		if not _pointer_ready():
			return
		_fire_armed = true
		intent.fire_pressed = true
	elif event.is_action_pressed("jump"):
		intent.jump = true
	elif event.is_action_pressed("reload"):
		intent.reload = true
	elif event.is_action_pressed("melee"):
		intent.melee = true
	elif event.is_action_pressed("kick"):
		intent.kick = true
	elif event.is_action_pressed("interact"):
		intent.interact = true
	elif event.is_action_pressed("overclock"):
		intent.overclock = true
	elif event.is_action_pressed("weapon_1"):
		intent.weapon_slot = 1
	elif event.is_action_pressed("weapon_2"):
		intent.weapon_slot = 2
	elif event.is_action_pressed("weapon_3"):
		intent.weapon_slot = 3
	elif event.is_action_pressed("weapon_4"):
		intent.weapon_slot = 4
	elif event.is_action_pressed("weapon_5"):
		intent.weapon_slot = 5
	elif event.is_action_pressed("weapon_6"):
		intent.weapon_slot = 6
	elif event.is_action_pressed("weapon_next"):
		intent.weapon_cycle = 1
	elif event.is_action_pressed("weapon_prev"):
		intent.weapon_cycle = -1


func _physics_process(_delta: float) -> void:
	if not _owns():
		return
	var intent: PlayerIntent = player.intent
	intent.move = Input.get_vector("move_left", "move_right", "move_back", "move_forward")
	intent.sprint = Input.is_action_pressed("sprint")
	intent.block = _defence() and not player.field_mode and Input.is_action_pressed("block")
	var fire_held := Input.is_action_pressed("fire")
	if not fire_held:
		_fire_armed = true
	intent.fire = _pointer_ready() and fire_held and _fire_armed
	if not player.field_mode:
		intent.aim = Input.is_action_pressed("aim")
	elif not _pointer_ready() or (not player.aim_toggle and Input.is_action_just_released("aim")):
		intent.aim = false


func _defence() -> bool:
	return player != null and bool(player.get(&"defence_enabled"))
