extends Node

## Example server rules. The SDK owns entity replication and retirement.
const Model := preload("player_model.gd")
const GameWaveExampleDoorModel := preload("door_model.gd")
const BOT := preload("Bot.tscn")
const DOOR := preload("Door.tscn")
var server: SessionServer
var _bot: EntityRef
var _door: EntityRef
var _elapsed := 0.0
var _next_door_time := 4.0
var _running := false

func start(authority: SessionServer) -> void:
	server = authority
	_running = true
	var bot_state := Model.State.new()
	bot_state.position = Vector3(0.0, 1.0, -6.0)
	var bot := await server.spawn("main", BOT, bot_state).wait_for_result()
	if not _running:
		return
	if not bot.ok:
		_report(bot)
		return
	_bot = bot.entity
	var door_state := GameWaveExampleDoorModel.State.new()
	door_state.position = Vector3(4.0, 1.2, -4.0)
	var door := await server.spawn("main", DOOR, door_state).wait_for_result()
	if not _running:
		return
	if not door.ok:
		_report(door)
		return
	_door = door.entity
	print("SIMULATION_ENTITIES_READY")

func _physics_process(delta: float) -> void:
	if not _running or not is_instance_valid(server):
		return
	_elapsed += delta
	if _bot != null:
		var controls := Model.Controls.new()
		controls.strafe = 0.4 if fmod(_elapsed, 6.0) < 3.0 else -0.4
		var error := server.set_controls(_bot, controls)
		if error != OK and error != ERR_UNAVAILABLE:
			push_warning("Bot controls rejected: %d" % error)
	if _door != null and _elapsed >= _next_door_time:
		_next_door_time += 4.0
		var state := server.entity_state(_door) as GameWaveExampleDoorModel.State
		if state != null:
			_set_door(not state.open)

func _set_door(open: bool) -> void:
	var command := GameWaveExampleDoorModel.SetOpen.new()
	command.open = open
	var result := await server.command(_door, command).wait_for_result()
	if not _running:
		return
	if not result.ok:
		_report(result)

func stop() -> void:
	_running = false
	_bot = null
	_door = null

func _exit_tree() -> void:
	stop()

func _report(result: EntityResult) -> void:
	push_error(result.code + ": " + result.message())
