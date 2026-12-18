extends Node

## Server only. Plans bot movement across frames with bounded work per callback.
##
## Requires an existing Typed session and server-owned 3D bots with the Server
## movement preset, using the Model's State and Controls, including
## position/orientation and strafe/forward axes.
## It is not compatible with the default 2D MoveSync scaffold or its integer
## entity IDs. Keep that integration and use SessionServer.spawn_entity() there;
## this planner does not enable or detect Typed setup.
##
## The game's server rules create one planner per session, call start() with the
## current SessionServer and a fixed set of waypoints, call request_plan() when a
## bot needs a destination, and call stop() before the session ends. A plan picks
## the waypoint nearest to where the bot was when planning began; every call then
## re-reads the bot's committed State and steers it toward that waypoint, holding
## still once it has arrived.
##
## The limits below are demonstration values, not calibrated defaults. Measure
## the game (see "Keep server ticks within budget") before choosing its limits.
## UNITS_PER_CALL bounds planning only. Every callback also traverses the full
## roster and refreshes up to MAX_BOTS Controls; measure that additional cost.
## A different refresh schedule must preserve the 8-network-tick Controls lease.

const Model := preload("../simulation/player_model.gd")

## Largest supported roster: requests beyond it are refused. Do not raise this to
## the game's population without measuring the full-roster refresh and frame cost.
const MAX_BOTS := 32
## Largest waypoint set accepted by start().
const MAX_WAYPOINTS := 256
## Planning units run per _physics_process() call.
const UNITS_PER_CALL := 4
## Waypoints examined by one unit; a longer set continues in later units.
const WAYPOINTS_PER_UNIT := 8
## A bot this close to its waypoint, in metres, holds still.
const ARRIVAL_DISTANCE := 0.5
## Consecutive refreshes answered ERR_UNAVAILABLE before a live bot's plan is
## dropped, so an integration problem frees its roster slot and is reported.
const MAX_UNAVAILABLE_CALLS := 120

## Internal per-bot record. Holds the reference as an identity handle only;
## liveness is checked through the server on every use.
class BotPlan extends RefCounted:
	## Internal: the bot this record plans for.
	var bot: EntityRef
	## Internal: the bot's position when this search began.
	var origin := Vector3.ZERO
	## Internal: next waypoint index to examine.
	var cursor := 0
	## Internal: nearest waypoint found so far, or -1.
	var best := -1
	## Internal: squared distance from origin to the nearest waypoint found so far.
	var best_distance := INF
	## Internal: true while waiting in the planning queue.
	var queued := false
	## Internal: true once a destination has been chosen.
	var ready := false
	## Internal: the chosen destination.
	var target := Vector3.ZERO
	## Internal: consecutive refreshes answered ERR_UNAVAILABLE.
	var unavailable := 0

var _server: SessionServer
var _running := false
var _waypoints: Array[Vector3] = []
var _plans: Array[BotPlan] = []
var _queue: Array[BotPlan] = []


## Starts planning for [param server] over a fixed [param waypoints] set, copied
## here; to change the set, stop() and start again. Returns ERR_ALREADY_IN_USE if
## running, ERR_INVALID_PARAMETER for a missing server or an empty set and
## ERR_OUT_OF_MEMORY above MAX_WAYPOINTS.
func start(server: SessionServer, waypoints: Array[Vector3]) -> Error:
	if _running:
		return ERR_ALREADY_IN_USE
	if not is_instance_valid(server) or waypoints.is_empty():
		return ERR_INVALID_PARAMETER
	if waypoints.size() > MAX_WAYPOINTS:
		return ERR_OUT_OF_MEMORY
	_server = server
	_waypoints = waypoints.duplicate()
	_running = true
	return OK


## Stops planning: no further requests are accepted and no plan is applied again.
## Bots fall back to their Controls defaults once the server's lease expires.
func stop() -> void:
	_running = false
	_server = null
	_waypoints.clear()
	_plans.clear()
	_queue.clear()


## Asks for a new destination for [param bot]. A later request for the same bot
## replaces an unfinished search. Returns ERR_UNAVAILABLE when stopped and
## ERR_OUT_OF_MEMORY when the roster is full.
## OK means queued, not validated or moving; the Typed model prerequisites above
## must already hold.
func request_plan(bot: EntityRef) -> Error:
	if not _running or bot == null:
		return ERR_UNAVAILABLE
	var plan := _find(bot)
	if plan == null:
		if _plans.size() >= MAX_BOTS:
			return ERR_OUT_OF_MEMORY
		plan = BotPlan.new()
		plan.bot = bot.copy()
		_plans.append(plan)
	# Restart the search: the latest request wins over an unfinished one. A bot
	# that already has a destination keeps following it until the new one is ready.
	plan.cursor = 0
	plan.best = -1
	plan.best_distance = INF
	if not plan.queued:
		plan.queued = true
		_queue.append(plan)
	return OK


## Number of bots with a record (planning or following a destination).
func roster_size() -> int:
	return _plans.size()


## Number of searches waiting for planning units.
func queued_count() -> int:
	return _queue.size()


func _physics_process(_delta: float) -> void:
	if not _running:
		return
	var units := 0
	while not _queue.is_empty() and units < UNITS_PER_CALL:
		units += 1
		var plan: BotPlan = _queue.pop_front()
		plan.queued = false
		var state := _server.entity_state(plan.bot) as Model.State
		if state == null:
			_remove(plan)
			continue
		if plan.cursor == 0:
			plan.origin = state.position   # compare every waypoint from one position
		var end := mini(plan.cursor + WAYPOINTS_PER_UNIT, _waypoints.size())
		for index in range(plan.cursor, end):
			var distance := plan.origin.distance_squared_to(_waypoints[index])
			if distance < plan.best_distance:
				plan.best = index
				plan.best_distance = distance
		plan.cursor = end
		if plan.cursor < _waypoints.size():
			plan.queued = true
			_queue.append(plan)
		else:
			plan.target = _waypoints[plan.best]
			plan.ready = true
	_steer_all()


## Re-reads every bot with a destination and submits fresh Controls: held Controls
## lapse after a few ticks without a new submission, and the bot may have moved or
## turned. At most MAX_BOTS reads and submissions per call. A plan whose
## submission stays unavailable for MAX_UNAVAILABLE_CALLS calls is dropped with a
## warning; request_plan() can add the bot again.
func _steer_all() -> void:
	for index in range(_plans.size() - 1, -1, -1):
		var plan := _plans[index]
		if not plan.ready:
			continue
		var state := _server.entity_state(plan.bot) as Model.State
		if state == null:
			_remove(plan)
			continue
		var error := _server.set_controls(plan.bot, _steer(state, plan.target))
		if error == OK:
			plan.unavailable = 0
			continue
		if error == ERR_UNAVAILABLE:
			# The bot exists but cannot take Controls now. Retry for a bounded time:
			# a repeat does not prove the problem is temporary.
			plan.unavailable += 1
			if plan.unavailable < MAX_UNAVAILABLE_CALLS:
				continue
			push_warning("Bot controls unavailable for %d calls; dropping the plan" % plan.unavailable)
		else:
			push_warning("Bot controls rejected (%d); dropping the plan" % error)
		_remove(plan)


func _steer(state: Model.State, target: Vector3) -> Model.Controls:
	var controls := Model.Controls.new()
	var offset := target - state.position
	offset.y = 0.0
	if offset.length() <= ARRIVAL_DISTANCE:
		return controls   # arrived: the defaults hold still
	# The model moves along orientation * (strafe, 0, -forward).
	var local := state.orientation.inverse() * offset.normalized()
	controls.strafe = clampf(local.x, -1.0, 1.0)
	controls.forward = clampf(-local.z, -1.0, 1.0)
	return controls


func _find(bot: EntityRef) -> BotPlan:
	for plan in _plans:
		if plan.bot.equals(bot):
			return plan
	return null


func _remove(plan: BotPlan) -> void:
	_plans.erase(plan)
	_queue.erase(plan)
	plan.queued = false


func _exit_tree() -> void:
	stop()
