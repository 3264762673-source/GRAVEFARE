extends Node
## Briefly frame the next walkable turn with the player's own camera. No
## teleport, pause, input lock, enemy tracking or return to a saved angle.

signal located

# Only authored hand-offs can initiate a turn. Never repeat one because a
# counter changed, an enemy died nearby, or a moving waypoint crossed a lane.
const HANDOFFS: Array[StringName] = [
	&"d54_m1_lever", &"d54_m1_relay", &"d54_m1_exit",
	&"d54_m2_second", &"d54_m2_exit", &"m3_switch1", &"m3_switch2", &"m3_lift",
	&"d54_m4_core", &"d54_m4_lift", &"d54_m4_lever", &"d54_m4_evac",
	&"m5_lever", &"m5_bridge",
]

@export_range(0.1, 0.8, 0.05) var settle_seconds := 0.35
@export_range(15.0, 140.0, 5.0) var auto_degrees := 95.0
@export_range(90.0, 330.0, 10.0) var degrees_per_second := 190.0
@export_range(5.0, 30.0, 1.0) var threat_radius := 12.0

@onready var _orders: Node3D = $".."
@onready var _lights: MultiMeshInstance3D = $"../RouteLights"
var _previous: StringName
var _seen: Dictionary[StringName, bool] = {}
var _candidate := 0
var _slot := 0
var _manual := false
var _wait := 0.0
var _age := 0.0
var _length := 0.0
var _expected := Vector2.ZERO
var _start := Vector2.ZERO
var _health := 0.0
var _cooldown := 0.0


func reset() -> void:
	_previous = &""
	_candidate = 0
	_cooldown = 0.0


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		_candidate = 0


func guiding() -> bool:
	return _candidate != 0 and _wait <= 0.0


func _can_read(player: FpsPlayer) -> bool:
	return (is_instance_valid(player) and player.alive and not player.locked
			and not get_tree().paused and not _orders.blocks_play()
			and _orders._game.gameplay_hud_visible() and not _orders._touch._blocked()
			and player.camera.is_current() and player.input_owner in [&"desktop", &"touch"])


func _busy(player: FpsPlayer) -> bool:
	var input := player.intent
	return (input.fire or input.fire_pressed or input.aim or input.melee or input.kick
			or input.dodge or input.interact or input.jump or input.reload or input.block
			or not input.look.is_zero_approx() or _orders._touch._look_index >= 0
			or _orders._touch._fingers.find_key(&"throw") != null or player.is_dodging()
			or player.melee_magnet_active() or player.weapons.cutting
			or player.weapons.swinging or player.weapons.reloading
			or player.camera.aim_amount() > 0.05 or _orders._game.desktop_input.blocked)


func _threatened(player: FpsPlayer) -> bool:
	for actor: Node in get_tree().get_nodes_in_group(&"enemy"):
		if actor is Node3D and actor.has_method(&"is_alive") and actor.is_alive():
			if player.global_position.distance_squared_to(actor.global_position) < threat_radius ** 2:
				return true
	return false


func _eligible(slot: int) -> bool:
	var stop: Node3D = _lights.live_stop(slot)
	return (is_instance_valid(stop) and not _lights.hold and not stop.has_method(&"is_alive")
			and _lights.step_id != &"m5_ride")


# Use the first significant corner in the existing plan. The pin on a closed
# door can be behind the wall; looking down the corridor is more useful.
func _point(player: FpsPlayer, slot: int) -> Vector3:
	var stop: Node3D = _lights.live_stop(slot)
	var path: PackedVector3Array = _lights.trails[slot]
	for i in range(1, path.size() - 1):
		var p := path[i]
		var d := p - player.global_position
		if Vector2(d.x, d.z).length_squared() < 3.24:
			continue
		var next := path[i + 1] - p
		if Vector2(d.x, d.z).normalized().dot(Vector2(next.x, next.z).normalized()) < 0.95:
			return p + Vector3.UP * 1.3
	if path.size() > 1 and path[-1].distance_squared_to(stop.global_position) > 6.25:
		# During a crossing the navmesh ends at the lip of the gap.
		return path[-1] + Vector3.UP * 1.25
	if stop.has_method(&"aim_point"):
		return stop.aim_point()
	return stop.global_position + Vector3.UP * 1.3


func _angles(player: FpsPlayer, slot: int) -> Vector2:
	var ray := _point(player, slot) - player.eye_position()
	var flat := Vector2(ray.x, ray.z).length()
	if flat < 0.85:
		return Vector2.INF
	return Vector2(atan2(-ray.x, -ray.z), clampf(atan2(ray.y, flat), -0.36, 0.24))


func request() -> void:
	var player: FpsPlayer = _orders._player
	if not _can_read(player):
		return
	if _orders._game.campaign_metrics != null:
		_orders._game.campaign_metrics.guidance()
	_candidate = 0
	_cooldown = 2.0
	located.emit()
	if _busy(player) or not _eligible(0) or _orders._game.objective.step_id != _lights.step_id:
		return
	var choice := 0
	if _lights.fork and _eligible(1):
		# Respect the side of the furnace the player is already looking at.
		var eye := player.eye_position()
		var forward := -player.global_basis.z
		if forward.dot(eye.direction_to(_point(player, 1))) > forward.dot(eye.direction_to(_point(player, 0))):
			choice = 1
	_begin(player, choice, true)


func _begin(player: FpsPlayer, slot: int, manual: bool) -> void:
	var goal := _angles(player, slot)
	if not goal.is_finite():
		return
	_start = Vector2(player.rotation.y, player.pitch)
	var turn := absf(angle_difference(_start.x, goal.x))
	if not manual and (turn < deg_to_rad(10.0) or turn > deg_to_rad(auto_degrees)):
		return
	_slot = slot
	_manual = manual
	_candidate = _lights.live_stop(slot).get_instance_id()
	_expected = _start
	_age = 0.0
	_wait = 0.0 if manual else settle_seconds
	_length = clampf(turn / deg_to_rad(degrees_per_second) + 0.18, 0.28, 1.15)
	_health = player.health + player.armor


func _handoff_ready(step: StringName) -> bool:
	if _lights.fork or not _eligible(0):
		return false
	var stop: Node3D = _lights.live_stop(0)
	if step in [&"m3_switch1", &"m3_switch2", &"d54_m4_lever", &"m5_lever"]:
		return stop is D54LeverSwitch and stop.enabled and not stop.used
	if step == &"m3_lift":
		return stop == _orders.get_node(^"../Mission").lift_stand
	return true


func _physics_process(delta: float) -> void:
	var player: FpsPlayer = _orders._player
	if not _can_read(player):
		_candidate = 0
		return
	var goal: ObjectiveState = _orders._game.objective
	var step: StringName = _lights.step_id
	if step == &"" or goal.step_id != step or goal.level != _orders.get_parent():
		_candidate = 0
		return
	_cooldown = maxf(0.0, _cooldown - delta)
	if _previous != step:
		_candidate = 0
		if _previous == &"":
			_seen[step] = true
		_previous = step
	# Killing the last guard can reveal the lever without changing the
	# objective ID. A touch on the map always has priority over this hand-off.
	if step in HANDOFFS and not _seen.has(step) and _handoff_ready(step):
		_seen[step] = true
		if _candidate == 0 and _cooldown <= 0.0 and _orders._game.settings.camera_strength > 0.0:
			_begin(player, 0, false)
	if _candidate == 0:
		return
	# Check the actual look as well as intent. Desktop mouse events can have
	# already reached apply_look_delta between this tick and the previous one.
	var actual := Vector2(player.rotation.y, player.pitch)
	if (not _eligible(_slot) or _lights.live_stop(_slot).get_instance_id() != _candidate
			or _busy(player) or actual.distance_squared_to(_expected) > 0.00000001
			or player.health + player.armor < _health):
		_candidate = 0
		return
	if not _manual:
		if (player.intent.move.length_squared() > 0.03 or _orders._game.settings.camera_strength <= 0.0
				or _threatened(player)):
			_candidate = 0
			return
		if _wait > 0.0:
			_wait -= delta
			if _wait > 0.0:
				return
			_cooldown = 2.0
			located.emit()
	var to := _angles(player, _slot)
	if not to.is_finite():
		_candidate = 0
		return
	_age += delta
	var weight := smoothstep(0.0, _length, _age)
	var yaw := lerp_angle(_start.x, to.x, weight)
	var pitch := lerpf(_start.y, to.y, weight)
	var look := Vector2(angle_difference(yaw, actual.x), actual.y - pitch)
	player.apply_look_delta(look.limit_length(deg_to_rad(310.0) * delta))
	_expected = Vector2(player.rotation.y, player.pitch)
	if _age >= _length + 0.14:
		_candidate = 0
