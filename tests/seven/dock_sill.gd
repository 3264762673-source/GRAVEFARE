extends "res://tests/seven/archive_route.gd"
## Exercise a locked freight landing on both power routes with the actual
## player capsule. The final out-of-bounds drop is deliberately injected.
## All other drops, dashes and rides must work without recovery.


func _run() -> void:
	u = Util.new(self)
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_reserve = _arg("route", "express") == "reserve"
	_recover = _arg("recover", "on") == "on"
	u.data["reserve"] = _reserve
	await _enter_registry()
	if u.failures.is_empty():
		await _descend()
	if u.failures.is_empty():
		await _record()
	if u.failures.is_empty():
		await _ride()
	if u.failures.is_empty():
		await _platform()
	u.data["orders"] = _steps
	u.data["complete"] = _wins
	game.open_main_menu()
	await u.frames(4)
	u.finish("DOCK_SILL_RESULT")


func _ride() -> void:
	var gate: StaticBody3D = level.get_node("LandingGate")
	var floor_at: Vector3 = _marks.get_node("LiftMouth").global_position
	u.check(not gate.docked and not gate._barrier.disabled, "entrance latched on power")
	u.check(gate._grille.visible and gate._grille.multimesh.instance_count > 0, "visible interlock")
	await _look("interlocked", gate.global_position + Vector3.UP)
	var farthest: float = -INF
	var lowest: float = INF
	var contact: bool = false
	var dodged: bool = false
	for side: float in [1.52, -1.52, 0.0]:
		var start_at := Vector3(side, floor_at.y, 8.45)
		await _teleport(start_at, Vector3(side, -3.4, 12.1))
		intent.move = Vector2(0.0, 1.0)
		if is_zero_approx(side):
			intent.dodge = true
		for tick in 29:
			await physics_frame
			dodged = dodged or player.dodge_cooldown_fraction() > 0.0
			farthest = maxf(farthest, player.global_position.z)
			lowest = minf(lowest, player.global_position.y)
			for slide in player.get_slide_collision_count():
				contact = contact or player.get_slide_collision(slide).get_collider() == gate
		intent.move = Vector2.ZERO
		intent.dodge = false
		u.check(
				player.global_position.z > 9.7 and player.global_position.z < 10.05,
				"physical stop at %.2f" % side
		)
		u.check(player.is_on_floor() and not gate.docked, "stable floor before arrival")
	await u.frames(5)
	u.check(dodged and contact, "sprint and dash meet the actual barrier")
	u.check(lowest >= -5.06 and mission.dock_recoveries == 0, "no rescue during real motion")
	u.data["farthest"] = farthest
	u.data["lowest"] = lowest
	await _teleport(Vector3(0, -5, 7.25), Vector3(0, -3.8, 11.6))
	await _look("docking", gate.global_position + Vector3.UP)
	if not u.failures.is_empty():
		return
	await super._ride()
	u.check(mission.dock_recoveries == 0, "a normal ride never needs a rescue")
	u.check(not gate.docked and not gate._barrier.disabled, "closed at the top")


func _platform() -> void:
	var gate: StaticBody3D = level.get_node("LandingGate")
	var score := int(mission.stats["kills"])
	var ammo: int = player.weapons.rounds()
	var armour: float = player.armor
	var health: float = player.health
	var began: int = Engine.get_physics_frames()
	var floor_at: Vector3 = _marks.get_node("LiftMouth").global_position
	# A bad position, even after the upper lever is used, must not force a
	# new fight, a second checkpoint load or a fresh trip through the story.
	await _teleport(Vector3(0, -6.6, 12.25), Vector3(0, -3.3, 11.6))
	u.check(player.global_position.distance_to(floor_at) < 0.25, "recovered on the approach")
	u.check(mission.dock_recoveries == 1 and not gate.docked, "one rescue with the mouth guarded")
	u.check(mission.stage == &"lift_down" and mission.lever.used, "empty car recalled")
	u.check(mission.checkpoint_id == &"top" and mission.core_taken, "checkpoint and cylinder kept")
	# The express side room can give overheal. Its decay continues across
	# the five real physics steps spent observing the landing.
	var seconds: float = (
			float(Engine.get_physics_frames() - began)
			/ Engine.physics_ticks_per_second
	)
	var expected: float = health
	if health > player.balance.max_health:
		expected = maxf(player.balance.max_health, health - player.balance.overheal_decay * seconds)
	u.check(
			absf(expected - player.health) < 0.001 and armour == player.armor,
			"recovery keeps health and armour"
	)
	u.check(
			ammo == player.weapons.rounds() and score == mission.stats["kills"],
			"inventory unchanged"
	)
	for tick in 570:
		if mission.stage == &"lift_ready":
			break
		await physics_frame
	await u.frames(16)
	u.check(
			mission.stage == &"lift_ready" and gate.docked and gate._barrier.disabled,
			"return dock opens"
	)
	u.check(not gate._grille.visible and not gate.is_physics_processing(), "grille stowed and idle")
	u.check(mission.current_step() == &"d54_m4_lift", "no second keeper")
	await _look("return_car", Vector3(0, -3.7, 11.6))
	await _check_guides(gate)
	if not u.failures.is_empty():
		return
	await _go(Vector3(0, -5, 11.6))
	for tick in 540:
		if mission.stage == &"open":
			break
		await physics_frame
	await u.frames(2)
	u.check(mission.stage == &"open" and not gate.docked, "back at the open grate")
	u.check(mission.dock_recoveries == 1, "no repeated displacement")
	if u.failures.is_empty():
		await super._platform()


## Both outer channels used to admit a player beside the lift rails. Their
## floor is 30 cm below the sill, so ordinary forward movement got trapped.
## Press the capsule into each guide with the actual landing door open.
func _check_guides(gate: StaticBody3D) -> void:
	var limits: Array[float] = []
	for side: float in [-1.99, 1.99]:
		await _teleport(Vector3(side, -5, 8.45), Vector3(side, -3.4, 12.15))
		intent.move = Vector2(0.0, 1.0)
		var contact: bool = false
		var lowest: float = INF
		for tick: int in 32:
			await physics_frame
			lowest = minf(lowest, player.global_position.y)
			for index: int in player.get_slide_collision_count():
				if player.get_slide_collision(index).get_collider() == gate:
					contact = true
		intent.move = Vector2.ZERO
		var edge: float = player.global_position.z
		limits.append(edge)
		u.check(contact and gate.docked, "guide takes the contact while open")
		u.check(edge > 10.06 and edge < 10.59, "side channel stays blocked at %.2f" % side)
		u.check(lowest >= -5.07 and player.is_on_floor(), "no recessed floor at %.2f" % side)
		await _go(Vector3(0.0, -5, 9.56))
		u.check(mission.stage == &"lift_ready", "free return without boarding")
	u.data["guide_limits"] = limits
