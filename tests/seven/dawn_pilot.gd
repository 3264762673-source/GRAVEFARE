extends "res://tests/d54/m5_check.gd"
## Unassisted First Light traversal alongside dawn_route.gd. Use route=wing
## at the fork or route=yard for the default ramp. Add ride=step_off to
## interrupt the boarding hold and then walk off the moving train.
## Follow field objectives instead of the old campaign's boarding detour.

const Archive = preload("res://tests/seven/archive_pilot.gd")

var _saw_board: bool = false
var _step_off: bool = false
var _leaving: bool = false
var _cancelled_hold: bool = false
var _departure: float = -1.0
var _braked: bool = false
var _stopped: bool = false
var _resumed: bool = false
var _bounds_ok: bool = true
var _pursuit: Array[float] = []


func _run() -> void:
	u = Util.new(self)
	route = _arg("route", "yard")
	await Archive.FieldRun.new().run(self, 5, ["yard", "wing"], "DAWN_PILOT_RESULT")


func _prepare_route() -> void:
	cart = level.get_node("Track/Cart")
	_step_off = _arg("ride", "still") == "step_off"
	mission.encounters.child_entered_tree.connect(_pursuer)


func _pursuer(actor: Node) -> void:
	if actor.get_meta(&"segment", &"") == &"pursuit":
		_pursuit.append(mission.bridge.progress())
		u.check(mission.lever_pulled and not mission.departed, "pursuit before evacuation")


func _goal_node() -> Node3D:
	var p: Vector3 = player.global_position
	if route == "wing" and mission.current_step() == &"m5_core" and p.z > 21.2 and p.x > -8.2:
		return level.get_node("DawnMarks/Gallery")
	var mark := objective.get("target") as Node3D
	return mark if is_instance_valid(mark) else null


func _board_goal_position() -> Vector3:
	# Enable the pilot's final approach steering. Never supply intermediate
	# coordinates that a player following the actual marker would not see.
	_board_stage = 2
	var mark: Node3D = _goal_node()
	return mark.global_position if mark != null else player.global_position


func _pilot(dt: float) -> void:
	super._pilot(dt)
	if player.locked:
		return
	var spot: Vector3 = cart.to_local(player.global_position)
	if mission.is_aboard():
		if spot.y < 0.7 or spot.y > 2.6:
			_bounds_ok = false
		if not mission.departed and (absf(spot.x) > 1.35 or spot.z < -1.2 or spot.z > 3.25):
			_bounds_ok = false
	if mission.departed:
		_ride(spot)
		return
	if _step_off and not _cancelled_hold:
		if mission.board_time > 0.35:
			_leaving = true
		if _leaving:
			if spot.z < 3.7:
				_back_off()
				return
			_cancelled_hold = mission.board_time == 0.0 and not mission.is_aboard()
	var mark: Node3D = _goal_node()
	if mark == mission.board_point:
		_saw_board = true
	if mark is Marker3D and not mission.is_aboard():
		_steer_direct(mark.global_position)


func _back_off() -> void:
	intent.clear()
	_steer_direct(player.global_position + cart.global_basis.z * 2.0)


func _ride(spot: Vector3) -> void:
	# A passenger standing still at the rear marker must ride at full speed.
	# Auto-correction by the campaign pilot can conceal repeated brake pulses.
	intent.clear()
	if _departure < 0.0:
		_departure = _game_t
		u.data["boarded_at"] = str(spot)
	if not _step_off or _game_t - _departure < 0.6:
		return
	if int(mission.stats.get("rail_catches", 0)) > 0:
		_resumed = _resumed or (_stopped and mission.is_aboard() and cart.is_running())
		return
	if spot.z < 3.85:
		_back_off()
	if not mission.is_aboard() and not cart.is_running():
		_braked = true
		_stopped = _stopped or cart.current_speed < 0.01


func _verify_route() -> void:
	u.data["pursuit"] = _pursuit
	u.check(_pursuit.size() == (3 if route == "wing" else 5), "counterweight cuts off the flank")
	u.check(mission.stats.get("core_route") == route, "selected route to the cradle")
	u.check(mission.brake_used == (route == "wing"), "gallery counterweight choice")
	u.check(_saw_board and mission.stats.has("depart_at"), "boarded via the marked deck")
	u.check(mission.stats.get("belfry_hidden", false), "rode beyond the belfry")
	u.data["step_off"] = _step_off
	u.data["ride_seconds"] = snappedf(_game_t - _departure, 0.01)
	u.check(_bounds_ok, "strict stationary boarding bounds and deck height")
	var holds: int = int(mission.stats.get("ride_holds", 0))
	var catches: int = int(mission.stats.get("rail_catches", 0))
	if _step_off:
		u.check(_cancelled_hold, "walking back cancels the stationary boarding hold")
		u.check(_braked and _stopped and holds == 1, "walking off brakes the train to a stop once")
		u.check(_resumed and catches == 1, "one rail catch resumes the same journey")
	else:
		u.check(holds == 0 and catches == 0, "hands-off passenger rides without braking or rescue")
