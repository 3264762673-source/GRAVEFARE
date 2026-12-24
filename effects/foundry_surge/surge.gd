extends Node3D
## A one-shot presentation at the second wheel. Owned and retired by the level.
## Clock, gravity and emitter transforms are independent of the paused simulation.
## The single pressure impulse is a cue for the parent, never an access decision.

signal impulse
signal finished

const DURATION: float = 1.36
const STRIKE: float = 0.12

@export_range(0.0, 2.5, 0.05) var spill_strength: float = 1.45
@export_range(8, 32, 2) var vapour_count: int = 12
@export_range(24, 144, 4) var filing_count: int = 96

var elapsed: float = 0.0
var _running: bool = false
var _struck: bool = false
var _last_tick: int = 0
var _direction: float = 1.0
var _strength: float = 1.0
var _pulse: Vector3

@onready var _light: OmniLight3D = $Bounce
@onready var _jets: MultiMeshInstance3D = $Bleed
@onready var _mist: MultiMeshInstance3D = $Wake
@onready var _chips: MultiMeshInstance3D = $Scale
@onready var _steam: ShaderMaterial = _jets.material_override
@onready var _wake: ShaderMaterial = _mist.material_override
@onready var _scale: ShaderMaterial = _chips.material_override


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	if not _running:
		return
	var now: int = Time.get_ticks_usec()
	var step: float = (
			delta / Engine.time_scale if Engine.time_scale > 0.0
			else (now - _last_tick) * 0.000001
	)
	_last_tick = now
	elapsed = minf(DURATION, elapsed + step)
	if elapsed >= DURATION:
		cancel()
		return
	_frame()
	if elapsed >= STRIKE and not _struck:
		_struck = true
		impulse.emit()


func begin(player: Node3D, valve: Node3D, door: Node3D, is_high: bool) -> void:
	if _running:
		return
	_running = true
	_struck = false
	elapsed = 0.0
	global_transform = valve.global_transform.orthonormalized()
	_direction = -1.0 if is_high else 1.0
	var director: EffectsDirector = EffectsDirector.find(self)
	var budget: float = clampf(director.budget_scale, 0.25, 1.0) if director != null else 1.0
	# Respect the same reduced-detail and flash choices as the weapon effects.
	var settings: Node = player.get_node_or_null(^"../GameSettings")
	var detail: bool = settings == null or settings.impact_detail
	_strength = clampf(settings.flash_strength, 0.0, 1.0) if settings != null else 1.0
	if not detail:
		budget = 0.25
		_strength = 0.0
	_chips.visible = _strength > 0.0
	_scale.set_shader_parameter(&"strength", _strength)
	_steam.set_shader_parameter(&"strength", _strength)
	_wake.set_shader_parameter(&"strength", _strength)
	_batch(_jets, 4)
	_batch(_mist, maxi(6, roundi(vapour_count * budget * 0.5) * 2))
	_batch(_chips, maxi(24, roundi(filing_count * budget * 0.25) * 4))
	# The operator can defend the rear during the last turn. A pressure front
	# rattles the loose scale around them even if both flanges are off-screen.
	# Sample the eye once, then let the entrained spray travel in world space.
	var eye: Camera3D = get_viewport().get_camera_3d()
	var frame: Transform3D = player.global_transform
	frame.origin += Vector3.UP * 1.64
	if is_instance_valid(eye):
		frame = eye.global_transform
	var local: Transform3D = global_transform.affine_inverse() * frame.orthonormalized()
	var to_valve: Vector3 = Vector3(0.0, 1.5, 0.25) - local.origin
	var side_wash: float = 1.0 - smoothstep(0.55, 0.89, -local.basis.z.dot(to_valve.normalized()))
	var drift: Vector3 = to_local(door.global_position)
	drift.y = 0.0
	for material: ShaderMaterial in [_wake, _scale]:
		material.set_shader_parameter(&"wake_origin", local.origin - local.basis.z * 1.16)
		material.set_shader_parameter(&"wake_right", local.basis.x)
		material.set_shader_parameter(&"wash", side_wash)
		material.set_shader_parameter(&"draft", drift.normalized())
	_frame()
	_last_tick = Time.get_ticks_usec()
	show()
	set_process(true)


func _batch(surface: MultiMeshInstance3D, count: int) -> void:
	var batch: MultiMesh = surface.multimesh
	if batch.instance_count == count:
		return
	batch.instance_count = count
	for i: int in count:
		batch.set_instance_transform(i, Transform3D.IDENTITY)


func _frame() -> void:
	var t: float = elapsed
	# A hard stop releases hot scale, then the return line carries a softer
	# cold reflection. The die-off leaves a stable, unlit wheel for the UI.
	var heat: float = smoothstep(0.01, STRIKE, t) * exp(-maxf(t - STRIKE, 0.0) * 10.3)
	var cold: float = smoothstep(0.19, 0.31, t) * (1.0 - smoothstep(0.31, 0.91, t))
	var transition: float = smoothstep(0.16, 0.32, t)
	_light.light_color = Color(1.0, 0.49, 0.15).lerp(Color(0.45, 0.78, 1.0), transition)
	_light.light_energy = (heat + 0.39 * cold) * spill_strength * _strength
	_light.visible = _light.light_energy > 0.005
	_pulse = Vector3(t, _direction, heat * _strength)
	_steam.set_shader_parameter(&"pulse", _pulse)
	_wake.set_shader_parameter(&"pulse", _pulse)
	_scale.set_shader_parameter(&"pulse", _pulse)


func cancel() -> void:
	if not _running:
		return
	_running = false
	set_process(false)
	_light.light_energy = 0.0
	hide()
	finished.emit()
