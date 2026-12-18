extends Node3D
## Sync the visible assemblies to the physical ones. The scene owns no timers,
## colliders or objective flags. The phase signal also fires on checkpoint loads.

@onready var _mission: D54BelfryMission = $"../Mission"
@onready var _bridge: Node3D = $"../Belfry/Bridge"
@onready var _door: D54BelfryDoor = $"../Belfry/BackDoor"
@onready var _leaf: Node3D = $"../Belfry/BackDoor/Leaf"
@onready var _bell: D54BelfryBell = $"../Belfry/Bell"
@onready var _swing: Node3D = $"../Belfry/Bell/Swing"
@onready var _rails: MeshInstance3D = $Rails
@onready var _gate: Node3D = $Gate
@onready var _lip: Node3D = $Crown


func _ready() -> void:
	_mission.phase_changed.connect(_sync)
	_bridge.visibility_changed.connect(_bridge_visible)
	_door.visibility_changed.connect(_gate_visible)
	_sync(_mission.phase)


func _bridge_visible() -> void:
	_rails.visible = _bridge.visible


func _gate_visible() -> void:
	_gate.visible = _door.visible


func _power(mesh: MeshInstance3D, on: bool) -> void:
	var mat: ShaderMaterial = mesh.material_override as ShaderMaterial
	mat.set_shader_parameter(&"charge", 1.0 if on else 0.0)


func _sync(phase: StringName) -> void:
	var ready_relay: bool = phase == &"hold" or _mission.bell_rung
	_power(_rails, _mission.bridge_down)
	_power($Banks, _mission.bridge_down)
	_power($Choir, _mission.bell_rung)
	_power($Gate/Inlay, _door.unlocked)
	_power($Altar/Bezel, ready_relay)
	$Gate/Seal.call(&"set_powered", _door.unlocked)
	$Altar/Dial.call(&"set_powered", ready_relay)
	_lip.visible = _mission.bell_rung
	_bridge_visible()
	_gate_visible()
	_sync_transforms()
	set_process(phase in [&"bridge", &"exit"] or _bell.is_swinging())


func _sync_transforms() -> void:
	_rails.global_transform = _bridge.global_transform
	_gate.global_transform = _leaf.global_transform
	if _lip.visible:
		_lip.global_transform = _swing.global_transform


func _process(_delta: float) -> void:
	_sync_transforms()
	if _mission.phase != &"bridge" and not _bell.is_swinging() and (not _door.unlocked or _door.is_open()):
		set_process(false)
