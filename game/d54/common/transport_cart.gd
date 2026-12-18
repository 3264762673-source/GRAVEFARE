class_name D54TransportCart
extends AnimatableBody3D
## Shared D-54 armoured transport cart (M3 escort, M5 boarding). Owner: D54-M3.
##
## The cart rides a `Path3D` (`path_node`, or `set_path()`): it samples the curve itself (two
## virtual bogies `bogie_half_spacing` ahead / behind give the heading), so it needs no
## PathFollow3D child and works with any Path3D in the level. The cart's forward is -Z. The root is
## an `AnimatableBody3D` (`sync_to_physics` on): the pose advances in `_physics_process`, so a
## player standing on the deck rides along (M5 boarding). Collision layer 1 (world).
##
## Interface (other cards rely on it; keep it stable):
##   set_path(path3d) / rail_path() choose / read the Path3D.
##   start() / resume()        run at `speed`; resume() also leaves the stop it waits at.
##   halt()                    brake to a standstill without a stop id (stays resumable).
##   stop_at(progress_m, id)   brake to a standstill exactly at that track distance (metres from
##                             the path start) and emit `arrived(id)`; several stops may be queued.
##                             Returns false (ignored) when the point is already behind the cart.
##   clear_stop(id)            drop a queued stop (for example a switch thrown before the cart came).
##   has_stop(id), waiting_at() -> StringName (&"" unless parked at a stop).
##   progress_ratio() -> float 0..1 along the path; progress_m (metres); track_length().
##   snap_to(progress_m)       teleport along the path (checkpoint restore), no signal.
##   health / max_health; take_damage(amount, from); take_bite(amount, from) + accepts_bites()
##                             (decoy contract of BastionRaider: raiders bite the cart);
##                             health_ratio(); repair(); is_disabled().
##   At 0 health the cart stops and smokes (`disabled`); with `auto_repair` it repairs itself once
##   no live enemy stood within `repair_clear_radius` for `repair_delay` s, refills over
##   `repair_seconds` and emits `repaired`, then carries on (never a failure).
##   aim_point() (enemy aim / objective marker height), nose_point() (front of the cart).
##   The end of the path is an implicit stop: reaching it emits `arrived(&"end")` once.
##   `state`: idle, moving, waiting, blocked, disabled, repairing, end.
## A player standing on the track just ahead (FrontSensor, mask = player layer) holds the cart
## (`blocked`) instead of pushing through him; enemies are shoved aside by the body. Movement only depends on physics delta (reproducible checks).

signal arrived(stop_id: StringName)
signal disabled()
signal repaired()
signal damaged(amount: float)
signal state_changed(state: StringName)

## Path3D to ride (relative to this node). Empty: call set_path() before start().
@export var path_node: NodePath
## Cruise speed (m/s).
@export var speed: float = 2.4
## Speed gained per second when starting (m/s²).
@export var acceleration: float = 1.2
## Deceleration used to stop at a stop or obstacle (m/s²).
@export var braking: float = 1.6
## Track distance (m) the cart sits at when the level starts.
@export var start_progress_m: float = 0.0
## Run as soon as the cart enters the tree (otherwise wait for start()).
@export var auto_start: bool = false
@export var max_health: float = 240.0
@export var auto_repair: bool = true
@export var repair_clear_radius: float = 14.0
@export var repair_delay: float = 2.5
@export var repair_seconds: float = 3.0
## Hold the cart while a player / enemy body is inside FrontSensor.
@export var obstacle_wait: bool = true
## Distance (m) from the cart centre to each virtual bogie (heading on curves).
@export var bogie_half_spacing: float = 2.2
@export var beacon_moving: Color = Color(0.35, 1.0, 0.45)
@export var beacon_waiting: Color = Color(1.0, 0.7, 0.15)
@export var beacon_disabled: Color = Color(1.0, 0.15, 0.1)
@export var beacon_repairing: Color = Color(0.3, 0.7, 1.0)

var health: float = 240.0
var progress_m: float = 0.0
var current_speed: float = 0.0
var state: StringName = &"idle"
## Seconds of travel (moving state) since the level started (checks / stats).
var travel_time: float = 0.0

var _path: Path3D
var _wants_run: bool = false
var _stops: Array[Dictionary] = []
var _waiting_id: StringName = &""
var _end_sent: bool = false
var _clear_time: float = 0.0
var _scan_left: float = 0.0
var _enemy_near: bool = false
var _last_fwd: Vector3 = Vector3.FORWARD

@onready var _sensor: Area3D = get_node_or_null("FrontSensor") as Area3D
@onready var _smoke: CPUParticles3D = get_node_or_null("Smoke") as CPUParticles3D
@onready var _bars: Node3D = get_node_or_null("Bars") as Node3D
@onready var _health_bar: MeshInstance3D = get_node_or_null("Bars/Health") as MeshInstance3D
@onready var _beacon: MeshInstance3D = get_node_or_null("Beacon") as MeshInstance3D


func _ready() -> void:
	add_to_group(&"d54_cart")
	health = max_health
	progress_m = start_progress_m
	if not path_node.is_empty():
		set_path(get_node_or_null(path_node) as Path3D)
	if auto_start:
		start()
	_refresh()


## Ride this Path3D from now on (keeps progress_m, re-poses the cart).
func set_path(path: Path3D) -> void:
	_path = path
	if _path != null and _path.curve != null:
		progress_m = clampf(progress_m, 0.0, track_length())
		_teleport_pose()


func rail_path() -> Path3D:
	return _path


func track_length() -> float:
	if _path == null or _path.curve == null:
		return 0.0
	return _path.curve.get_baked_length()


func progress_ratio() -> float:
	var length := track_length()
	return clampf(progress_m / length, 0.0, 1.0) if length > 0.0 else 0.0


func start() -> void:
	resume()


## Run (again). Leaves the stop the cart is parked at; a disabled cart runs once repaired.
func resume() -> void:
	_wants_run = true
	if _waiting_id != &"":
		_waiting_id = &""
	if state == &"idle" or state == &"waiting":
		_set_state(&"moving")


## Brake to a standstill (no stop id, no signal). resume() continues.
func halt() -> void:
	_wants_run = false


func is_running() -> bool:
	return _wants_run


## Queue a stop at `at_m` metres along the path. Returns false when it is behind the cart.
func stop_at(at_m: float, stop_id: StringName) -> bool:
	clear_stop(stop_id)
	if at_m < progress_m - 0.01:
		return false
	_stops.append({ "at": clampf(at_m, 0.0, maxf(track_length(), at_m)), "id": stop_id })
	_stops.sort_custom(
			func(a: Dictionary, b: Dictionary) -> bool: return float(a["at"]) < float(b["at"])
	)
	return true


func clear_stop(stop_id: StringName) -> void:
	_stops = _stops.filter(func(s: Dictionary) -> bool: return s["id"] != stop_id)


func clear_all_stops() -> void:
	_stops.clear()


func has_stop(stop_id: StringName) -> bool:
	for s in _stops:
		if s["id"] == stop_id:
			return true
	return false


## Id of the stop the cart is parked at (&"" while moving or not at a stop).
func waiting_at() -> StringName:
	return _waiting_id


func is_moving() -> bool:
	return current_speed > 0.01


func is_disabled() -> bool:
	return state == &"disabled" or state == &"repairing"


func at_end() -> bool:
	return _end_sent


## Teleport to `at_m` metres along the path (checkpoint restore). Speed 0, no signals; queued
## stops behind the new position are dropped. Does not change health or the run flag.
func snap_to(at_m: float) -> void:
	progress_m = clampf(at_m, 0.0, track_length())
	current_speed = 0.0
	_waiting_id = &""
	_end_sent = progress_m >= track_length() - 0.01 and track_length() > 0.0
	_stops = _stops.filter(func(s: Dictionary) -> bool: return float(s["at"]) >= progress_m - 0.01)
	_teleport_pose()
	if not is_disabled():
		_set_state(&"end" if _end_sent else (&"moving" if _wants_run else &"idle"))


## Full checkpoint reset of the vehicle: position, full health, no smoke, run flag.
func restore_state(at_m: float, running: bool) -> void:
	health = max_health
	_clear_time = 0.0
	_set_smoke(false)
	_wants_run = running
	state = &"idle"
	snap_to(at_m)
	_refresh()


func health_ratio() -> float:
	return clampf(health / maxf(max_health, 0.01), 0.0, 1.0)


func take_damage(amount: float, _from: Node3D = null) -> void:
	if amount <= 0.0 or is_disabled():
		return
	health = maxf(0.0, health - amount)
	damaged.emit(amount)
	if health <= 0.0:
		current_speed = 0.0
		_clear_time = 0.0
		_set_smoke(true)
		_set_state(&"disabled")
		disabled.emit()
	_refresh()


## BastionRaider decoy contract: raiders bite the cart while it can still be hurt.
func accepts_bites() -> bool:
	return not is_disabled() and health > 0.0 and not _end_sent


func take_bite(amount: float, from: Node3D) -> void:
	take_damage(amount, from)


## Instant full repair (auto repair calls it at the end of its refill).
func repair() -> void:
	health = max_health
	_set_smoke(false)
	_clear_time = 0.0
	if _end_sent:
		_set_state(&"end")
	elif _waiting_id != &"":
		_set_state(&"waiting")
	else:
		_set_state(&"moving" if _wants_run else &"idle")
	repaired.emit()
	_refresh()


func aim_point() -> Vector3:
	return global_position + Vector3(0, 2.2, 0)


## World position of the cart's nose (front bumper, chest height).
func nose_point() -> Vector3:
	return global_transform * Vector3(0, 1.6, -3.4)


## Seconds the cart needs to cover `metres` at cruise speed (planning helper).
func eta(metres: float) -> float:
	return metres / maxf(speed, 0.01)


func _physics_process(delta: float) -> void:
	if _path == null or _path.curve == null:
		return
	if is_disabled():
		_update_repair(delta)
		return
	if _end_sent:
		return
	var length := track_length()
	var target := speed if _wants_run and _waiting_id == &"" else 0.0
	var blocked := false
	if target > 0.0 and obstacle_wait and _front_blocked():
		target = 0.0
		blocked = true
	var stop_d := INF
	var stop_id := &""
	for s in _stops:
		if float(s["at"]) >= progress_m - 0.001:
			stop_d = float(s["at"]) - progress_m
			stop_id = s["id"]
			break
	var end_d := length - progress_m
	if end_d < stop_d:
		stop_d = end_d
		stop_id = &"end"
	if target > 0.0:
		var limit := maxf(sqrt(2.0 * braking * maxf(stop_d, 0.0)), 0.2)
		current_speed = minf(move_toward(current_speed, target, acceleration * delta), limit)
	else:
		current_speed = move_toward(current_speed, 0.0, braking * 2.0 * delta)
	var step := current_speed * delta
	if target > 0.0 and step >= stop_d:
		progress_m += maxf(stop_d, 0.0)
		current_speed = 0.0
		_pose()
		_arrive(stop_id)
		return
	progress_m = minf(progress_m + step, length)
	if current_speed > 0.0:
		travel_time += delta
	_pose()
	if blocked and current_speed <= 0.01:
		_set_state(&"blocked")
	elif _waiting_id == &"" and _wants_run:
		_set_state(&"moving")
	elif not _wants_run and current_speed <= 0.01:
		_set_state(&"idle")


func _arrive(stop_id: StringName) -> void:
	if stop_id == &"end":
		_end_sent = true
		_stops.clear()
		_set_state(&"end")
	else:
		clear_stop(stop_id)
		_waiting_id = stop_id
		_set_state(&"waiting")
	_refresh()
	arrived.emit(stop_id)


func _front_blocked() -> bool:
	if _sensor == null:
		return false
	for body in _sensor.get_overlapping_bodies():
		if body == self:
			continue
		if body.has_method(&"is_alive") and not bool(body.call(&"is_alive")):
			continue
		var alive_value: Variant = body.get(&"alive")
		if alive_value is bool and not bool(alive_value):
			continue
		return true
	return false


func _update_repair(delta: float) -> void:
	if not auto_repair:
		return
	if state == &"disabled":
		_scan_left -= delta
		if _scan_left <= 0.0:
			_scan_left = 0.25
			_enemy_near = _hostile_near()
		_clear_time = 0.0 if _enemy_near else _clear_time + delta
		if _clear_time >= repair_delay:
			_set_state(&"repairing")
			_refresh()
		return
	# Repairing: refill; a returning enemy pauses the refill (not the progress made).
	_scan_left -= delta
	if _scan_left <= 0.0:
		_scan_left = 0.25
		_enemy_near = _hostile_near()
	if _enemy_near:
		return
	health = minf(max_health, health + max_health * delta / maxf(repair_seconds, 0.05))
	_refresh()
	if health >= max_health:
		repair()


func _hostile_near() -> bool:
	for node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy := node as Node3D
		if enemy == null or not enemy.is_inside_tree():
			continue
		if enemy.has_method(&"is_alive") and not bool(enemy.call(&"is_alive")):
			continue
		if enemy.global_position.distance_to(global_position) <= repair_clear_radius:
			return true
	return false


func _pose_transform() -> Transform3D:
	var curve := _path.curve
	var length := curve.get_baked_length()
	var at := clampf(progress_m, 0.0, length)
	var p := curve.sample_baked(at, true)
	var front := curve.sample_baked(clampf(at + bogie_half_spacing, 0.0, length), true)
	var rear := curve.sample_baked(clampf(at - bogie_half_spacing, 0.0, length), true)
	var fwd := front - rear
	fwd.y = 0.0
	if fwd.length() > 0.001:
		_last_fwd = fwd.normalized()
	return _path.global_transform * Transform3D(Basis.looking_at(_last_fwd, Vector3.UP), p)


func _pose() -> void:
	# One transform write per tick: sync_to_physics turns it into a kinematic move (riders follow).
	global_transform = _pose_transform()


func _teleport_pose() -> void:
	if not is_inside_tree():
		return
	if sync_to_physics:
		sync_to_physics = false
		global_transform = _pose_transform()
		sync_to_physics = true
	else:
		global_transform = _pose_transform()


func _set_state(next: StringName) -> void:
	if state == next:
		return
	state = next
	_refresh()
	state_changed.emit(next)


func _set_smoke(on: bool) -> void:
	if _smoke == null:
		return
	_smoke.emitting = on


func _refresh() -> void:
	if not is_node_ready():
		return
	if _bars != null:
		_bars.visible = health < max_health - 0.01 or is_disabled()
	if _health_bar != null and _health_bar.material_override is ShaderMaterial:
		(
				_health_bar.material_override as ShaderMaterial
		).set_shader_parameter(&"ratio", health_ratio())
	if _beacon != null and _beacon.material_override is StandardMaterial3D:
		var color := beacon_moving
		match state:
			&"disabled":
				color = beacon_disabled
			&"repairing":
				color = beacon_repairing
			&"waiting", &"blocked", &"idle", &"end":
				color = beacon_waiting
		var mat := _beacon.material_override as StandardMaterial3D
		mat.albedo_color = color
		mat.emission = color
