## Installed stock factory. Only visuals change; the game owns movement/collision.
extends CharacterProvider
const Geo = preload("res://addons/gamewave_sdk/character/appearance/providers/primitive_geometry.gd")
const MOTIONS := ["idle", "walk", "run", "jump", "fall", "land", "death"]
var _visual: Node3D
var _wheels: Array[Node3D] = []
var _action := "idle"
var _elapsed := 0.0
var _speed := 0.0

## Accepts only the optional [code]body_color[/code] parameter (six-digit hex string, default [code]668877[/code]) and builds the tank model.
## Returns [constant ERR_INVALID_PARAMETER] for unknown keys or an invalid color; otherwise [constant OK].
func configure(parameters: Dictionary) -> Error:
	for key: Variant in parameters:
		if key != "body_color": return ERR_INVALID_PARAMETER
	var color: Variant = parameters.get("body_color", "668877")
	if not color is String or color.length() != 6 or not color.is_valid_hex_number():
		return ERR_INVALID_PARAMETER
	if is_instance_valid(_visual):
		remove_child(_visual)
		_visual.queue_free()
	_wheels.clear()
	_visual = Node3D.new()
	add_child(_visual)
	var paint := Color(color)
	Geo.rounded_box(_visual, Vector3(0, .65, 0), Vector3(1.9, .65, 2.35), paint, .12)
	Geo.rounded_box(_visual, Vector3(0, 1.17, -.15), Vector3(1.15, .5, 1.1), paint.lightened(.12), .1)
	Geo.cylinder(_visual, Vector3(0, 1.45, -.28), .28, .08, paint.darkened(.1))
	Geo.rod(_visual, Vector3(0, 1.2, .38), Vector3(0, 1.2, 1.8), .12, paint.darkened(.2))
	Geo.rounded_box(_visual, Vector3(0, 1.2, 1.8), Vector3(.32, .28, .22), Color("34443e"))
	for side: float in [-1.0, 1.0]:
		Geo.rounded_box(_visual, Vector3(side * 1.0, .32, 0), Vector3(.42, .64, 2.6), Color("303a40"), .12)
		for i in 5:
			var wheel := Node3D.new()
			wheel.position = Vector3(side * 1.22, .32, -.96 + i * .48)
			_visual.add_child(wheel)
			var disc := Geo.cylinder(wheel, Vector3.ZERO, .22, .04, Color("718078"))
			disc.rotation.z = PI / 2
			Geo.box(wheel, Vector3(side * .025, 0, 0), Vector3(.02, .06, .3), Color("aab6a3"))
			_wheels.append(wheel)
		Geo.box(_visual, Vector3(side * .65, .72, 1.19), Vector3(.22, .12, .04), Color("fff0b4"))
	_elapsed = 0.0
	_apply_pose()
	return OK

## Returns whether [param action] is one of idle, walk, run, jump, fall, land, death.
func supports_motion(action: String) -> bool:
	return action in MOTIONS

## Selects the tank pose for [param action].
func play_motion(action: String) -> void:
	_action = action if supports_motion(action) else "idle"
	_elapsed = 0.0
	_apply_pose()

## Sets the travel speed (clamped to 0 or more) used for wheel animation.
func set_movement_speed(speed: float) -> void:
	_speed = maxf(0.0, speed)

## Sets the elapsed time of the current pose to [param seconds].
func seek_motion(seconds: float) -> void:
	_elapsed = maxf(0.0, seconds)
	_apply_pose()

func _process(delta: float) -> void:
	_elapsed += delta
	_apply_pose()

func _apply_pose() -> void:
	if not is_instance_valid(_visual): return
	_visual.rotation.z = smoothstep(0.0, .8, _elapsed) * PI / 2 if _action == "death" else 0.0
	_visual.position.y = .65 * smoothstep(0.0, .8, _elapsed) if _action == "death" else 0.0
	var rolling := _action in ["walk", "run"]
	for wheel in _wheels:
		wheel.rotation.x = -_elapsed * _speed / .22 if rolling else 0.0
