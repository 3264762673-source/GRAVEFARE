extends Node3D
## The six intake shutters follow the player's actual boarding hold.
## Rail joints sound once per six metres, even after a missed physics tick.

@onready var _pins: MultiMesh = $Pins.multimesh
var _filled: int = -1


func _ready() -> void:
	restore()


func restore() -> void:
	$RailReply.reset()
	for cue: AudioStreamPlayer3D in [$Joint, $Catch, $Drop, $Engage]:
		cue.stop()
	_filled = -1
	pose(false, 0.0, false)


func pose(loaded: bool, hold: float, running: bool) -> void:
	var filled: int = 6 if running else floori(hold * 6.0)
	if filled == _filled and loaded == $Seal.visible:
		return
	if _filled >= 0 and filled > _filled and not running:
		$Catch.pitch_scale = 0.77 + 0.035 * filled
		$Catch.play()
	_filled = filled
	_pins.visible_instance_count = filled
	$Seal.visible = loaded
	$Step.visible = not running


func depart() -> void:
	$Engage.play()
	$RailReply.depart()


func contact(section: int) -> void:
	if section > 0:
		$Joint.pitch_scale = 0.78 if section % 2 == 0 else 0.84
		$Joint.play()


func fall() -> void:
	$Drop.play()
