extends SceneTree
## Independent geometry test. Drop the existing signal vertically above
## surfaces and let Jolt supply the real resting contact in every case.

var _u: RefCounted
var _stage: Node3D
var _beacon: CharacterBody3D
var _tile: MeshInstance3D
var _return: ShaderMaterial


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_u = load("res://tests/doom/check_util.gd").new(self)
	_stage = load("res://tests/seven/day_deck.tscn").instantiate()
	root.add_child(_stage)
	_beacon = _stage.get_node("Lumen")
	_tile = _beacon.get_node("Spill")
	_return = _tile.material_override
	await _u.frames(5)
	await _drop(1.0, 0.0, true, "broad deck")
	var anchor: Vector3 = _tile.global_position
	_u.check(absf(anchor.y - 0.011) < 0.002, "surface height")
	_u.check(_tile.global_basis.z.dot(Vector3.UP) > 0.9999, "front faces up")
	var floor_body: StaticBody3D = _stage.get_node("Station")
	floor_body.position.y -= 0.4
	await _u.frames(2)
	_u.check(not _tile.visible and is_zero_approx(_gain()), "no hovering mark")
	floor_body.position.y += 0.4
	await _u.frames(3)
	_u.check(not _tile.visible, "no revival after return")
	await _drop(2.85, 0.0, false, "overhang")
	await _drop(-1.0, 0.0, true, "on top of step")
	_u.check(absf(_tile.global_position.y - 0.331) < 0.002, "step height")
	await _drop(-1.26, 0.0, false, "edge of step")
	await _drop(-0.37, 0.0, false, "against step")
	await _drop(1.9, -1.0, false, "narrow divider")
	await _drop(0.0, -6.0, true, "removable deck")
	_stage.get_node("Orphan").queue_free()
	await _u.frames(3)
	_u.check(not _tile.visible and is_zero_approx(_gain()), "removed body")
	_u.check(_beacon.airborne, "no simulation cancel")
	await _drop(0.0, 0.0, true, "next signal")
	_tile.retire()
	await _u.frames(2)
	_u.check(not _tile.visible and is_zero_approx(_gain()), "retirement survives update")
	_stage.queue_free()
	await _u.frames(4)
	_u.finish("DAY_DECK_RESULT")


func _gain() -> float:
	return _return.get_shader_parameter(&"gain")


func _drop(x: float, z: float, expect: bool, label: String) -> void:
	_beacon.clear()
	_u.check(not _tile.visible and is_zero_approx(_gain()), label + " starts clean")
	var at := Vector3(x, 0.88, z)
	_beacon.release(Transform3D(Basis.IDENTITY, at), at, Vector3.DOWN)
	for i in 84:
		await physics_frame
		if _beacon.landed or not _beacon.airborne:
			break
	_u.check(_beacon.landed and _beacon.airborne, label + " settled")
	_u.check(_tile.visible == expect and (_gain() > 0.0) == expect, label + " light")
	_u.data[label] = [str(_beacon.global_position), str(_tile.global_position), _gain()]
