extends SceneTree

const EXAMPLE := "res://examples/host_bridge/Main.tscn"

class Host extends Node:
	signal host_bridge_result(message: Dictionary)
	var supported := true
	var calls := 0
	var polls := 0
	var renewal_pending := false

	func host_bridge_capabilities() -> Dictionary:
		return {"extensions.host_api": 1, "extensions.host_events": 1} if supported else {}

	func host_bridge_call(request_id: String, operation: String, payload: Dictionary) -> int:
		var data: Dictionary
		match operation:
			"bridge.describe":
				data = {"operations": {"host.context": 1}, "events": {"host.session_renewed": 1}}
			"bridge.invoke":
				if payload != {"operation": "host.context", "version": 1, "arguments": {}}:
					return ERR_INVALID_PARAMETER
				calls += 1
				data = {"game_id": "fixture_game", "release_id": "fixture_release"}
			"bridge.events.poll":
				if payload != {"topics": {"host.session_renewed": 1}}:
					return ERR_INVALID_PARAMETER
				polls += 1
				var notifications: Array = []
				if renewal_pending:
					notifications.append({"name": "host.session_renewed", "version": 1, "payload": {}})
					renewal_pending = false
				data = {"notifications": notifications}
			_:
				return ERR_UNAVAILABLE
		host_bridge_result.emit.call_deferred({"request_id": request_id, "result": {"status": "ok", "data": data}})
		return OK

var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(value: bool, label: String) -> void:
	if not value:
		failures += 1
		print("FAIL: ", label)

func _wait_for(condition: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 4000
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return condition.call()

func _run() -> void:
	if not ResourceLoader.exists(EXAMPLE):
		_check(false, "the generated project ships the Host Bridge example")
		quit(failures)
		return
	var example := load(EXAMPLE) as PackedScene
	var host := Host.new()
	root.add_child(host)
	Engine.register_singleton("GameWaveHost", host)
	var scene := example.instantiate()
	root.add_child(scene)
	var button := scene.get_node("%ReadContext") as Button
	var context := scene.get_node("%Context") as Label
	var renewal := scene.get_node("%Renewal") as Label
	_check(await _wait_for(func() -> bool: return not button.disabled and host.polls > 0), "discover operations and subscribe to a host notification")
	_check(host.calls == 0, "discovery does not perform the example operation")
	button.pressed.emit()
	_check(await _wait_for(func() -> bool: return context.text.contains("fixture_release")), "show the real dynamic call result")
	_check(host.calls == 1, "perform one versioned operation")
	host.renewal_pending = true
	_check(await _wait_for(func() -> bool: return renewal.text == "Host session renewed."), "handle an independent host notification")
	scene.free()
	var polls_after_exit := host.polls
	await create_timer(1.1).timeout
	_check(host.polls == polls_after_exit, "remove the subscription on scene exit")
	var bridge := await GameWave.host_bridge()
	bridge.free()
	host.supported = false
	scene = example.instantiate()
	root.add_child(scene)
	context = scene.get_node("%Context") as Label
	_check(await _wait_for(func() -> bool: return context.text == "Host context is unavailable."), "show a useful result on older hosts")
	_check(scene.get_node("%ReadContext").disabled and host.calls == 1 and host.polls == polls_after_exit, "older hosts perform no calls or polls")
	scene.free()
	Engine.unregister_singleton("GameWaveHost")
	print("HOST_BRIDGE_SCENE_TEST failures=", failures)
	quit(failures)
