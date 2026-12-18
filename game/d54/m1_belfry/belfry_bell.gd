class_name D54BelfryBell
extends Node3D
## D54-M1 belfry bell (docs/execution/D54-M1.md). Dark bronze and still while the relay is down;
## `toll()` swings it on its headstock (decaying pendulum), plays the toll, lights the warm lamp and
## the bronze glow. `set_rung(true)` restores the lit, resting state without sound (checkpoint).

signal tolled()

@export var swing_degrees: float = 24.0
@export var swing_period: float = 2.2
@export var swing_decay: float = 0.18
@export var lit_energy: float = 2.6
@export var glow_energy: float = 0.9
@export var bronze: StandardMaterial3D

var rung: bool = false
var _t: float = -1.0

@onready var _swing: Node3D = $Swing
@onready var _light: OmniLight3D = get_node_or_null("BellLight") as OmniLight3D
@onready var _toll: AudioStreamPlayer3D = get_node_or_null("Toll") as AudioStreamPlayer3D


func _ready() -> void:
	add_to_group(&"d54_bell")
	set_process(false)
	set_rung(false)


func toll() -> void:
	rung = true
	_t = 0.0
	set_process(true)
	if _toll != null and _toll.stream != null and is_inside_tree():
		_toll.play()
	_apply_lit(true)
	tolled.emit()


## Resting state: lit when `value`, dark otherwise. No sound, no swing.
func set_rung(value: bool) -> void:
	rung = value
	_t = -1.0
	set_process(false)
	if _swing != null:
		_swing.rotation = Vector3.ZERO
	_apply_lit(value)


func swing_angle() -> float:
	return rad_to_deg(_swing.rotation.x) if _swing != null else 0.0


func is_swinging() -> bool:
	return _t >= 0.0


func aim_point() -> Vector3:
	return global_position + Vector3(0, -1.2, 0)


func _process(delta: float) -> void:
	_t += delta
	var amp := swing_degrees * exp(-swing_decay * _t)
	_swing.rotation.x = deg_to_rad(amp * sin(TAU * _t / maxf(swing_period, 0.1)))
	if amp < 0.4:
		_swing.rotation = Vector3.ZERO
		_t = -1.0
		set_process(false)


func _apply_lit(on: bool) -> void:
	if _light != null:
		_light.light_energy = lit_energy if on else 0.0
		_light.visible = on
	if bronze != null:
		bronze.emission_energy_multiplier = glow_energy if on else 0.0
