extends Node
## The actual valve position is the clock. Only a checkpoint followed by its
## matching live order may play a pressure change. Restores emit none of these.

signal accent(cue: StringName, pitch: float, source: Vector3)

@export var exhaust: AudioStream
@export var elevator: AudioStream
@export var return_water: AudioStream
@onready var _mission: Node = $"../../Mission"
@onready var _orders: Node = $"../../Orders"
@onready var _turn: Control = $"../../Orders/HudLayer/Turn"
@onready var _wheel: AudioStreamPlayer3D = $Wheel
@onready var _water: AudioStreamPlayer3D = $Water
@onready var _seat: AudioStreamPlayer3D = $Seat

var _active: StringName
var _index: int = -1
var _waiting: int = -1
var _scene: int = -1
var _last_tick: int = -1


func _ready() -> void:
	set_physics_process(false)
	if not has_node("../../Machines/Valve_high"):
		return
	_mission.phase_changed.connect(_changed)
	_mission.checkpoint_reached.connect(_saved)
	_mission.deck.finished.connect(_locked.bind(22))
	_mission.core_door.finished.connect(_locked.bind(23))
	_orders.finished.connect(_end)
	_orders.dialogue_hold_changed.connect(_sync_hold)
	_turn.visibility_changed.connect(_sync_hold)
	CombatEvents.player_died.connect(_death)


func _changed(phase: StringName) -> void:
	if phase != &"valve":
		_active = &""
		_wheel.stop()
		if _waiting < 0:
			set_physics_process(false)
		return
	_active = _mission.active_valve
	_index = -1
	_waiting = -1
	_last_tick = -1
	set_physics_process(true)


func _saved(checkpoint: StringName) -> void:
	if _active == &"" or checkpoint != StringName("m2_valve_%s" % _active):
		return
	_waiting = 23 if _mission.shut_order.size() == 2 else (21 if _active == &"high" else 22)
	_wheel.stop()


func _physics_process(_delta: float) -> void:
	if _held() or not _mission.player.alive:
		return
	if _waiting >= 0:
		# The radio keeps the camera in the player's hands. In particular,
		# order 23 may start only after the access check has succeeded.
		if not get_tree().paused and _orders.index == _waiting:
			_pressure(_waiting)
		return
	if _active == &"" or _orders.active or get_tree().paused:
		_wheel.stop()
		return
	var valve: FoundryValve = _mission.valves[_active]
	if valve.paused or _mission.player.locked:
		_wheel.stop()
		return
	# Two detents per turn, three turns. Alternate the brighter and darker teeth.
	var tick: int = floori(valve.progress * 6.0)
	if tick <= _index or tick >= 6:
		return
	_index = tick
	var now: int = Time.get_ticks_msec()
	if _last_tick >= 0 and now - _last_tick < 95:
		return
	_last_tick = now
	_wheel.global_position = valve.aim_point()
	_wheel.pitch_scale = (1.09 if _active == &"high" else 0.85) + tick * 0.015 + (tick % 2) * 0.035
	_wheel.play()
	accent.emit(_active, _wheel.pitch_scale, _wheel.global_position)


func _pressure(shot: int) -> void:
	_waiting = -1
	_scene = shot
	var id: StringName = &""
	match shot:
		21:
			_water.stream = exhaust
			_water.global_position = _mission.steam_wall.global_position
			id = &"vent"
		22:
			_water.stream = elevator
			_water.global_position = _mission.deck.global_position
			id = &"lift"
		23:
			_water.stream = return_water
			_water.global_position = _mission.core_glow.global_position + Vector3.UP * 3.0
			id = &"quench"
	_water.play()
	accent.emit(id, 1.0, _water.global_position)
	set_physics_process(false)


func _locked(shot: int) -> void:
	if _scene != shot or _orders.index != shot or _held() or not _mission.player.alive:
		return
	_scene = -1
	var part: Node3D = _mission.deck if shot == 22 else _mission.core_door
	_seat.global_position = part.global_position
	_seat.pitch_scale = 0.82 if shot == 22 else 1.24
	_seat.play()
	accent.emit(&"deck" if shot == 22 else &"door", _seat.pitch_scale, _seat.global_position)


func _held() -> bool:
	# A rotation can end while a dialogue hold is still active.
	return _turn.visible or _orders.dialogue_held()


func _sync_hold() -> void:
	_wheel.stop()
	var hold: bool = _held()
	for voice: AudioStreamPlayer3D in [_water, _seat]:
		# In Godot 4.7 "playing" is false during a stream pause.
		if voice.playing or voice.stream_paused:
			voice.stream_paused = hold


func _end() -> void:
	_scene = -1
	_waiting = -1
	for voice: AudioStreamPlayer3D in [_water, _seat, _wheel]:
		voice.stop()
		voice.stream_paused = false


func _death(_reason: StringName) -> void:
	_active = &""
	set_physics_process(false)
	_end()
