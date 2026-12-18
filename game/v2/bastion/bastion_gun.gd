class_name BastionGun
extends Node3D
## M3 battery gun (docs/design_v2.md §15.4 segment 4): a procedurally assembled heavy gun (base,
## turret, elevated barrel) that turns from its rest bearing out over the wall and fires once. The
## mission drives the set piece; this node only animates turret, recoil and the muzzle flash.

signal fired()

## Turret yaw at rest (barrel over the inner courtyard) and when firing (out toward the city, +X).
@export var rest_yaw: float = 1.1
@export var fire_yaw: float = -PI * 0.5
@export var turn_seconds: float = 1.1
@export var recoil_distance: float = 1.6
## D40-FX presentation: the muzzle flash decays over `flash_seconds` from `flash_energy` (the
## light) and `flash_scale` (the fireball mesh) instead of a hard 0.3 s full-strength block that
## washed out the whole plaza. `flash_range` bounds the lit area.
@export var flash_seconds: float = 0.22
@export var flash_energy: float = 4.5
@export var flash_range: float = 24.0
@export var flash_scale: float = 0.6

var turned: bool = false
var shots: int = 0
var _barrel_rest: Vector3

@onready var turret: Node3D = $Turret
@onready var barrel: Node3D = $Turret/Elevation/Barrel
@onready var muzzle: Marker3D = $Turret/Elevation/Barrel/Muzzle
@onready var flash: Node3D = $Turret/Elevation/Barrel/Muzzle/Flash
@onready var flash_light: OmniLight3D = $Turret/Elevation/Barrel/Muzzle/FlashLight


func _ready() -> void:
	_barrel_rest = barrel.position
	reset_gun()


func reset_gun() -> void:
	turret.rotation.y = rest_yaw
	barrel.position = _barrel_rest
	flash.visible = false
	flash_light.visible = false
	turned = false


## Swing the turret out over the wall; returns the tween (finished when aimed).
func turn_to_fire() -> Tween:
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(turret, "rotation:y", fire_yaw, turn_seconds)
	tween.tween_callback(func() -> void: turned = true)
	return tween


func fire() -> void:
	shots += 1
	flash.visible = true
	flash_light.visible = true
	flash_light.omni_range = flash_range
	flash_light.light_energy = flash_energy
	flash.scale = Vector3.ONE * flash_scale
	var tween := create_tween()
	tween.tween_property(barrel, "position", _barrel_rest + Vector3(0, 0, recoil_distance), 0.06)
	tween.tween_property(barrel, "position", _barrel_rest, 0.9).set_trans(Tween.TRANS_SINE)
	var fade := create_tween().set_parallel(true)
	fade.tween_property(flash_light, "light_energy", 0.0, flash_seconds).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	fade.tween_property(flash, "scale", Vector3.ONE * flash_scale * 1.5, flash_seconds).set_ease(Tween.EASE_OUT)
	var off := create_tween()
	off.tween_interval(flash_seconds)
	off.tween_callback(
			func() -> void:
				flash.visible = false
				flash_light.visible = false,
	)
	fired.emit()


func muzzle_position() -> Vector3:
	return muzzle.global_position


func aim_point() -> Vector3:
	return turret.global_position + Vector3(0, 3.0, 0)
