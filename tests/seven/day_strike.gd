extends "res://tests/induction/field_phone.gd"
## Feed the presentation subscriber synthetic contacts on two actual rigs.
## No combat events, damage or new scene lights are produced by the probe.

var _rack: Node3D
var _plate: Node3D
var _soft: Node3D


func _run() -> void:
	await _enter_phone()
	_rack = game.get_node("StrikeRack")
	game.settings.flash_strength = 1.0
	mission.set_physics_process(false)
	mission.set_process(false)
	_plate = _place(&"elite", -0.92)
	_soft = _place(&"xeno", 0.92)
	_face(player.global_position + Vector3(0.0, 0.98, -3.1))
	await u.frames(16)
	var initial: Vector2i = _listeners(_plate)
	await _recycle_pending()
	await _split_sweep()
	await _transfer()
	await _detached_contact()
	u.check(_listeners(_plate) == initial, "no retained listeners")
	await _remove_pending()
	print("DAY_STRIKE ", JSON.stringify(u.data))
	game.open_main_menu()
	await u.frames(12)
	u.finish("DAY_STRIKE_RESULT")


func _place(kind: StringName, x: float) -> Node3D:
	var at: Vector3 = player.global_position + Vector3(x, 0.0, -3.1)
	var actor: Node3D = mission._spawn_enemy(at, kind, &"test", false)
	actor.set_physics_process(false)
	actor.look_at(player.global_position)
	return actor


func _listeners(actor: Node3D) -> Vector2i:
	return Vector2i(
			actor.visibility_changed.get_connections().size(),
			actor.tree_exiting.get_connections().size()
	)


func _strike(actor: Node3D, fatal: bool = false) -> void:
	var info: RefCounted = load("res://game/core/hit_info.gd").new()
	info.attacker = player
	info.target = actor
	info.is_melee = true
	info.damage = 1.0
	info.killed = fatal
	info.region = &"torso"
	info.position = actor.aim_point() + Vector3.BACK * 0.19
	info.direction = player.eye_position().direction_to(info.position)
	info.normal = -info.direction
	_rack._strike(info)


func _active(actor: Node3D) -> bool:
	for seat: Node3D in _rack._pool:
		if seat.actor_id == actor.get_instance_id() and seat.event != 0:
			return seat.metal == (actor == _plate)
	return false


func _gain() -> float:
	return _rack._spill.get_shader_parameter(&"gain")


func _clear_floor() -> bool:
	return (
			_rack._winner == 0
			and not _rack.is_physics_processing()
			and not _rack._floor.visible
			and _gain() == 0.0
	)


func _recycle_pending() -> void:
	var first: int = _rack.accents
	_strike(_plate)
	u.check(_rack.is_physics_processing(), "floor query deferred")
	_plate.hide()
	_plate.show()
	u.check(not _active(_plate), "skin retired in the same tick")
	u.check(_clear_floor(), "pending floor query retired in the same tick")
	await u.frames(2)
	u.data["recycled_accents"] = _rack.accents - first
	u.check(_rack.accents == first and _clear_floor(), "no new floor flash after reuse")
	await u.screenshot("recycled")
	_rack.clear()


func _split_sweep() -> void:
	var first: int = _rack.accents
	_strike(_soft)
	_strike(_plate)
	u.check(_active(_plate) and _active(_soft), "two material-specific contacts")
	await u.frames(2)
	u.check(
			_rack._winner == _plate.get_instance_id() and _rack.accents == first + 1,
			"single plate accent"
	)
	u.data["plate_gain"] = _gain()
	u.check(_rack._floor.visible and _gain() > 0.0 and _gain() <= 0.311, "plate visible")
	await u.screenshot("paired")
	_plate.hide()
	_plate.show()
	u.data["recycled_gain"] = _gain()
	u.check(_clear_floor(), "active floor light released immediately")
	u.check(not _active(_plate) and _active(_soft), "other contact survives")
	await u.screenshot("plate_released")
	_rack.clear()


func _transfer() -> void:
	_strike(_plate)
	_strike(_soft)
	await u.frames(2)
	u.check(
			_rack._winner == _plate.get_instance_id() and _rack._floor.visible,
			"plate wins reverse order"
	)
	var previous: Vector3 = _rack._floor.global_position
	_strike(_soft)
	u.check(not _rack._floor.visible and _gain() == 0.0, "no new gain at the last location")
	_plate.hide()
	_plate.show()
	u.check(_rack._winner == _soft.get_instance_id(), "prior cancellation cannot steal a new mark")
	await u.frames(2)
	u.data["soft_gain"] = _gain()
	u.check(_rack._floor.visible and _gain() > 0.0 and _gain() <= 0.181, "lower soft peak")
	u.check(previous.distance_to(_rack._floor.global_position) > 1.0, "distinct floor anchors")
	await u.screenshot("soft")
	_soft.get_parent().remove_child(_soft)
	u.check(_clear_floor(), "tree exit releases visible accent")
	_soft.free()
	_rack.clear()


func _detached_contact() -> void:
	_strike(_plate, true)
	_plate.hide()
	await u.frames(2)
	u.check(_rack._floor.visible and _active(_plate), "final contact stays in world space")
	await u.frames(14)
	u.check(_clear_floor() and not _active(_plate), "detached contact expires naturally")
	_plate.show()


func _remove_pending() -> void:
	var first: int = _rack.accents
	_strike(_plate)
	_plate.queue_free()
	await u.frames(3)
	u.data["deleted_accents"] = _rack.accents - first
	u.check(_clear_floor() and first == _rack.accents, "queued deletion before floor cast")
