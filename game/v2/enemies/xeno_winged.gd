extends XenoEnemy
## D40-MONSTERS 飞翼异种 (docs/design_v2.md §18.4): no navmesh. Circles the marine 4-6 m up at
## 7 m/s (rays steer it off pillars), then dives straight at the marine. About 40 % of dives are
## blue (`parry` telegraph, longer windup); the rest are plain grabs (`normal`, blockable).
## The strike lands through the base _try_hit -> FpsPlayer.resolve_enemy_attack. Parried, hit
## during the dive, or shoved: it falls and is grounded (stagger) for `ground_time`, is executable
## (glory kill) and moves like a ground enemy; then it takes off again.
##
## Flight states reuse the base machine: `chase` = circling, `windup` = hover + telegraph,
## `lunge` = the dive, `attack` = grab contact, `stagger` = grounded. Gravity is off while flying.

## Height band (m above the ground under it).
@export var hover_min: float = 4.0
@export var hover_max: float = 6.0
@export var orbit_radius: float = 7.0
@export var fly_speed: float = 7.0
@export var dive_speed: float = 13.0
## Seconds of circling between dives.
@export var dive_interval: float = 2.6
@export var dive_windup_blue: float = 0.6
@export var dive_windup_plain: float = 0.4
@export_range(0.0, 1.0, 0.05) var blue_ratio: float = 0.4
@export var grab_damage: float = 10.0
@export var dive_damage: float = 16.0
@export var ground_time: float = 1.2
## Seconds after take-off before it may dive again.
@export var climb_time: float = 1.0
## Metres kept between the flyer and a ceiling above the hover band.
@export var ceiling_margin: float = 1.4

## &"circle", &"hover", &"dive", &"grounded", &"climb".
var flight: StringName = &"circle"
## Kind of the dive being prepared or flown (&"parry" or &"normal").
var dive_kind: StringName = &"normal"
var dives: int = 0
var _orbit_angle: float = 0.0
var _orbit_dir: float = 1.0
var _dive_timer: float = 0.0
var _dive_target: Vector3 = Vector3.ZERO
var _grounded_left: float = 0.0
var _climb_left: float = 0.0
var _hover_height: float = 5.0
var _avoid_side: float = 0.0
var _next_dive_kind: StringName = &""

@onready var _wings: Node3D = get_node_or_null(^"Model") as Node3D


func _ready() -> void:
	super._ready()
	_orbit_dir = 1.0 if hash(name) % 2 == 0 else -1.0
	_hover_height = lerpf(hover_min, hover_max, float(hash(String(name) + "h") % 100) / 100.0)
	_dive_timer = dive_interval * (0.6 + 0.4 * float(hash(String(name) + "d") % 100) / 100.0)


func _apply_tuning() -> void:
	charger = false
	var tuning_script: Script = load("res://game/v2/v2_tuning.gd") as Script
	fly_speed = float(tuning_script.call(&"number", self, &"v2.winged.speed", fly_speed))
	(
			dive_interval
	) = float(tuning_script.call(&"number", self, &"v2.winged.dive_interval", dive_interval))
	blue_ratio = float(tuning_script.call(&"number", self, &"v2.winged.blue_ratio", blue_ratio))
	ground_time = float(tuning_script.call(&"number", self, &"v2.winged.ground_time", ground_time))
	dive_damage = float(tuning_script.call(&"number", self, &"v2.winged.dive_damage", dive_damage))
	grab_damage = float(tuning_script.call(&"number", self, &"v2.winged.grab_damage", grab_damage))
	var hp: float = float(tuning_script.call(&"number", self, &"v2.winged.health", data.max_health))
	if not is_equal_approx(hp, data.max_health):
		data = data.duplicate() as EnemyData
		data.max_health = hp
		health = hp


## Force the kind of the next dive (checks / scripted encounters): &"parry" or &"normal".
func force_next_dive(kind: StringName) -> void:
	_next_dive_kind = kind
	_dive_timer = 0.0


## Postpone the next dive by `seconds` (checks, scripted fly-bys).
func delay_dive(seconds: float) -> void:
	_dive_timer = seconds


func is_flying() -> bool:
	return flight != &"grounded"


func aim_point() -> Vector3:
	return global_position + Vector3(0, 0.7, 0)


func _physics_process(delta: float) -> void:
	if not is_alive():
		return
	if flight == &"grounded" or state == &"executed":
		_grounded_left = maxf(0.0, _grounded_left - delta)
		super._physics_process(delta)
		if (
				flight == &"grounded"
				and _grounded_left <= 0.0
				and state != &"stagger"
				and state != &"executed"
				and is_alive()
		):
			_take_off()
		return
	_update_presentation_timers(delta)
	_update_disarm(delta)
	_update_defence_timers(delta)
	if _pass_left > 0.0:
		_pass_left -= delta
		if _pass_left <= 0.0:
			collision_layer = 4
			collision_mask = 7
	if _freeze_left > 0.0:
		velocity = Vector3.ZERO
		return
	_state_time += delta
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	if target != null and not target.alive:
		target = null
		_set_state(&"idle")
	var desired := Vector3.ZERO
	match state:
		&"idle":
			_look_for_player()
			desired = _hold_altitude(Vector3.ZERO, delta)
		&"chase":
			desired = _circle(delta)
		&"windup":
			desired = _hover(delta)
		&"lunge":
			desired = _dive(delta)
		&"attack":
			# Grab contact: claw, then climb away.
			if not _hit_done:
				_hit_done = true
				_try_hit(
						grab_damage if attack_kind == &"normal" else dive_damage,
						data.attack_range + 0.6
				)
			desired = Vector3.UP * fly_speed * 0.6
			if is_alive() and state == &"attack" and _state_time >= data.attack_recover:
				_end_dive()
		&"stagger":
			# Hit while airborne (not during a dive): flinch in the air.
			desired = _hold_altitude(Vector3.ZERO, delta)
			if _state_time >= 0.25:
				_set_state(&"chase" if target != null else &"idle")
		_:
			pass
	if not is_alive() or flight == &"grounded":
		return
	velocity = desired
	move_and_slide()


## Orbit the marine at the hover height; count down to the next dive.
func _circle(delta: float) -> Vector3:
	if target == null:
		return Vector3.ZERO
	if _climb_left > 0.0:
		_climb_left -= delta
	else:
		_dive_timer -= delta
	var center := target.global_position
	var rel := global_position - center
	rel.y = 0.0
	if rel.length() > 0.1:
		_orbit_angle = atan2(rel.z, rel.x)
	var fly_y := _flight_height(center)
	# Corridors: shrink the orbit to the free distance from the marine along the orbit direction.
	var radius := _free_radius(center, fly_y, _orbit_angle)
	# Fly the tangent at full speed and steer the radius back toward the orbit.
	var radial := Vector3(cos(_orbit_angle), 0.0, sin(_orbit_angle))
	var tangent := Vector3(-radial.z, 0.0, radial.x) * _orbit_dir
	var radius_error := radius - rel.length()
	var move := (tangent + radial * clampf(radius_error * 0.6, -1.0, 1.0)).normalized() * fly_speed
	move = _avoid(move, delta)
	move.y = clampf((fly_y - global_position.y) * 2.5, -fly_speed, fly_speed)
	_face_dir_flat(
			move if Vector2(move.x, move.z).length() > 0.3
			else target.global_position - global_position,
			delta
	)
	if _dive_timer <= 0.0 and _can_see(target) and _target_distance() <= orbit_radius + 4.0:
		_start_hover()
	return move


func _start_hover() -> void:
	var tokens := AttackTokens.find(self)
	if tokens != null and not tokens.acquire(self, data.token_kind, is_on_screen()):
		_dive_timer = 0.5
		return
	_has_token = tokens != null
	if _next_dive_kind != &"":
		dive_kind = _next_dive_kind
		_next_dive_kind = &""
	else:
		var roll := RandomNumberGenerator.new()
		roll.seed = hash("dive|%s|%d" % [name, dives])
		dive_kind = &"parry" if roll.randf() < blue_ratio else &"normal"
	dives += 1
	_set_state(&"windup")
	windup_time = dive_windup_blue if dive_kind == &"parry" else dive_windup_plain
	telegraph(dive_kind, windup_time)
	_set_flight(&"hover")


## Hover in place facing the marine during the dive windup.
func _hover(delta: float) -> Vector3:
	_face_dir_flat(
			target.global_position - global_position if target != null else -global_basis.z,
			delta
	)
	if _state_time >= (windup_time if windup_time > 0.0 else 0.5):
		if target == null:
			_end_dive()
			return Vector3.ZERO
		_dive_target = target.global_position + Vector3(0, 0.9, 0)
		_lunge_dir = (_dive_target - global_position).normalized()
		var kind := attack_kind
		_set_state(&"lunge")
		attack_kind = kind
		_set_flight(&"dive")
	return Vector3.ZERO


## Straight dive at the point locked when it began; contact = grab, miss = pull up.
func _dive(_delta: float) -> Vector3:
	if target != null:
		var reach := (target.global_position + Vector3(0, 0.9, 0)).distance_to(global_position)
		if reach <= data.attack_range + 0.4:
			var kind := attack_kind
			_set_state(&"attack")
			attack_kind = kind
			return Vector3.ZERO
	var to_point := _dive_target - global_position
	if to_point.length() < 0.5 or _state_time > 1.4 or (is_on_floor() and _state_time > 0.2):
		_end_dive()
		return Vector3.ZERO
	return _lunge_dir * dive_speed


func _end_dive() -> void:
	if state == &"stagger" or flight == &"grounded":
		return
	_release_token()
	_attack_cooldown = data.attack_cooldown
	_dive_timer = dive_interval
	_climb_left = climb_time
	_set_state(&"chase" if target != null else &"idle")
	_set_flight(&"circle")


## Knocked down (parried, hit during the dive, shoved): fall and stay grounded.
func _ground(seconds: float) -> void:
	if not is_alive():
		return
	_release_token()
	_set_flight(&"grounded")
	_grounded_left = seconds
	velocity = Vector3(0, -2.0, 0)
	stagger_for(seconds)
	CombatEvents.enemy_cue.emit(self, &"winged_grounded")


func _take_off() -> void:
	_set_flight(&"climb")
	flight = &"circle"
	_climb_left = climb_time
	_dive_timer = dive_interval
	velocity = Vector3.UP * fly_speed * 0.5


func on_parried(_player: Node3D) -> void:
	# Parried dive: no instant kill; it crashes down, executable for ground_time.
	if not is_alive():
		return
	end_telegraph()
	_ground(ground_time)
	make_vulnerable(ground_time)
	open_finisher_window(ground_time)
	CombatEvents.enemy_cue.emit(self, &"winged_parried")


func on_blocked(player: Node3D) -> void:
	if not is_alive():
		return
	if flight == &"grounded":
		super.on_blocked(player)
		return
	# Blocked grab: it is batted away and climbs off, exposed for a moment.
	make_vulnerable(_defence_number(&"v2.defence.vulnerable_time", 2.2))
	_end_dive()


func receive_hit(info: HitInfo) -> void:
	if not is_alive():
		return
	var diving := state == &"lunge" or state == &"windup" or state == &"attack"
	if flight == &"grounded":
		super.receive_hit(info)
		return
	# Airborne: damage without the swarm shove; a hit during the dive knocks it down.
	health -= info.damage * damage_taken_multiplier()
	if target == null:
		_notice(info.attacker as FpsPlayer)
	if health <= 0.0:
		info.killed = true
		info.overkill = info.overkill or info.damage >= data.max_health * 1.5
		_die(info)
		return
	if diving:
		end_telegraph()
		_ground(ground_time)
	elif info.is_melee:
		_ground(ground_time)
	else:
		_release_token()
		_set_state(&"stagger")


func apply_knockback(impulse: Vector3) -> void:
	if flight != &"grounded":
		_ground(ground_time)
	super.apply_knockback(impulse)


func shove(velocity_xz: Vector3, seconds: float) -> void:
	if flight != &"grounded":
		_ground(maxf(seconds, ground_time))
	super.shove(velocity_xz, seconds)


func on_kicked(direction: Vector3, kicker: Node3D) -> void:
	if flight != &"grounded":
		_ground(ground_time)
	super.on_kicked(direction, kicker)


func is_executable() -> bool:
	return flight == &"grounded" and super.is_executable()


func _chase(delta: float) -> Vector3:
	# Only reached while grounded and recovering (base machine): no ground pursuit.
	_face_target(delta)
	return Vector3.ZERO


func _hold_altitude(horizontal: Vector3, _delta: float) -> Vector3:
	var goal_y := _flight_height(target.global_position if target != null else global_position)
	return Vector3(
			horizontal.x,
			clampf((goal_y - global_position.y) * 2.0, -fly_speed, fly_speed),
			horizontal.z
	)


## Hover height above the floor at `at`, kept `ceiling_margin` under any ceiling (low halls cap
## the 4-6 m band; the ray starts just above the floor so it never reads a roof top).
func _flight_height(at: Vector3) -> float:
	var floor_y := _ground_height(at)
	var from := Vector3(at.x, floor_y + 0.5, at.z)
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, hover_max + 2.0, 0), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var height := _hover_height
	if not hit.is_empty():
		height = minf(height, (hit.position as Vector3).y - floor_y - ceiling_margin)
	return floor_y + maxf(height, 1.8)


## Orbit radius toward `angle` around `center` at height `y`, shortened by walls (min 2.5 m).
func _free_radius(center: Vector3, y: float, angle: float) -> float:
	var from := Vector3(center.x, y, center.z)
	var dir := Vector3(cos(angle), 0.0, sin(angle))
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * orbit_radius, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return orbit_radius
	return maxf(2.5, from.distance_to(hit.position as Vector3) - 0.8)


## Height of the world surface below `at` (world layer); falls back to the marine's feet.
func _ground_height(at: Vector3) -> float:
	var query := PhysicsRayQueryParameters3D.create(
			at + Vector3(0, 0.4, 0),
			at + Vector3(0, -30.0, 0),
			1
	)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		return (hit.position as Vector3).y
	return target.global_position.y if target != null else at.y - _hover_height


## Simple pillar avoidance: if a ray ahead hits the world, steer sideways for a moment.
func _avoid(move: Vector3, delta: float) -> Vector3:
	if move.length() < 0.1:
		return move
	var dir := move.normalized()
	var from := global_position + Vector3(0, 0.5, 0)
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * 2.5, 1)
	if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		_avoid_side = 0.6
	if _avoid_side > 0.0:
		_avoid_side -= delta
		var side := dir.cross(Vector3.UP) * _orbit_dir
		return (side * 0.8 + dir * 0.2).normalized() * move.length() + Vector3.UP * 2.0
	return move


func _face_dir_flat(dir: Vector3, delta: float) -> void:
	var flat := Vector3(dir.x, 0.0, dir.z)
	if flat.length() > 0.01:
		_face_dir(flat.normalized(), delta)


func _set_flight(next: StringName) -> void:
	flight = next
	if _wings != null and _wings.has_method(&"set_flight"):
		_wings.call(
				&"set_flight",
				&"ground" if next == &"grounded" else (&"glide" if next == &"climb" else next)
		)
	if next == &"grounded":
		_play_state_anim(&"stagger")


func _set_state(next: StringName) -> void:
	super._set_state(next)


func _play_state_anim(next: StringName) -> void:
	# The V2-XENO body under the wings: lunge pose for the dive, hit for grounded.
	match next:
		&"lunge", &"attack":
			_play(&"lunge", 1.6)
		&"windup":
			_play(&"slap", 0.8)
		&"stagger":
			_play(&"hit_front", 1.0)
		&"chase", &"idle":
			_play(&"idle", 1.0)
		_:
			super._play_state_anim(next)
