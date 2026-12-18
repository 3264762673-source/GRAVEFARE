extends Node3D
## Presentation listens to the real swing and samples the current actor
## pose at the authored contact time. No synthetic hits or secondary input.

const Mechanism = preload("res://game/induction/yard/mechanism.gd")

@export var mission_path: NodePath = ^"../Mission"
## Leave empty for a fixed sign. A mission may reverse it on a phase change,
## including when a restored checkpoint starts on the return journey.
@export var return_flag: StringName = &""

var units: Array[Mechanism] = []
var _swing_id: StringName
var _pending: bool = false

@onready var _mission: Node = get_node(mission_path)


func _ready() -> void:
	for node: Node in get_children():
		if node is Mechanism:
			units.append(node)
	if return_flag != &"":
		_mission.phase_changed.connect(_route)
		_route()
	get_node("/root/CombatEvents").melee_swung.connect(_swing)


func _physics_process(dt: float) -> void:
	var actor: Node3D = _mission.player as Node3D
	if not is_instance_valid(actor) or not actor.alive:
		_pending = false
		return
	if _pending:
		var system: Node = actor.weapons
		var blade: Resource = system.current
		if not system.swinging or actor.locked or blade == null or blade.id != _swing_id:
			_pending = false
		elif blade.swing_time - system.swing_left >= blade.hit_time:
			_pending = false
			var aim: Vector3 = actor.forward_dir()
			for unit: Mechanism in units:
				unit.swipe(
						actor.global_position,
						aim,
						blade.melee_range,
						deg_to_rad(blade.melee_arc_degrees)
				)
	var observer: Vector3 = actor.global_position
	for unit: Mechanism in units:
		unit.advance(observer, dt)


func _route(_phase: StringName = &"") -> void:
	var reverse: bool = _mission.get(return_flag)
	for unit: Mechanism in units:
		if unit.kind == Mechanism.Kind.SEMAPHORE:
			unit.material_override.set_shader_parameter(&"reverse_signal", reverse)


func _swing(id: StringName) -> void:
	if not can_process() or not is_instance_valid(_mission.player):
		return
	_swing_id = id
	_pending = true
