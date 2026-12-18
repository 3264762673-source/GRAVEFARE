extends Node3D
## 飞翼异种 presentation wrapper (XenoWingedModel.tscn). D40-WINGFIX: the body is the real
## V2-WINGED mesh split into Body / WingL / WingR (tools/build_v2_winged_parts.gd, no skeleton).
## Each wing's `Flap` node rotates in its hinge frame: rotation.z lifts the tip (both wings),
## rotation.y sweeps the wing back (WingL +, WingR -). `wing_angle()` is the flap angle in the
## old convention (negative = tips up). The body pitches with the flight mode through `Pose`.
## XenoWinged.tscn instances this scene as `Model`; the corpse instances it folded.

## &"glide" (slow flap), &"hover" (fast flap), &"dive" (wings swept back), &"ground" (folded).
@export var mode: StringName = &"glide"
@export var flapping: bool = true
@export var glide_rate: float = 1.6
@export var hover_rate: float = 3.4
@export var flap_amplitude: float = 0.5
## Resting wing angle (rad, negative = tips up) per mode.
@export var glide_bias: float = -0.08
@export var dive_angle: float = -0.3
@export var ground_angle: float = 0.45
## Wing sweep back (rad) per mode; the split wings stay closed at the hinge up to ~0.6 rad.
@export var dive_sweep: float = 0.6
@export var ground_sweep: float = 0.5
## Body pitch (rad, positive = nose down) per mode.
@export var glide_pitch: float = 0.0
@export var dive_pitch: float = 0.55
@export var ground_pitch: float = 0.0

var _phase: float = 0.0
var _angle: float = 0.0
var _sweep: float = 0.0
var _pitch: float = 0.0

@onready var _pose: Node3D = $Pose
@onready var _left: Node3D = $Pose/V2Winged/Model/WingL/Flap
@onready var _right: Node3D = $Pose/V2Winged/Model/WingR/Flap


func set_flight(next: StringName) -> void:
	mode = next


## Current wing angle (rad); checks read it to prove the wings move.
func wing_angle() -> float:
	return _angle


## Current wing sweep (rad, positive = swept back).
func wing_sweep() -> float:
	return _sweep


func _process(delta: float) -> void:
	var target := glide_bias
	var sweep := 0.0
	var pitch := glide_pitch
	if flapping:
		match mode:
			&"hover":
				_phase += delta * hover_rate * TAU
				target = glide_bias - flap_amplitude * sin(_phase)
			&"dive":
				target = dive_angle
				sweep = dive_sweep
				pitch = dive_pitch
			&"ground":
				target = ground_angle
				sweep = ground_sweep
				pitch = ground_pitch
			_:
				_phase += delta * glide_rate * TAU
				target = glide_bias - flap_amplitude * 0.7 * sin(_phase)
	else:
		target = ground_angle
		sweep = ground_sweep
		pitch = ground_pitch
	var follow := 1.0 if mode == &"hover" or mode == &"glide" else clampf(delta * 8.0, 0.0, 1.0)
	if not flapping:
		follow = 1.0
	_angle = lerpf(_angle, target, follow)
	var ease := clampf(delta * 8.0, 0.0, 1.0) if flapping else 1.0
	_sweep = lerpf(_sweep, sweep, ease)
	_pitch = lerpf(_pitch, pitch, ease)
	_left.rotation = Vector3(0.0, _sweep, -_angle)
	_right.rotation = Vector3(0.0, -_sweep, -_angle)
	_pose.rotation.x = -_pitch
