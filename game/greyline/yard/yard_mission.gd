extends "res://game/d54/m3_railyard/railyard_mission.gd"
## The unmanned mail car has no driver. Either point may be thrown first.
## The register, radio and checkpoint read the same pair of physical levers.

signal staging(active: bool)

enum Beat { ARRIVAL = 30, FIRST, SECOND, DELIVERED }

@export_range(3.0, 10.0, 0.1) var escort_radius: float = 7.4
@export_range(1.0, 1.65, 0.01) var express_gain: float = 1.32
@export_range(0.1, 1.0, 0.01) var switch_delay: float = 0.52

var step: int = -1
var switch_order: Array[StringName] = []
var express: float = 0.0
var _pending: int = -1
var _lever_delay: float = 0.0
var _delivering: bool = false
var _waiting_in_lift: bool = false

@onready var orders: Node3D = $"../Orders"
@onready var _cast: Node = $"../RuntimeMonsterPrewarm"
@onready var _register: Node3D = $"../Register"
@onready var _letters: Node3D = $"../Track/Cart/LetterBox"
@onready var _marks: Node3D = $"../Waypoints"


func start_mission(new_player: FpsPlayer) -> void:
	_waiting_in_lift = false
	_scenes = {
		XENO_PATH: _cast.scout,
		RAIDER_PATH: _cast.raider,
		SPITTER_PATH: _cast.spitter,
		BRUTE_PATH: _cast.guard,
	}
	super.start_mission(new_player)
	stats["mission_id"] = &"field_railyard"
	stats["express_m"] = 0.0
	_melee_hint_shown = true
	_update_lever_locks()
	orders.enter_field(new_player)
	orders.rotation_pause.connect(_rotate)
	_begin(Beat.ARRIVAL)
	staging.emit(false)
	if DisplayServer.get_name() != "headless":
		_cast.begin()


func _set_phase(next: StringName) -> void:
	# The field mixer attaches to the player once during exploration.
	super._set_phase(&"explore" if next == &"escort" else next)


func _begin(next: int) -> void:
	step = next
	_pending = -1
	var east_first := step == Beat.FIRST and s2_thrown and not s1_thrown
	orders.live_order(step, "field.switch_west" if east_first else "")


func _rotate(on: bool) -> void:
	staging.emit(on or orders.active)


func _deliver() -> void:
	_delivering = false
	step = Beat.DELIVERED
	orders.finish_field(step)
	stats["switch_order"] = switch_order.duplicate()
	stats["express_m"] = snappedf(float(stats["express_m"]), 0.1)
	stats["cart_repairs"] = cart_repairs
	super._finish()


func _physics_process(delta: float) -> void:
	if player == null or not player.alive or orders.active or finished_run or get_tree().paused:
		return
	super._physics_process(delta)
	_lever_delay = maxf(_lever_delay - delta, 0.0)
	if player.locked or not player.alive:
		return
	if _delivering:
		_register.receive()
		_letters.receive()
		_deliver()
	elif _pending >= 0 and _lever_delay <= 0.0:
		_begin(_pending)


func _update_leash() -> void:
	# A leash release must never unpark an unthrown point.
	if cart.waiting_at() == &"":
		super._update_leash()
	var close: bool = _near(player.global_position, cart.global_position, escort_radius)
	var pacing: bool = close and cart.is_running() and cart.state == &"moving"
	express = move_toward(express, 1.0 if pacing else 0.0, get_physics_process_delta_time() * 1.6)
	cart.speed *= lerpf(1.0, express_gain, express)
	if pacing:
		stats["express_m"] = float(stats["express_m"]) + cart.current_speed * get_physics_process_delta_time()
	_letters.pace = express
	# The original pursuit crosses the whole yard. Two short intercepts
	# close its gaps as the car rounds the last points and enters the lift.
	# Use rail distance so a repair or a late switch cannot stack timers.
	if not cart.is_moving() or not s1_thrown or not s2_thrown or door_broken:
		return
	var distance: float = cart.progress_m - _stop_s2_m
	if distance >= 1.0 and distance < door_wave_after_s2 and not _fired.has(&"intercept"):
		_fired[&"intercept"] = true
		_send_raiders(&"intercept", "../Gates/GateN1", 2, 0.0)
	if distance >= door_wave_after_s2 + 11.0 and not _fired.has(&"rear"):
		_fired[&"rear"] = true
		_send_raiders(&"rear", "../Gates/GateN1", 3, 0.0)


func _finish() -> void:
	# The base calls this only after the car is parked AND Seven is inside
	# the lift. Defer completion until the queue tick and any finisher end.
	_delivering = not player.locked


func _on_lever(which: StringName) -> void:
	if phase in [&"idle", &"done"] or orders.active or switch_order.has(which):
		return
	var west: bool = which == &"s1"
	var waited: bool = cart.waiting_at() == which
	s1_thrown = s1_thrown or west
	s2_thrown = s2_thrown or not west
	_set_points(points_s1 if west else points_s2, true)
	cart.clear_stop(which)
	if waited:
		cart.resume()
	var key: String = String(which)
	stats[key + "_cart_waiting"] = waited
	stats[key + "_at"] = snappedf(_clock, 0.1)
	stats[key + "_cart_m"] = snappedf(cart.progress_m, 0.1)
	stats[key + "_guards_alive"] = segment_alive(which)
	stats[key + "_kills"] = int(stats["kills"])
	switch_order.append(which)
	_pending = Beat.FIRST if switch_order.size() == 1 else Beat.SECOND
	_lever_delay = switch_delay
	_align_marks()
	_set_seals(false)
	_save_checkpoint(&"m3_s1" if west else &"m3_s2", "Checkpoints/CP_S1" if west else "Checkpoints/CP_S2")


func _align_marks() -> void:
	for index in switch_order.size():
		var mark: Node3D = _marks.get_node("Yard%d" % (31 + index))
		var lever: Node3D = lever_s1 if switch_order[index] == &"s1" else lever_s2
		mark.global_position = lever.global_position + lever.global_basis.z * 1.96
		mark.look_at(lever.global_position, Vector3.UP)


func _set_seals(snap: bool) -> void:
	_register.set_points(s1_thrown, s2_thrown, snap)
	_letters.set_points(s1_thrown, s2_thrown, snap)


func restore_checkpoint(new_player: FpsPlayer) -> void:
	if not has_checkpoint():
		return
	_pending = -1
	_delivering = false
	_lever_delay = 0.0
	_waiting_in_lift = false
	express = 0.0
	_letters.pace = 0.0
	super.restore_checkpoint(new_player)
	_update_lever_locks()
	_align_marks()
	_set_seals(true)
	step = Beat.FIRST if switch_order.size() == 1 else Beat.SECOND
	orders.restore(step)


func _spawn_enemy(pos: Vector3, kind: StringName, segment: StringName, notice: bool) -> Node3D:
	if kind != &"elite":
		return super._spawn_enemy(pos, kind, segment, notice)
	# The campaign brute announces a parry tutorial unavailable in field play.
	# Keep its guard role and its field telegraph, without that keyboard prompt.
	var guard: Node3D = _scene(BRUTE_PATH).instantiate() as Node3D
	guard.name = "RegisterGuard"
	guard.set_meta(&"segment", segment)
	guard.set_meta(&"kind", kind)
	guard.set_meta(&"elite", true)
	guard.set_meta(&"guard", true)
	encounters.add_child(guard)
	guard.global_position = pos
	var to: Vector3 = player.global_position - pos
	guard.rotation.y = atan2(-to.x, -to.z)
	GameState.register_enemies(1)
	if notice:
		guard.call(&"setup_swarm", player, false, Vector3.INF)
	return guard


func _queue_feeder(pos: Vector3, segment: StringName, delay: float) -> void:
	# The two scouts beside the car can be bypassed. Only the patrol that
	# actually guards the switch should lock its lever.
	if segment == &"s1" and not _near(pos, lever_s1.global_position, guard_lock_radius):
		segment = &"depot"
	super._queue_feeder(pos, segment, delay)


func _spawn_group(group: StringName, kind: StringName, segment: StringName) -> void:
	# One elevated spitter per lane. Alternate the two stacks on the return
	# to prevent ranged attacks from sharing a perch and hiding each other.
	if kind != &"spitter":
		super._spawn_group(group, kind, segment)
		return
	var spots: Array[Node] = level.members(group)
	if not spots.is_empty():
		var index: int = 1 if segment == &"door" and spots.size() > 1 else 0
		var spot: Node3D = spots[index] as Node3D
		_queue_spawn(spot.global_position, kind, segment, warn_seconds, "")


func _on_cart_arrived(stop_id: StringName) -> void:
	if stop_id == &"end":
		orders.call_in(Beat.DELIVERED)
	else:
		waited_at.append(stop_id)
		GameState.notify(&"yard.parked", "Mail cart waiting at the points", {})


func _on_cart_disabled() -> void:
	cart_disables += 1
	stats["cart_disables"] = cart_disables
	GameState.notify(&"yard.down", "Clear the cart so it can repair", {})


func _on_cart_repaired() -> void:
	cart_repairs += 1
	GameState.notify(&"yard.fixed", "Mail cart repaired", {})


func current_step() -> StringName:
	if not finished_run and not cart.is_disabled() and s2_thrown and not s1_thrown:
		return &"m3_switch1"
	return super.current_step()


# Keep the wait message at the threshold while the last wagon catches
# up. Arrival always requires the original boarding volume in _in_lift.
func _wait_message(id: StringName) -> bool:
	if id != &"m3_lift" or player == null or cart.at_end():
		return false
	var spot: Vector3 = player.global_position
	if _in_lift(spot):
		return true
	if not _waiting_in_lift:
		return false
	var delta: Vector3 = spot - lift_center.global_position
	return (
		absf(delta.x) <= lift_half_extents.x + 0.45
		and absf(delta.z) <= lift_half_extents.y + 0.45
		and absf(delta.y) < 2.0
	)


func objective_info() -> Dictionary:
	var id: StringName = current_step()
	_waiting_in_lift = _wait_message(id)
	var info: Dictionary
	if id == &"done":
		return _info(id, GameText.text("yard.done", "Dispatch power restored", {}), null)
	if id == &"m3_repair":
		var nearby: Node3D = _threat(&"", cart)
		if nearby != null:
			info = _info(id, GameText.text("yard.clear", "Clear enemies near the mail cart", {}), nearby)
		else:
			info = _info(id, GameText.text("yard.repair", "Guard the cart during repairs", {}), cart)
	elif cart.state == &"blocked":
		info = _info(id, GameText.text("yard.block", "Step off the track", {}), cart)
	elif player != null and _start_left <= 0.0 and not cart.is_running() and not cart.at_end():
		info = _info(id, GameText.text("yard.wait", "Catch up with the mail cart", {}), cart)
	elif id in [&"m3_switch1", &"m3_switch2"]:
		info = _point_info(id)
	elif id == &"m3_door":
		info = _info(id, GameText.text("yard.gate", "Cover the power cart as it rams the gate", {}), cart)
	elif id == &"m3_lift":
		if _waiting_in_lift:
			info = _info(id, GameText.text("yard.arrive", "Wait for the mail cart", {}), null)
		else:
			info = _info(id, GameText.text("yard.lift", "Board the lift with the power cart", {}), lift_stand)
	else:
		info = _info(id, GameText.text("yard.pace", "Stay near the cart to speed it up", {}), cart)
	info["progress"] = cart.progress_ratio()
	info["secondary_progress"] = cart.health_ratio()
	return info


func _point_info(id: StringName) -> Dictionary:
	var west: bool = id == &"m3_switch1"
	# Allow an east-first run without pointing back through the guarded yard.
	if not s1_thrown and not s2_thrown and player != null:
		west = not _near(player.global_position, lever_s2.global_position, 18.0)
	var lever: D54LeverSwitch = lever_s1 if west else lever_s2
	if not s1_thrown and not s2_thrown and player != null and not _near(player.global_position, lever.global_position, 17.0):
		return _info(id, GameText.text("mail.route.choice", "Set both switches in either order", {}), lever)
	var segment: StringName = &"s1" if west else &"s2"
	if not lever.enabled:
		var threat: Node3D
		if player != null and _near(player.global_position, lever.global_position, 17.0):
			threat = _threat(segment, lever)
		var route: Node3D = threat if threat != null else lever
		if west:
			return _info(id, GameText.text("yard.guard_w", "Clear the west switch", {}), route)
		return _info(id, GameText.text("yard.guard_e", "Clear the east switch", {}), route)
	if west:
		return _info(id, GameText.text("yard.west", "Throw the west switch", {}), lever)
	return _info(id, GameText.text("yard.east", "Throw the east switch", {}), lever)


func _threat(segment: StringName, anchor: Node3D) -> Node3D:
	var closest: Node3D
	var best: float = INF
	for body: Node in encounters.get_children():
		var unit: Node3D = body as Node3D
		if unit == null or not unit.has_method(&"is_alive") or not unit.is_alive():
			continue
		var distance: float = anchor.global_position.distance_to(unit.global_position)
		if segment == &"":
			if distance > cart.repair_clear_radius:
				continue
		elif unit.get_meta(&"segment", &"") != segment:
			continue
		elif not unit.get_meta(&"guard", false) and not _near(unit.global_position, anchor.global_position, guard_lock_radius):
			continue
		if distance < best:
			best = distance
			closest = unit
	return closest
