extends RoomGame

var _running := false
var _remaining := 0.0
func start(run: RoomRun) -> void:
	_remaining = 30.0
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--round-seconds="): _remaining = maxf(0.5, float(argument.get_slice("=", 1)))
	_running = true
	print("ROOM_DEMO_STARTED " + run.id)
func _physics_process(delta: float) -> void:
	if not _running: return
	_remaining -= delta
	if _remaining <= 0.0:
		_running = false
		completed.emit(RoomOutcome.new("time_limit"))
func stop() -> void:
	_running = false
	super.stop()
