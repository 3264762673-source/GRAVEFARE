extends Node3D
## The valve slams, pressure vents, then the train falls silent. A presentation
## track only. The mission owns the pause, the checkpoint and the decision.

signal finished
signal strike

@export_range(0.0, 0.04, 0.001) var kick_metres: float = 0.022
@export_range(0, 64) var pulse_ms: int = 36
@onready var jets: Node3D = $FoundrySurge

var _eye: Camera3D
var _origin: Vector2
var _weight: float
var _pulse: bool
var _side: float
var _spent: bool = false
var _playing: bool = false
var _secondary: bool = false


func _ready() -> void:
	set_process(false)
	jets.impulse.connect(_strike)
	jets.finished.connect(_finish)


func play_once(operator: Node3D, valve: Node3D, door: Node3D, high: bool, settings: GameSettings) -> void:
	if _spent:
		return
	_spent = true
	_playing = true
	_weight = settings.camera_strength
	_pulse = settings.vibration
	_side = -1.0 if high else 1.0
	_eye = get_viewport().get_camera_3d()
	if is_instance_valid(_eye):
		_origin = Vector2(_eye.h_offset, _eye.v_offset)
	$Detent.play()
	jets.begin(operator, valve, door, high)
	set_process(true)
	await finished


func _strike() -> void:
	$Anvil.play()
	if _pulse and pulse_ms > 0 and OS.has_feature("mobile"):
		Input.vibrate_handheld(pulse_ms, 0.62)
	strike.emit()


func _process(_delta: float) -> void:
	# Use the same clock as the jets instead of a second timer. This never
	# steers the player or moves the aiming ray saved for the next frame.
	var t: float = jets.elapsed
	if not _secondary and t >= 0.31:
		_secondary = true
		$Bleed.play()
		$Scale.play()
	if not is_instance_valid(_eye) or _weight <= 0.0:
		return
	var dt: float = maxf(t - 0.12, 0.0)
	var amount: float = _weight * kick_metres * exp(-dt * 9.4)
	_eye.h_offset = _origin.x + _side * amount * 0.46 * sin(40.0 * dt)
	_eye.v_offset = _origin.y - amount * sin(29.0 * dt)


func _restore_eye() -> void:
	if is_instance_valid(_eye):
		_eye.h_offset = _origin.x
		_eye.v_offset = _origin.y
	_eye = null


func _finish() -> void:
	if not _playing:
		return
	_playing = false
	set_process(false)
	_restore_eye()
	for voice: AudioStreamPlayer in [$Detent, $Anvil, $Bleed, $Scale]:
		voice.stop()
	finished.emit()


func _exit_tree() -> void:
	_restore_eye()
