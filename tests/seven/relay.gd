extends "res://tests/induction/field_phone.gd"
## A real viewport, the chapter's player and the contact collector.

var _relay: Node
var _given: int
var _explosions: int
var _touchdown: Vector3
var _flashes: int
var _contacts: int
var _probe: Node3D


func _run() -> void:
	await _enter_phone()
	mission.set_physics_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	await u.frames(4)
	_relay = game.get_node("RelayCast")
	_relay.released.connect(func(_at: Vector3) -> void: _given += 1)
	_relay.scanned.connect(_survey)
	root.get_node("CombatEvents").explosion.connect(_mark_light)
	u.check(_relay._available and not pad.button(&"throw").disabled, "ready after handover")
	await _cancellations()
	await _cast()
	await _hurt()
	u.data["ledger"] = _relay.ledger.snapshot()
	u.data["pulses"] = _explosions
	u.data["elapsed"] = Engine.get_process_frames()
	game.open_main_menu()
	await u.frames(3)
	u.finish("SPANWATCH_RELAY_RESULT")


func _keyboard(pressed: bool) -> void:
	var press := InputEventKey.new()
	press.physical_keycode = KEY_G
	press.pressed = pressed
	root.push_input(press, true)


func _cancellations() -> void:
	var hot: Vector2 = _point(&"throw")
	var cross: Vector2 = pad._grip.cancel_center
	_tap(11, hot, true)
	await u.frames(10)
	u.check(_relay.hand.holding and _relay.hand.lifted >= 0.99, "arm lifted")
	u.check(_relay.hand.palm.get_bone_count() == 16, "existing 16-bone hand")
	await u.screenshot("01_wait")
	_drag(11, cross, cross - hot)
	await u.frames(3)
	u.check(_relay._forbidden and not _relay.lamp.airborne, "cancel while dragging")
	await u.screenshot("02_cancel")
	_drag(11, hot, hot - cross)
	u.check(not _relay._forbidden, "leave cancel region to restore hold")
	_drag(11, cross, cross - hot)
	_tap(11, cross, false)
	await u.frames(3)
	u.check(not _relay.hand.visible and _relay.cooldown == 0.0, "cancel consumes nothing")
	_tap(12, hot, true)
	await u.frames(4)
	_tap(12, hot, false, true)
	u.check(not _relay.hand.visible and _given == 0, "OS cancelled contact")
	_tap(13, hot, true)
	await u.frames(4)
	game.pause()
	await u.frames(2)
	u.check(not _relay.hand.visible and paused, "pause clears preview")
	game.resume()
	_tap(13, hot, false)
	await u.frames(4)
	_keyboard(true)
	await u.frames(5)
	u.check(_relay.hand.holding, "keyboard action")
	_relay.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_keyboard(false)
	await u.frames(2)
	u.check(not _relay.hand.visible and _given == 0, "focus blocks ghost release")


func _cast() -> void:
	var at: Vector2 = _point(&"throw")
	var floor_ahead: Vector3 = player.global_position - player.global_basis.z * 4.2
	_face(floor_ahead)
	var first: float = player.rotation.y
	var hp: float = player.health
	var ap: float = player.armor
	_tap(21, at, true)
	_drag(21, at + Vector2(19, 0), Vector2(19, 0))
	await u.frames(10)
	u.check(absf(first - player.rotation.y) > 0.006, "aim while holding")
	_tap(21, at + Vector2(19, 0), false)
	u.check(_relay.lamp.airborne and not _relay.hand.lamp.visible, "one-frame handoff")
	u.check(_given == 1 and _relay.cooldown > 4.9, "one charge")
	_tap(21, at, false)
	await u.frames(2)
	await u.screenshot("03_depart")
	var old_id: StringName = player.weapons.current.id
	var swap: Vector2 = _point(&"swap")
	_tap(22, swap, true)
	_tap(22, swap, false)
	await u.frames(14)
	u.check(old_id != player.weapons.current.id and _relay.lamp.airborne, "switch in flight")
	u.check(not _relay.hand.visible, "hand returns")
	for i: int in 92:
		await physics_frame
		if _relay.lamp.rebounds > 0:
			break
	u.check(_relay.lamp.rebounds > 0, "real world bounce")
	await u.screenshot("04_bounce")
	(
			_probe
	) = mission._spawn_enemy(
			_relay.lamp.global_position + Vector3(1.5, 0, 0),
			&"xeno",
			&"test",
			false
	)
	_probe.set_physics_process(false)
	for i: int in 108:
		await physics_frame
		if _explosions:
			break
	u.check(_explosions == 1 and _flashes == 1, "one pulse and one scan")
	u.check(_contacts >= 1, "nearby actor marked")
	u.check(not _relay.lamp.airborne and not _relay.lamp.visible, "world actor parked")
	await u.screenshot("05_core")
	await u.frames(5)
	await u.screenshot("06_ground")
	await u.frames(16)
	await u.screenshot("07_clear")
	u.check(
			player.health == hp and player.armor == ap and _probe.is_hittable(),
			"no damage to either side"
	)
	_probe.queue_free()
	_tap(23, at, true)
	_tap(23, at, false)
	await u.frames(3)
	u.check(_given == 1, "cooldown retained")
	for i: int in 280:
		await physics_frame
		if _relay._available:
			break
	u.check(
			_relay._available and _relay.cooldown == 0.0 and not pad.button(&"throw").disabled,
			"recharged"
	)
	var throw_id: int = -1
	var steps: Array[StringName] = []
	for row: Dictionary in _relay.ledger.snapshot():
		if row.phase == &"released":
			throw_id = row.action
		if row.action == throw_id:
			steps.append(row.phase)
	u.check(
			steps.size() >= 4
			and steps[0] == &"released"
			and steps[-1] == &"pulse"
			and steps.has(&"bounce"),
			"case history persists after swap"
	)


func _survey(_pos: Vector3, targets: Array[Node3D]) -> void:
	_contacts = targets.size()
	_flashes += 1


func _mark_light(at: Vector3, _radius: float) -> void:
	_explosions += 1
	_touchdown = at


func _hurt() -> void:
	player.invulnerable = false
	var near_left: Vector3 = player.global_position - player.global_basis.x + player.global_basis.z
	var hp: float = player.health
	player.take_damage(12.0, near_left, &"test")
	u.check(player.armor_loss == 12.0 and player.health_loss == 0.0, "armor only")
	await u.frames(3)
	await u.screenshot("08_armor")
	await u.frames(18)
	var prior: float = player.armor
	player.camera.field_pulse.clear()
	player.take_damage(prior + 9.0, near_left, &"test")
	u.check(
			player.shell_broken and player.armor_loss == prior and player.health_loss == 9.0,
			"split plate and body"
	)
	player.take_damage(2.0, player.global_position + player.global_basis.x, &"test")
	u.check(not player.shell_broken and player.health == hp - 11.0, "break once")
	u.check(game.hud._arcs.size() == 2, "opposite bearings retained")
	player.take_damage(1.0, player.global_position, &"unknown")
	u.check(game.hud._arcs.size() == 2, "unknown source has no bearing")
	u.check(player.camera.field_pulse.bursts == 1, "no stacked camera")
	await u.frames(3)
	await u.screenshot("09_break")
	await u.frames(24)
	u.check(game.hud._arcs.is_empty(), "bearings released")
	var losses: int = 0
	var breaks: int = 0
	for row: Dictionary in _relay.ledger.snapshot():
		if row.result == &"break":
			breaks += 1
		if row.result == &"health":
			losses += int(row.amount)
	u.check(breaks == 1 and losses == 12, "ledger reflects actual losses")
	var mix: Node = _relay.get_node("ImpactSound")
	u.check(mix.breaks == 1 and mix.shells_heard == 1, "one crack at zero")
	u.check(mix.bodies_heard == 3 and mix.breaths == 1, "body contacts retain one breath")
	u.check(mix.crack.global_position.distance_to(near_left) < 2.2, "shell comes from left rear")
	player.take_damage(player.health - 27.0, near_left, &"test")
	player.take_damage(4.0, near_left, &"test")
	u.check(mix.warnings == 1, "low threshold crossed once")
	await u.frames(22)
	await u.screenshot("10_low")
	var notice: Control = game.get_node("HudLayer/ImpactReadout")
	u.check(notice._low, "threshold symbol during the loss")
	notice._enter(&"fixture", 1)
	mix._reset(&"fixture", 1)
	mix._health(player.health, player.balance.max_health)
	u.check(notice._low and mix._low and mix.warnings == 0, "restore without a fresh low warning")
	await u.frames(2)
	await u.screenshot("11_restored")
	player.heal(47.0, &"fixture")
	u.check(not mix._low and not notice._low, "healing clears both warnings")
	game.settings.set_value(&"impact_detail", false)
	player.take_damage(4.0, near_left, &"test")
	u.check(mix.bodies_heard == 0, "restoring legacy mix")
	game.settings.set_value(&"impact_detail", true)
