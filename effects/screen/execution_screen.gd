class_name ExecutionScreen
extends CanvasLayer
## Execution grade (FX-02): on CombatEvents.execution_started, 0.6 s (real time) of dark vignette
## and stronger colour. Layer 0: below the HUD.

@export var duration: float = 0.6
@export var attack_time: float = 0.08

var _t: float = 99.0
var _director: Node = null
var _last_ms: int = 0

@onready var _rect: ColorRect = $Effect
@onready var _mat: ShaderMaterial = _rect.material as ShaderMaterial


func _ready() -> void:
	_rect.visible = false
	_last_ms = Time.get_ticks_msec()
	add_to_group(&"effects_module")
	var dir_script: Script = load("res://effects/effects_director.gd") as Script
	var director: Node = dir_script.call(&"find", self) if dir_script != null else null
	if director != null:
		effects_director_ready(director)
	else:
		var bus: Node = get_node_or_null(^"/root/CombatEvents")
		if bus != null:
			bus.connect(&"execution_started", _on_execution_started)


func _exit_tree() -> void:
	if _director != null and is_instance_valid(_director):
		_director.call(&"unregister_owner", self)


func effects_director_ready(director: Node) -> void:
	if _director == director:
		return
	_director = director
	var bus: Node = get_node_or_null(^"/root/CombatEvents")
	if bus != null and bus.is_connected(&"execution_started", _on_execution_started):
		bus.disconnect(&"execution_started", _on_execution_started)
	director.call(&"register_handler", &"execution_started", _on_execution_started)
	director.connect(&"cleared", reset)


func _on_execution_started(_enemy: Node3D) -> void:
	play()


func play() -> void:
	_t = 0.0
	_rect.visible = true


func reset() -> void:
	_t = 99.0
	_rect.visible = false


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	var dt: float = minf(float(now - _last_ms) / 1000.0, 0.1)
	_last_ms = now
	if not _rect.visible or get_tree().paused:
		return
	_t += dt
	var a: float = 0.0
	if _t < attack_time:
		a = _t / attack_time
	elif _t < duration:
		a = 1.0 - smoothstep(attack_time, duration, _t)
	_mat.set_shader_parameter(&"amount", a)
	if _t >= duration:
		_rect.visible = false
