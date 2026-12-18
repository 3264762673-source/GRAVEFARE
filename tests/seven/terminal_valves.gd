extends "res://tests/induction/field_foundry_checkpoint.gd"
## Keep both real valve orders, route gates, checkpoint button and cooldown cut.
## Sample after frame processing so the shader and objective are compared on
## the same tick even when a cut just paused the tree in physics.

const Meter = preload("res://tests/seven/terminal_check.gd")

var _readers: Dictionary[StringName, MeshInstance3D] = {}
var _photos: Dictionary[String, bool] = {}


func _result_marker() -> String:
	return "TERMINAL_VALVES_RESULT"


func _journey() -> void:
	root.size = Vector2i(844, 390)
	Meter.configure(game, u, StringName(_arg("tier", "low")))
	for id: StringName in order:
		_readers[id] = Meter.acquire(mission.valves[id], u)
	u.check(_readers.high.mesh == _readers.low.mesh, "shared housing")
	u.check(
			_readers.high.material_override != _readers.low.material_override,
			"separate high and low memories"
	)
	await super._journey()


func _below_valve() -> void:
	await super._below_valve()
	await create_timer(0.0, true).timeout
	for id: StringName in order:
		Meter.state(_readers[id], Meter.State.STANDBY, u, "below_" + id)


func _at_valve(id: StringName) -> void:
	await super._at_valve(id)
	var valve: Node3D = mission.valves[id]
	var signal_id: Meter.State = Meter.State.AVAILABLE
	if valve.started:
		signal_id = Meter.State.STARTED
	elif id == &"high" and mission.shut_order.has(&"low") and not mission.second_route_reached():
		signal_id = Meter.State.STANDBY
	await _sample(id, signal_id, "approach_%s_%d" % [id, signal_id])


func _engage(id: StringName) -> void:
	await super._engage(id)
	await _sample(id, Meter.State.STARTED, "engaged_" + id)
	var other: StringName = order[1] if id == order[0] else order[0]
	var expected: Meter.State = Meter.State.STARTED if id == order[1] else Meter.State.STANDBY
	Meter.state(_readers[other], expected, u, "isolated_" + other)


func _teleport(pos: Vector3, look: Vector3) -> void:
	await super._teleport(pos, look)
	var id: StringName = mission.active_valve
	if id != &"" and mission.valves[id].paused:
		await _sample(id, Meter.State.STARTED, "range_exit_" + id)
		var saved: float = _readers[id].material_override.get_shader_parameter(&"progress")
		await u.frames(12)
		var now: float = _readers[id].material_override.get_shader_parameter(&"progress")
		u.check(saved == now and saved > 0.0, "stationary fill away from " + id)


func _turn(id: StringName, pause_test: bool) -> void:
	await super._turn(id, pause_test)
	await create_timer(0.0, true).timeout
	Meter.state(_readers[id], Meter.State.STARTED, u, "completed_" + id)
	u.check(_readers[id].material_override.get_shader_parameter(&"progress") == 1.0, "full at cut")


func _die_at_station(id: StringName) -> void:
	await super._die_at_station(id)
	await create_timer(0.0, true).timeout
	for station: StringName in order:
		var closed: bool = mission.shut_order.has(station)
		var expected: Meter.State = Meter.State.STARTED if closed else Meter.State.STANDBY
		Meter.state(_readers[station], expected, u, "restore_%s_%s" % [id, station])


func _sample(id: StringName, expected: Meter.State, label: String) -> void:
	await create_timer(0.0, true).timeout
	Meter.state(_readers[id], expected, u, label)
	if not _photos.has(label):
		_photos[label] = true
		await Meter.clean_photo(game, u, label)
		if label.begins_with("engaged_") and DisplayServer.get_name() != "headless":
			Meter.verify_latch(_readers[id], u, id)
