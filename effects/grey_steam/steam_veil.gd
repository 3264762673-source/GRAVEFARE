extends Node3D
## Presentation only. The inherited mission still owns damage, valve pressure,
## navigation links, the steam light and the cooling/door sequence.
##
## Shader animation follows the authored movie clock during a cut. Reading that
## clock instead of shader TIME also freezes a valve burst on a device rotation.

@export_range(28.0, 48.0, 0.5) var full_range: float = 43.0
@export_range(0.2, 1.0, 0.05) var deck_visibility: float = 0.35

var _replaced: Array[CPUParticles3D] = []
var _tier: StringName = &"high"
var _elapsed: float = 0.0
var _cut_elapsed: float = 0.0
var _release: float = -1.0
var _valve_time: Array[float] = [-1.0, -1.0]

@onready var _mission: D54FoundryCutMission = $"../Mission"
@onready var _orders: Node = $"../Orders"
@onready var _floor: MeshInstance3D = $Grates
@onready var _jets: MeshInstance3D = $Vents
@onready var _mist: MeshInstance3D = $Eddies
@onready var _purge: MeshInstance3D = $Purge
@onready var _spray: MeshInstance3D = $Spray
@onready var _embers: MeshInstance3D = $Cinders
@onready var _valves: Array[Node3D] = [$"../Machines/Valve_high", $"../Machines/Valve_low"]
@onready var _seals: Array[MeshInstance3D] = [$High, $Low]
@onready var _grating: ShaderMaterial = _floor.material_override


func _ready() -> void:
	# Hide only local emitter instances. Their shared meshes and materials stay
	# untouched, and the source mission can still call restart() on each one.
	for child: Node in _mission.steam_wall.get_children():
		if child is CPUParticles3D:
			_replace(child as CPUParticles3D)
	_replace(_mission.core_plume)
	for i in _valves.size():
		_replace(_valves[i].get_node("Steam") as CPUParticles3D)
		_seals[i].global_transform = _valves[i].global_transform
		if _valves[i].opened:
			_valve_time[i] = 2.0
	if not _mission.steam_on:
		_release = 1.5
	var director: EffectsDirector = EffectsDirector.find(self)
	if director != null:
		director.quality_changed.connect(_quality)
		_tier = director.quality_level
	_present()


func _process(delta: float) -> void:
	var step: float = delta
	if _orders.active:
		var cut: float = _orders.elapsed
		step = maxf(0.0, cut - _cut_elapsed)
		_cut_elapsed = cut
	else:
		_cut_elapsed = 0.0
		if get_tree().paused:
			return
	_elapsed += step
	_release = -1.0 if _mission.steam_on else minf(1.5, maxf(_release, 0.0) + step)
	for i in _valves.size():
		if not _valves[i].opened:
			_valve_time[i] = -1.0
		else:
			_valve_time[i] = minf(2.0, maxf(0.0, _valve_time[i]) + step)
	_present()


func _exit_tree() -> void:
	for emitter: CPUParticles3D in _replaced:
		if is_instance_valid(emitter):
			emitter.show()
	_replaced.clear()


func _replace(source: CPUParticles3D) -> void:
	if source.visible:
		source.hide()
		_replaced.append(source)


func _quality(tier: StringName, _budget: float) -> void:
	_tier = tier
	_present()


func _present() -> void:
	var eye: Camera3D = get_viewport().get_camera_3d()
	var probe: Vector3 = eye.global_position if eye != null else global_position
	# Keep the primary hazard legible all the way from the entry platform.
	# The second layer and the droplets are separate draws, removed on low.
	var far: float = full_range
	if _tier == &"low":
		far = maxf(28.0, full_range - 11.0)
	elif _tier == &"medium":
		far = maxf(31.0, full_range - 6.0)
	var local: Vector3 = to_local(probe)
	var line: Vector3 = Vector3(clampf(local.x, 0.0, 32.0), 1.8, 27.5)
	var dist: float = line.distance_to(local)
	var tower: float = local.distance_to(Vector3(18.0, 5.7, 19.5))
	var quench: float = -1.0
	if _mission.core_state == &"cooling":
		quench = _mission._core_t
	elif _mission.core_state != &"hot":
		quench = 5.0
	var state: Vector4 = Vector4(_elapsed, _release, quench, far)
	var steam: bool = _mission.steam_on or _release < 1.47
	var gain: float = 1.0
	if _orders.active and _orders.index in [20, 22]:
		gain = deck_visibility
	_floor.visible = dist < far + 4.0
	if _floor.visible:
		_grating.set_shader_parameter(&"state", Vector2(_elapsed, float(_mission.steam_on)))
	_draw_layer(_jets, steam and dist < far + 1.0, state, gain)
	_draw_layer(_mist, _tier == &"high" and steam and dist < far + 1.0, state, gain)
	_draw_layer(_purge, quench >= 0.0 and quench < 4.66 and tower < far + 6.0, state)
	_draw_layer(
			_spray,
			_tier != &"low" and quench >= 0.0 and quench < 3.6 and tower < far + 6.0,
			state
	)
	_draw_layer(_embers, _tier != &"low" and quench < 1.28 and tower < far + 2.0, state)
	for i in _valves.size():
		var age: float = _valve_time[i]
		state.z = age
		var near: bool = probe.distance_to(_valves[i].global_position) < far + 2.0
		_draw_layer(_seals[i], age >= 0.0 and age < 1.96 and near, state)


func _draw_layer(
		mesh: MeshInstance3D,
		show_layer: bool,
		state: Vector4,
		gain: float = -1.0
) -> void:
	mesh.visible = show_layer
	if not show_layer:
		return
	var shader: ShaderMaterial = mesh.material_override as ShaderMaterial
	shader.set_shader_parameter(&"state", state)
	if gain >= 0.0:
		shader.set_shader_parameter(&"gain", gain)
