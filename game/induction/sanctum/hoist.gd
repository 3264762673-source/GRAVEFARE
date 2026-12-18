extends MeshInstance3D
## Read-only lift presentation. The paused insert winds the loose drums,
## then the real mover owns every centimetre of travel and the final lock.

@export_range(0.0, 3.14, 0.01) var windup_radians: float = 2.36
@export_range(0.05, 1.0, 0.01) var drum_radius: float = 0.45
@export_range(0.82, 0.99, 0.01) var windup_end: float = 0.93

@onready var _bridge: D54Mover = $"../../Belfry/Bridge"
@onready var _mission: D54BelfryMission = $"../../Mission"
@onready var _orders: Node = $"../../Orders"
@onready var _surface: ShaderMaterial = material_override as ShaderMaterial


func _ready() -> void:
	_mission.phase_changed.connect(_phase)
	_bridge.visibility_changed.connect(_match_visibility)
	_orders.finished.connect(_after_order)
	_match_visibility()
	_phase(_mission.phase)


func _match_visibility() -> void:
	visible = _bridge.visible


func _phase(next: StringName) -> void:
	set_process(next == &"bridge")
	_sample()


func _after_order() -> void:
	if _mission.phase == &"bridge":
		_sample()


func _process(_delta: float) -> void:
	_sample()


func _windup() -> float:
	if _mission.bridge_down:
		return 1.0
	if _mission.phase != &"bridge" or _orders.index != 5:
		return 0.0
	if not _orders.active:
		return 1.0
	var fraction: float = _orders.elapsed / _orders.seconds
	return smoothstep(_orders.CUT_TIME - 0.01, windup_end, fraction)


func _sample() -> void:
	# A synced AnimatableBody3D can report the previous physics pose on the
	# frame that emits finished. Resolve the exact endpoint before sleeping.
	var locked: bool = _mission.bridge_down
	var pose: Transform3D = _bridge.open_global_transform() if locked else _bridge.global_transform
	var lift: float = clampf(_bridge.open_offset.y + pose.origin.y - global_position.y, 0.0, _bridge.open_offset.y)
	var preload_turn: float = _windup()
	_surface.set_shader_parameter(&"deck_pose", global_transform.affine_inverse() * pose)
	_surface.set_shader_parameter(&"drum_angle", preload_turn * windup_radians + lift / drum_radius)
	_surface.set_shader_parameter(&"tension", preload_turn)
	_surface.set_shader_parameter(&"travel", _bridge.progress())
	_surface.set_shader_parameter(&"latched", locked)
