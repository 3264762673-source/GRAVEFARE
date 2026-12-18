extends Node3D
## A forty-eight place mechanical train register, readable even with the glow
## pass off. The last unlit window belongs to Seven. Its shutter is driven
## by the actual deck timer and closes again if the player steps away.

@onready var _windows: MultiMesh = $Windows.multimesh
@onready var _cog: Node3D = $Escapement
@onready var _needle: Node3D = $Needle
@onready var _left: Node3D = $WestWeight
@onready var _right: Node3D = $EastWeight
@onready var _stamp: Node3D = $Seal
var _first_count: float = 0.0
var _assisted: bool = false
var _ringing: bool = false
var _released: bool = false
var _brake_t: float = 0.0
var _progress: float = 0.0
var _previous: float = -1.0
var _seat: float = -1.0
var _drop_t: float = -1.0
var _orders: Node3D


func _ready() -> void:
	restore(false, false, false)


func restore(loaded: bool, assisted: bool, down: bool) -> void:
	finish_call()
	$Lift.stop()
	$Clasp.stop()
	$Weight.stop()
	_assisted = assisted
	_released = loaded
	_ringing = down
	_brake_t = 1.0 if assisted else 0.0
	_first_count = 1.0 if loaded else 0.0
	_drop_t = -1.0
	_previous = -1.0
	_seat = -1.0
	_windows.visible_instance_count = 47 if loaded else 0
	pose(assisted, loaded, 1.0 if down else 0.0, 0.0, false)
	set_process(false)


func roll_call(orders: Node3D) -> void:
	_orders = orders
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)


func finish_call() -> void:
	_orders = null
	process_mode = Node.PROCESS_MODE_INHERIT


func release() -> void:
	_assisted = true
	$Weight.play()
	set_process(true)


func land() -> void:
	$Clasp.play()


func drop() -> void:
	_drop_t = 0.0
	set_process(true)


func pose(assisted: bool, loaded: bool, progress: float, held: float, moving: bool) -> void:
	_assisted = assisted
	if loaded and not _released:
		_released = true
		_windows.visible_instance_count = 1
		set_process(true)
	if progress > 0.0 and not _ringing:
		_ringing = true
		$Lift.play()
	_progress = progress
	var amount: float = 1.0 if moving else held
	if not is_equal_approx(_seat, amount):
		_seat = amount
		_stamp.position.y = 5.97 - 1.08 * amount
	if moving and _windows.visible_instance_count != 48:
		_windows.visible_instance_count = 48
	if not is_equal_approx(progress, _previous):
		_sample()


func _process(delta: float) -> void:
	if _orders != null:
		# The film can hold for a line, rotate or skip. Only the glass
		# count follows this cue while the station simulation is paused.
		_first_count = clampf(_orders.elapsed * 0.51, 0.0, 1.0)
		_windows.visible_instance_count = 1 + floori(46.0 * _first_count)
		_sample()
		return
	if _assisted:
		_brake_t = minf(_brake_t + delta * 0.75, 1.0)
	if _released and _first_count < 1.0:
		_first_count = minf(_first_count + delta * 0.51, 1.0)
		_windows.visible_instance_count = 1 + floori(46.0 * _first_count)
	if _drop_t >= 0.0:
		_drop_t = minf(_drop_t + delta * 0.74, 1.0)
	_sample()
	set_process((_assisted and _brake_t < 1.0) or (_released and _first_count < 1.0)
			or (_drop_t >= 0.0 and _drop_t < 1.0))


func _sample() -> void:
	_previous = _progress
	var fall: float = smoothstep(0.0, 1.0, _drop_t)
	var opening: float = smoothstep(0.0, 1.0, _progress)
	var slack: float = smoothstep(0.0, 1.0, _brake_t)
	_left.position.y = -1.5 - slack * 1.8 - opening * 4.5 - fall * 1.1
	_right.position.y = -7.4 + opening * 5.5 + slack * 0.8 - fall * 2.5
	_needle.rotation.z = deg_to_rad(117.0 - 42.0 * _first_count - 75.0 * opening + fall * 21.0)
	_cog.rotation.z = deg_to_rad(12.0 * slack + 44.0 * _first_count + opening * 168.0 - fall * 26.0)
