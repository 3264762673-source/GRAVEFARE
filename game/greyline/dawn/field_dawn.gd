extends "res://game/d54/m5_dawn/dawn_mission.gd"
## First Light. The inherited cradle, drawbridge, train and route checkpoints
## remain authoritative. Only the final roll call takes the camera.

signal staging(active: bool)
signal roll_call_started()

enum Order { OVERLOOK = 50, VOICES, GATE, SUNRISE }

const FIELD = preload("res://game/induction/field_mission.gd")
const CAST: Dictionary[String, StringName] = {
	XENO_PATH: &"xeno", SPITTER_PATH: &"spitter", BLOATER_PATH: &"bloater", BRUTE_PATH: &"elite",
}
@export var assisted_seconds: float = 4.6
@export var recovery_grace: float = 0.42
var step: int = -1
var brake_used: bool = false
var _ending: bool = false
var _rider_lost: float = 0.0
var _past_corner: bool = false
var _opening_step: int = -1
var _last_section: int = -1

@onready var orders: Node3D = $"../Orders"
@onready var brake: D54LeverSwitch = $"../Interact/WingBrake"
@onready var _marks: Node3D = $"../DawnMarks"
@onready var _dial: Node3D = $"../DepartureClock"
@onready var _road: Node3D = $"../DepartureRoad"
@onready var _flues: Node3D = $"../PressureHouse"
@onready var _carriage: Node3D = $"../Track/Cart/SeatRail"


func route_branch() -> Node3D:
	if player == null or core_loaded or brake_used:
		return null
	var p := player.global_position
	if p.y > 3.1 and p.z > 21.2 and p.x > -8.2:
		return _marks.get_node("Gallery")
	return null


func start_mission(new_player: FpsPlayer) -> void:
	_past_corner = false
	super.start_mission(new_player)
	stats["mission_id"] = &"field_dawn"
	stats["counterweight"] = false
	_melee_hint_shown = true
	brake.pulled.connect(_on_brake)
	orders.enter_field(new_player)
	orders.finished.connect(_resume)
	orders.rotation_pause.connect(_rotation_pause)
	_begin(Order.OVERLOOK)
	staging.emit(false)
	if DisplayServer.get_name() != "headless":
		$"../RuntimeMonsterPrewarm".begin()


func _set_phase(next: StringName) -> void:
	# FieldSound binds armour and dodge accents on the first exploration phase.
	super._set_phase(&"explore" if next == &"core" else next)


var _seat_reported := false
var _left_clear := false
var _arrival_called := false


func _begin(next: int) -> void:
	if next <= step or not player.alive:
		return
	step = next
	_opening_step = -1
	if step != Order.SUNRISE:
		orders.live_order(step)
		return
	staging.emit(true)
	orders.play_order(step, player)
	roll_call_started.emit()
	_road.roll_call(orders)


func _rotation_pause(hold: bool) -> void:
	staging.emit(hold or orders.active or orders.preparing)


func _resume() -> void:
	if _ending and step == Order.SUNRISE:
		if not finished_run and player.alive:
			_road.confirm_seat()
			super._finish()
		return
	staging.emit(false)


func _physics_process(delta: float) -> void:
	if player == null or not player.alive or get_tree().paused or orders.active or orders.preparing:
		return
	if _opening_step >= 0:
		if not player.locked:
			_begin(_opening_step)
		return
	if _ending or finished_run:
		return
	if departed:
		_rider_lost = 0.0 if is_aboard() else _rider_lost + delta
		if _rider_lost >= recovery_grace and not player.locked:
			# The moat cannot be climbed after the bridge drops. A missed step
			# catches on the rear rail and resumes the same run without a reload.
			player.global_position = board_point.global_position + Vector3.UP * 0.08
			player.velocity = Vector3.ZERO
			player.reset_physics_interpolation()
			_rider_lost = 0.0
			stats["rail_catches"] = int(stats.get("rail_catches", 0)) + 1
	elif player.global_position.y < -3.0:
		# The open end of the drawbridge is reachable before boarding.
		player.global_position = _marks.get_node("EastTurn").global_position + Vector3.UP * 0.15
		player.velocity = Vector3.ZERO
		player.reset_physics_interpolation()
		board_time = 0.0
	# The finisher takes over the fire button and locks movement. Keep the
	# catches earned on deck, but never count invulnerable time toward launch.
	# The base mission still runs the horde and clears the hold off deck.
	var earned: float = board_time
	super._physics_process(delta)
	if player.locked and bridge_down and not departed and is_aboard():
		board_time = earned
	if not _ending:
		if bridge_down and not departed and is_aboard() and not _seat_reported:
			_seat_reported = true
			orders.transmission.message("field.aboard", 1.8)
		if departed and not _arrival_called and ride_ratio() >= 0.20:
			_arrival_called = true
			orders.transmission.message("field.reached", 2.0)
		if departed and not _left_clear and ride_ratio() >= 0.58:
			_left_clear = true
			orders.transmission.message("field.safe", 3.6)
		if not departed:
			_flues.pose(delta, brake_used, core_loaded)
		_pose()


func _pose() -> void:
	var held: float = clampf(board_time / maxf(board_hold, 0.01), 0.0, 1.0)
	_dial.pose(brake_used, core_loaded, bridge.progress(), held, departed)
	_road.pose(core_loaded, lever.enabled, lever_pulled, bridge_down, departed)
	_carriage.pose(core_loaded, held, departed)
	if departed:
		orders.approach_coach(ride_ratio() if is_aboard() and cart.is_running() else 0.0)
		var section: int = int((cart.progress_m - _start_m) / 6.0)
		if section != _last_section:
			_last_section = section
			_carriage.contact(section)


func _on_brake() -> void:
	if core_loaded or brake_used:
		return
	brake_used = true
	stats["counterweight"] = true
	_dial.release()
	GameState.notify(&"dawn.release", "Brake released. The bridge will drop faster.", {})


func _on_core_delivered() -> void:
	if core_loaded or not player.alive:
		return
	core_loaded = true
	_core_at = _clock
	stats["core_at"] = snappedf(_clock, 0.1)
	stats["core_route"] = "wing" if bool(stats.get("visited_wing", false)) else "yard"
	brake.set_enabled(false)
	headlights.show()
	_fired[&"flyer"] = true
	_save_checkpoint(&"core", "Checkpoints/CP_Core")
	_arm_east_wave()
	_set_phase(&"lever")
	_pose()
	_begin(Order.VOICES)


func _arm_east_wave() -> void:
	if _fired.has(&"east"):
		return
	super._arm_east_wave()
	_send_gate(&"lever", "../Gates/GateE", 1, &"elite", 2.3)


func lever_clear() -> bool:
	# A distant guard remains a real target. No timed bypass of the last guard.
	return segment_alive(&"lever") == 0 and not _queue.any(
		func(item: Dictionary) -> bool: return item["segment"] == &"lever"
	)


func _on_lever() -> void:
	if lever_pulled or not core_loaded or not player.alive:
		return
	lever_pulled = true
	stats["lever_at"] = snappedf(_clock, 0.1)
	_save_checkpoint(&"bridge", "Checkpoints/CP_Bridge")
	bridge.move_to_open(assisted_seconds if brake_used else bridge_seconds)
	# The crowd beyond the moat cannot reach the deck until the leaf lands.
	# Send a pursuit through the tower during that crossing. The optional
	# brake still seals the southern gate for the entire evacuation.
	_send_gate(&"pursuit", "../Gates/GateE", 3, &"xeno", 0.0)
	if not brake_used:
		_send_gate(&"pursuit", "../Gates/GateSE", 2, &"xeno", 1.1)
	_set_phase(&"bridge")
	_pose()
	_begin(Order.GATE)


func _on_bridge_finished() -> void:
	if not lever_pulled or bridge_down or not bridge.is_open() or not player.alive:
		return
	bridge_down = true
	_bridge_down_at = _clock
	_release_horde()
	_set_phase(&"board")
	_dial.land()
	GameState.notify(&"dawn.hold_hint", "Get on the rear deck. Leave the swarm behind.", {})


func _release_horde() -> void:
	if _fired.has(&"horde"):
		return
	_fired[&"horde"] = true
	# Stagger the front and its two heavy silhouettes. A released counterweight
	# catches the southern shutter, giving the high route a second advantage.
	_spawn_group(&"d54m5_horde", &"xeno", &"horde", 0.0)
	_spawn_group(&"d54m5_horde_bloater", &"bloater", &"horde", 1.2)
	_spawn_group(&"d54m5_horde_brute", &"elite", &"horde", 1.85)
	if brake_used:
		_fired[&"flank"] = true


func _depart() -> void:
	if departed or player.locked:
		return
	departed = true
	orders.transmission.message("field.taps", 1.9, orders.get_node("Rail/Knock"))
	alive_at_departure = alive_count()
	stats["alive_at_departure"] = alive_at_departure
	stats["depart_at"] = snappedf(_clock, 0.1)
	_queue.clear()
	_fired[&"flank"] = true
	player.invulnerable = true
	cart.speed = ride_speed
	cart.start()
	_calm_enemies()
	_set_phase(&"ride")
	_carriage.depart()


# Safe passage begins only after the real boarding hold. A last pursuer
# caught on the train can no longer body-block a passenger on a bend.
# The exception belongs to that pursuer and dies with the encounter.
func _calm_enemies() -> void:
	super._calm_enemies()
	for actor in encounters.get_children():
		if actor is PhysicsBody3D and actor.has_method("is_alive"):
			actor.add_collision_exception_with(player)


func is_aboard() -> bool:
	if super.is_aboard():
		return true
	if not departed or player == null or not player.alive:
		return false
	# The cart advances before the rider's platform velocity is applied.
	# Cover the step plus platform contact jitter only after departure.
	# Keep a small margin while braking so the edge cannot pump the brakes.
	var spot: Vector3 = cart.to_local(player.global_position)
	var travel: float = cart.current_speed / float(Engine.physics_ticks_per_second)
	var tail: float = 3.25 + clampf(travel + 0.06, 0.10, 0.16)
	return (
		spot.z > 3.25 and spot.z <= tail and absf(spot.x) <= 1.35
		and spot.y >= 0.7 and spot.y <= 2.6
	)


func _update_ride() -> void:
	var before: bool = bridge_fallen
	super._update_ride()
	if bridge_fallen and not before:
		_carriage.fall()
		stats["bridge_fallen"] = true
		_dial.drop()


func _finish() -> void:
	if _ending or finished_run:
		return
	_ending = true
	cart.halt()
	if player.locked:
		_opening_step = Order.SUNRISE
	else:
		_begin(Order.SUNRISE)


func restore_checkpoint(new_player: FpsPlayer) -> void:
	if not has_checkpoint():
		return
	_ending = false
	_seat_reported = false
	_left_clear = false
	_arrival_called = false
	_opening_step = -1
	_rider_lost = 0.0
	_past_corner = false
	_last_section = -1
	# Recover from the saved checkpoint, even after a delayed bridge signal.
	lever_pulled = checkpoint_id == &"bridge"
	core_loaded = true
	lever.set_enabled(false)
	for actor: Node in encounters.get_children():
		if actor.has_method(&"is_alive"):
			actor.process_mode = Node.PROCESS_MODE_DISABLED
			encounters.remove_child(actor)
			actor.queue_free()
	super.restore_checkpoint(new_player)
	brake.set_enabled(false)
	if brake_used:
		brake.mark_used()
	step = Order.GATE if lever_pulled else Order.VOICES
	orders.restore(step)
	stats["alive_at_departure"] = -1
	stats["bridge_fallen"] = false
	_dial.restore(core_loaded, brake_used, bridge_down)
	_carriage.restore()
	_pose()


func _scene(path: String) -> PackedScene:
	if CAST.has(path):
		return FIELD.CREATURES[CAST[path]]
	return super._scene(path)


func _spawn_opening() -> void:
	super._spawn_opening()
	# Use every fountain approach. Keep two perches above and leave room
	# under the live cap for the east guard when the player runs through.
	var staged: Array[Dictionary] = []
	var count: Dictionary = {&"yard": 0, &"wing": 0}
	for item: Dictionary in _queue:
		var section: StringName = item["segment"]
		var slot: int = count[section]
		if slot >= (6 if section == &"yard" else 2):
			continue
		item["at"] = (0.35 if section == &"yard" else 0.65) + slot * 0.16
		staged.append(item)
		count[section] = slot + 1
	_queue = staged


func _spawn_enemy(pos: Vector3, kind: StringName, segment: StringName, notice: bool) -> Node3D:
	# Keep the field roster, target and accounting but omit the old campaign's
	# tutorial card. The gate lamp and field telegraph are the warning here.
	var actor: Node3D = super._spawn_enemy(pos, kind, segment, false)
	if notice:
		if actor.has_method(&"setup_swarm"):
			actor.call(&"setup_swarm", player, false, Vector3.INF)
		else:
			actor.call(&"_notice", player)
	return actor


func objective_info() -> Dictionary:
	var id: StringName = current_step()
	if player == null or id == &"m5_core":
		return _to_platform(id, Vector3(0, 4, 26) if player == null else player.global_position)
	var pos: Vector3 = player.global_position
	match id:
		&"m5_lever":
			if not lever.enabled:
				return _guard(id, pos)
			return _info(id, GameText.text("dawn.pull", "Lower the bridge at the east tower", {}), lever)
		&"m5_bridge", &"m5_board":
			return _to_deck(id, pos)
		&"m5_ride":
			var ride: Dictionary
			if is_aboard():
				ride = _info(id, GameText.text("dawn.ride", "Train moving · East bank ahead", {}), null)
			else:
				ride = _info(id, GameText.text("dawn.rejoin", "Train stopped · Get back on", {}), board_point)
			ride["progress"] = ride_ratio()
			return ride
	return _info(&"done", GameText.text("dawn.done", "All 48 aboard", {}), null)


func _guard(id: StringName, pos: Vector3) -> Dictionary:
	var nearest: Node3D = $"../Gates/GateE"
	var distance: float = INF
	var remaining: int = 0
	for actor: Node in encounters.get_children():
		if not actor is Node3D:
			continue
		if actor.get_meta(&"segment", &"") != &"lever" or not actor.has_method(&"is_alive") or not actor.call(&"is_alive"):
			continue
		remaining += 1
		var square: float = pos.distance_squared_to(actor.global_position)
		if square < distance:
			nearest = actor
			distance = square
	for item: Dictionary in _queue:
		if item["segment"] == &"lever":
			remaining += 1
	if remaining <= 0:
		return _info(id, GameText.text("dawn.pull", "Lower the bridge at the east tower", {}), lever)
	return _info(id, GameText.text("dawn.guard", "Clear the east gate · {count} left", {"count": remaining}), nearest)


func _to_platform(id: StringName, pos: Vector3) -> Dictionary:
	var way: Node3D = $"../Waypoints"
	# Keep pointing around the rail through small strafes at the bend.
	# Going back towards the brake or down to the yard starts a new approach.
	if pos.z > -20.20 or pos.x >= -13.6 or pos.y <= 3.1:
		_past_corner = false
	elif pos.z <= -20.74 or pos.x >= -15.6:
		_past_corner = true
	if pos.y > 3.1 and pos.z > 21.2:
		if pos.x <= -8.2:
			var gallery: Node3D = way.get_node("WingTop") if pos.x < -15.7 else _marks.get_node("Gallery")
			return _info(id, GameText.text("dawn.wing", "Follow the upper gallery", {}), gallery)
		if pos.z > 22.85 or absf(pos.x - 3.0) > 1.63:
			return _info(id, GameText.text("dawn.fork", "Tower ahead · Optional brake on the left", {}), _marks.get_node("Yard"))
	if pos.y > 3.1 and pos.x < -13.6:
		if not brake_used and pos.z > -18.6:
			return _info(id, GameText.text("dawn.bonus", "Optional · Drop the counterweight to lower the bridge 3 s faster", {}), brake)
		var top: String = "RampTop"
		if pos.z > -17.0 and pos.x > -19.1:
			top = "WingBend"
		elif not _past_corner and pos.x < -15.6:
			top = "WingCorner"
		return _info(id, GameText.text("dawn.top", "Turn onto the gallery ramp", {}), _marks.get_node(top))
	if pos.x < -9.0 and pos.z < -5.7:
		return _info(id, GameText.text("dawn.west", "Descend to the west platform", {}), way.get_node("WingFoot"))
	if pos.z > 1.15 and absf(pos.x) < 9.0:
		if pos.z > 11.0 and pos.y > 0.45:
			return _info(id, GameText.text("dawn.down", "Descend the yard ramp", {}), _marks.get_node("Ramp"))
		# Stay on the selected side until the rim is fully behind the player.
		var bend: String = "Curve" if pos.z > 7.5 and pos.x > -1.55 and pos.x < 5.66 else "Fountain"
		bend += "Right" if pos.x > 2.0 else "Left"
		return _info(id, GameText.text("dawn.rim", "Pass either side of the fountain", {}), _marks.get_node(bend))
	if pos.z < -7.0 or absf(pos.x) > 7.8:
		var side: String = "WestFoot" if pos.x < 0.0 else "EastFoot"
		var foot: Node3D = _marks.get_node(side)
		# A rounded 0 m marker should pass the eye on to the cradle.
		# Keep the intermediate target when approaching from the far side.
		if pos.distance_squared_to(foot.global_position) > 1.44:
			return _info(id, GameText.text("dawn.ramp", "Climb to the station cradle", {}), foot)
	return _info(id, GameText.text("dawn.voices", "Insert the cylinder at the tower", {}), socket)


func _to_deck(id: StringName, pos: Vector3) -> Dictionary:
	var target: Node3D = board_point
	if pos.z < -7.0 and absf(pos.x) > 1.45:
		if pos.x > 0.0:
			target = _marks.get_node("EastTurn" if pos.z < -10.3 else "EastFoot")
		else:
			target = _marks.get_node("WestFoot")
	elif absf(pos.x) > 2.5 or pos.z > -2.0:
		target = $"../Waypoints/PlatformTop"
	var info: Dictionary
	if not bridge_down:
		if is_aboard():
			info = _info(id, GameText.text("dawn.wait", "Aboard · Wait for the bridge", {}), null)
		else:
			info = _info(id, GameText.text("dawn.lower", "Bridge lowering · Back to deck", {}), target)
		info["progress"] = bridge.progress()
	elif is_aboard():
		info = _info(id, GameText.text("dawn.hold", "Hold the rear deck to depart", {}), null)
		info["progress"] = clampf(board_time / board_hold, 0.0, 1.0)
	else:
		info = _info(id, GameText.text("dawn.board", "Get on the train", {}), target)
	return info
