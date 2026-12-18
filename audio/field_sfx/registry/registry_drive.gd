extends Node3D
## Listen to actual car travel. A recall, either descent rate and the
## occupied ascent all use the same stops on the fixed rack.

const TOOTH_PITCH: Array[float] = [0.95, 1.04, 0.91, 1.01, 1.085]

@export_range(0.4, 1.0, 0.05) var stop_spacing: float = 0.5
@export_range(0.5, 2.0, 0.05) var full_speed: float = 1.4

var _bottom: float
var _previous: float
var _travel: float
var _closing: bool
var _held: bool
var _gain: float

@onready var _car: D54Mover = get_parent()
@onready var _mission: Node = $"../../../Mission"
@onready var _clutch: AudioStreamPlayer3D = $"../LiftSound"
@onready var _drum: AudioStreamPlayer3D = $Drum
@onready var _shoe: AudioStreamPlayer3D = $Dog
@onready var _berth: AudioStreamPlayer3D = $Berth


func _ready() -> void:
	_bottom = _car.open_global_transform().origin.y
	_previous = _height()
	_gain = _drum.volume_db
	_car.finished.connect(_docked)
	_mission.staging.connect(_stage)
	CombatEvents.player_died.connect(_stop.unbind(1))


func _physics_process(delta: float) -> void:
	var at: float = _height()
	var last: float = _previous
	_previous = at
	if not _car.is_moving():
		if _travel > 0.0:
			# Checkpoint snaps have no landing signal.
			_stop()
		elif _closing:
			_drum.volume_db -= 510.0 * delta
			if _drum.volume_db <= -58.0:
				_drum.stop()
				_closing = false
		return
	if not _can_hear():
		return
	var distance: float = absf(at - last)
	if distance > 0.15:
		_stop()
		return
	if distance < 0.00001:
		return
	var amount: float = clampf(distance / (delta * full_speed), 0.0, 1.0)
	_drum.pitch_scale = 0.705 + 0.47 * amount
	_drum.volume_db = _gain - 8.0 * (1.0 - amount)
	if _travel == 0.0:
		_closing = false
		_drum.play()
	_travel += distance
	var notch: int = roundi(at / stop_spacing)
	var previous: int = roundi(last / stop_spacing)
	if notch != previous:
		var tooth: int = mini(notch, previous)
		_shoe.pitch_scale = TOOTH_PITCH[posmod(tooth, TOOTH_PITCH.size())]
		_shoe.position.x = -absf(_shoe.position.x) if tooth % 2 else absf(_shoe.position.x)
		_shoe.play()


func _height() -> float:
	return _car.global_position.y - _bottom


func _stage(on: bool) -> void:
	_held = on
	if on:
		_stop()


func _stop() -> void:
	_travel = 0.0
	_closing = false
	_previous = _height()
	for voice: AudioStreamPlayer3D in [_clutch, _drum, _shoe, _berth]:
		voice.stop()


func _can_hear() -> bool:
	return not _held and is_instance_valid(_mission.player) and _mission.player.alive


func _docked() -> void:
	# Zero-time changes also emit finished. A real landing must have
	# traversed the shaft and been approaching this end on the last tick.
	var end: float = 0.0 if _car.is_open() else absf(_car.open_offset.y)
	if _travel < 0.15 or absf(_previous - end) > 0.15 or not _can_hear():
		_stop()
		return
	_travel = 0.0
	_closing = true
	_berth.pitch_scale = 0.94 if _car.is_open() else 1.015
	_berth.play()
