class_name FxLaserAxeFX
extends Node3D
## FX-03 laser-axe presentation. Drivers (CombatEvents through EffectsDirector):
##   overclock_started / overclock_ended -> blade unfolds / folds (shared blade material `deploy`)
##   melee_swung(&"laser_axe")           -> wide fan trail in front of the camera + blade boost
##   hit_landed(info) with weapon_id == &"laser_axe" -> energy burst at info.position
## Blood/gibs for laser-axe hits stay with FX-01. Presentation only.

const BURST_SCENE := preload("res://effects/laser_axe/EnergyBurst.tscn")
const FAN_SCENE := preload("res://effects/laser_axe/SwingFan.tscn")

## The material assigned to WPN-LASERAXE Model/BladeEnergy (shared; one laser axe exists).
@export var blade_material: ShaderMaterial
@export_range(0.05, 1.5, 0.01) var deploy_time: float = 0.28
@export_range(0.05, 1.0, 0.01) var retract_time: float = 0.18
## Seconds the fan takes to sweep across its arc.
@export_range(0.05, 1.0, 0.01) var sweep_time: float = 0.2
## Swing fan radius, metres (design: 3 m sweep).
@export_range(0.5, 6.0, 0.1) var fan_radius: float = 3.0
@export_range(10.0, 270.0, 1.0) var fan_degrees: float = 150.0
## Fan height below the eye and roll (degrees) for a diagonal swing.
@export_range(0.0, 1.5, 0.01) var fan_drop: float = 0.25
@export_range(-45.0, 45.0, 1.0) var fan_roll: float = -14.0
@export_range(1, 8) var burst_pool: int = 6
@export_range(1, 4) var fan_pool: int = 2
@export var hit_weapon_id: StringName = &"laser_axe"

var _director: Node = null
var _bursts: Array[Node3D] = []
var _burst_next: int = 0
var _fans: Array[Node3D] = []
var _fan_next: int = 0
var _deploy: float = 1.0
var _deploy_target: float = 1.0
var _boost: float = 0.0
var _swing_side: float = 1.0
var _stats := {"swings": 0, "bursts": 0, "deploys": 0, "retracts": 0}


func _ready() -> void:
	for k in burst_pool:
		var b := BURST_SCENE.instantiate() as Node3D
		b.name = "Burst%d" % k
		add_child(b)
		_bursts.append(b)
	for k in fan_pool:
		var f := FAN_SCENE.instantiate() as Node3D
		f.name = "Fan%d" % k
		add_child(f)
		_fans.append(f)
	add_to_group(&"effects_module")
	var director: Node = get_tree().get_first_node_in_group(&"effects_director")
	if director != null:
		effects_director_ready(director)


func effects_director_ready(director: Node) -> void:
	if _director == director:
		return
	_director = director
	director.call(&"register_handler", &"melee_swung", _on_melee_swung)
	director.call(&"register_handler", &"hit_landed", _on_hit_landed)
	director.call(&"register_handler", &"overclock_started", _on_overclock_started)
	director.call(&"register_handler", &"overclock_ended", _on_overclock_ended)
	director.connect(&"cleared", clear)
	var active: bool = bool(director.get(&"overclock_active"))
	set_deployed(active, true)


## Unfolds (true) or folds (false) the blade; instant skips the animation.
func set_deployed(on: bool, instant: bool = false) -> void:
	_deploy_target = 1.0 if on else 0.0
	if instant:
		_deploy = _deploy_target
	_apply_blade()


## Plays the swing fan from the current camera (or `from` when given).
func play_swing(from: Transform3D = Transform3D(), use_from: bool = false) -> void:
	var xf := from
	if not use_from:
		var cam := get_viewport().get_camera_3d()
		if cam == null:
			return
		xf = cam.global_transform
	var yaw_basis := Basis(Vector3.UP, xf.basis.get_euler().y)
	var origin := xf.origin - Vector3.UP * fan_drop
	var roll := Basis(Vector3.FORWARD, deg_to_rad(fan_roll * _swing_side))
	var fan := _fans[_fan_next]
	_fan_next = (_fan_next + 1) % _fans.size()
	fan.call(&"play", Transform3D(yaw_basis * roll, origin), fan_radius, fan_degrees, sweep_time, _swing_side)
	_swing_side = -_swing_side
	_boost = 1.0
	_stats["swings"] = int(_stats["swings"]) + 1


## Energy burst at a hit position; `direction` is the attack direction.
func play_burst(pos: Vector3, direction: Vector3) -> void:
	var b := _bursts[_burst_next]
	_burst_next = (_burst_next + 1) % _bursts.size()
	b.call(&"play", pos, direction)
	_stats["bursts"] = int(_stats["bursts"]) + 1


func clear() -> void:
	for b: Node3D in _bursts:
		b.call(&"stop")
	for f: Node3D in _fans:
		f.call(&"stop")
	_boost = 0.0
	_apply_blade()


func stats() -> Dictionary:
	var d := _stats.duplicate()
	d["deploy"] = _deploy
	return d


func _on_melee_swung(weapon_id: StringName) -> void:
	if weapon_id == hit_weapon_id:
		play_swing()


func _on_hit_landed(info: Object) -> void:
	if info == null or StringName(info.get(&"weapon_id")) != hit_weapon_id:
		return
	play_burst(info.get(&"position"), info.get(&"direction"))


func _on_overclock_started() -> void:
	_stats["deploys"] = int(_stats["deploys"]) + 1
	_deploy = 0.0
	set_deployed(true)


func _on_overclock_ended() -> void:
	_stats["retracts"] = int(_stats["retracts"]) + 1
	set_deployed(false)


func _process(delta: float) -> void:
	var changed := false
	if _deploy != _deploy_target:
		var rate := 1.0 / (deploy_time if _deploy_target > _deploy else retract_time)
		_deploy = move_toward(_deploy, _deploy_target, rate * delta)
		changed = true
	if _boost > 0.0:
		_boost = maxf(0.0, _boost - delta * 3.0)
		changed = true
	if changed:
		_apply_blade()


func _apply_blade() -> void:
	if blade_material == null:
		return
	# Ease-out unfold with a small overshoot flash at the end.
	var t := _deploy
	var eased := 1.0 - pow(1.0 - t, 3.0)
	blade_material.set_shader_parameter(&"deploy", eased)
	blade_material.set_shader_parameter(&"boost", _boost * 0.8 + (0.6 if t > 0.0 and t < 1.0 else 0.0))
