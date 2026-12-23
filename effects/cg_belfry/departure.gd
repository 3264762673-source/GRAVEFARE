extends Node3D
## Clearance follows the existing mission. The lamp is persistent, the
## clapper and the warm reflection only run on a fresh physical swing.
## The original bell remains the sole owner of the casting and its light.

# First contact with Casting.res from the original rod's top hinge.
const CONTACT_ANGLE := -0.463910
const CONTACT_TIME := 0.466666667
const PASSAGE_TIME := 3.28
const PIVOT := Vector3(0.0, -0.5865, 0.0)

@export var strike: AudioStream
@export var mission_path: NodePath = ^"../Mission"

@onready var _signal: ShaderMaterial = $Signal.material_override
@onready var _pool: MeshInstance3D = $Wash
@onready var _wash: ShaderMaterial = _pool.material_override
@onready var _mission: D54BelfryMission = get_node_or_null(mission_path) as D54BelfryMission
@onready var _quality: EffectsDirector = EffectsDirector.find(self)

var _bell: D54BelfryBell
var _rod: MeshInstance3D
var _ball: MeshInstance3D
var _toll: AudioStreamPlayer3D
var _rest_rod: Transform3D
var _rest_ball: Transform3D
var _cleared := false
var _struck := false
var _elapsed := 0.0
var _gain := 0.0


func _ready() -> void:
	set_process(false)
	if _mission == null:
		return
	_bell = _mission.bell as D54BelfryBell
	_rod = _bell.get_node("Swing/ClapperRod")
	_ball = _bell.get_node("Swing/ClapperBall")
	_toll = _bell.get_node("Toll")
	_rest_rod = _rod.transform
	_rest_ball = _ball.transform
	_mission.phase_changed.connect(_phase)
	visibility_changed.connect(_restore)
	_toll.finished.connect(_release_sound)
	_restore()


func _exit_tree() -> void:
	if is_instance_valid(_bell):
		_stop()
		_toll.finished.disconnect(_release_sound)
		visibility_changed.disconnect(_restore)
	if is_instance_valid(_mission):
		_mission.phase_changed.disconnect(_phase)
	request_ready()


func _restore() -> void:
	_stop()
	_indicate()


func _indicate() -> void:
	_cleared = _mission.bell_rung
	_signal.set_shader_parameter(&"clearance", _cleared)
	_wash.set_shader_parameter(&"clearance", _cleared)
	_pool.visible = _mission.bridge.call(&"is_open")


func _phase(next: StringName) -> void:
	var before: bool = _cleared
	_indicate()
	if not _cleared or next == &"done" or not _bell.is_swinging() or not is_visible_in_tree():
		_stop()
	elif not before and next == &"bell":
		_elapsed = 0.0
		_gain = _permitted()
		set_process(true)


func _permitted() -> float:
	if (
			_quality == null
			or _quality.quality_level == &"low"
			or not is_instance_valid(_mission.player)
	):
		return 0.0
	var settings: GameSettings = _mission.player.get_parent().get_node_or_null("GameSettings")
	if settings == null:
		return 0.0
	return settings.flash_strength * (1.0 if _quality.quality_level == &"high" else 0.66)


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= PASSAGE_TIME and _struck:
		set_process(false)
		_pose(0.0)
		_wash.set_shader_parameter(&"passage", Vector2.ZERO)
		return
	if _elapsed < CONTACT_TIME - 0.00001:
		var progress: float = _elapsed / CONTACT_TIME
		_pose(CONTACT_ANGLE * progress * (0.72 + 0.28 * progress))
	elif not _struck:
		# Clamp even a long frame to the first touching pose. The inherited
		# toll() was silent. Only this contact can attach and play the cue.
		_pose(CONTACT_ANGLE)
		_struck = true
		_toll.stream = strike
		_toll.play()
	else:
		var after: float = _elapsed - CONTACT_TIME
		var recoil: float = exp(-1.55 * after) * cos(5.16 * after)
		_pose(CONTACT_ANGLE * recoil * (1.0 - smoothstep(2.0, 2.75, after)))
	_gain = minf(_gain, _permitted())
	var tail: float = _gain * (1.0 - smoothstep(1.8, PASSAGE_TIME, _elapsed))
	_wash.set_shader_parameter(&"passage", Vector2(_elapsed, tail))


func _pose(angle: float) -> void:
	var hinge := Transform3D(Basis(Vector3.RIGHT, angle), PIVOT)
	hinge.origin -= hinge.basis * PIVOT
	_rod.transform = hinge * _rest_rod
	_ball.transform = hinge * _rest_ball


func _release_sound() -> void:
	_toll.stream = null


func _stop() -> void:
	set_process(false)
	_struck = false
	_elapsed = 0.0
	_wash.set_shader_parameter(&"passage", Vector2.ZERO)
	_pose(0.0)
	_toll.stop()
	_release_sound()
