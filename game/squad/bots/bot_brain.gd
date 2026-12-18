class_name BotBrain
extends Node
## AI teammate brain (design.md §11, game-bot-players). Drives one SquadHero only through its
## HeroIntent, as the single input writer (input_owner &"bot"). Three layers:
## - senses (bot_senses.gd): what this hero can see/hear, refreshed on decision ticks;
## - decision (5 per second, random phase per bot): goal scoring
##   revive downed ally > leave red circle > stay in charging teleporter circle > fight visible
##   enemy (player's target first) > follow the player at 6-14 m; skills via bot_skills.gd;
## - execution (every physics tick): turn the bot's virtual camera toward the aim with a capped
##   turn rate and aim error, steer along the NavigationAgent3D path, hold primary / interact,
##   press skill one-shots.
## Stuck recovery: no progress for profile.stuck_time while moving -> back off and sidestep ->
## repath -> drop the goal for a while; never teleports. Bots never open chests or start nodes.

const Senses := preload("res://game/squad/bots/bot_senses.gd")
const Skills := preload("res://game/squad/bots/bot_skills.gd")
const Combat := preload("res://game/squad/heroes/squad_combat.gd")
const DEFAULT_PROFILE := "res://game/squad/data/bots/standard.tres"
## Pick order for AI teammates (design.md §11): priest -> warrior -> gunner -> hunter.
const BOT_ORDER: Array[StringName] = [&"patch", &"root", &"daemon", &"sudo"]

enum Goal { IDLE, FOLLOW, FIGHT, REVIVE, EVADE, ZONE }

@export var profile: BotProfile
## 0 = random. Aim error, reaction jitter and decision phase use this generator.
@export var rng_seed: int = 0
## Hero to attach on _ready when the brain is placed as a child of a SquadHero in a scene.
## SquadRoot usage: instantiate BotBrain.tscn, add it under the bot hero (auto attach), or keep
## it elsewhere and call attach(hero). detach() before freeing the hero or ending the run.
@export var auto_attach_parent: bool = true

var hero: SquadHero
var senses: RefCounted
var skills: RefCounted
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var goal: Goal = Goal.IDLE
## Goal subject: enemy for FIGHT, downed ally for REVIVE, teleporter for ZONE.
var goal_node: Node3D
## World point the bot walks to (Vector3.INF = stand).
var move_target: Vector3 = Vector3.INF
## World point the bot wants to aim at (Vector3.INF = look along movement).
var aim_target: Vector3 = Vector3.INF
var attack: bool = false
var now: float = 0.0
## Recovery state: 0 none, 1 backing off, 2 repathing.
var recover_stage: int = 0
var recover_attempts: int = 0
## Count of recoveries started (tests, diagnostics).
var recover_count: int = 0
## Per-frame AI cost (microseconds): last, max, and running total / samples.
var cost_last_usec: int = 0
var cost_max_usec: int = 0
var cost_total_usec: int = 0
var cost_samples: int = 0

var _agent: NavigationAgent3D
var _decide_left: float = 0.0
var _aim_error: Vector2 = Vector2.ZERO
var _yaw: float = 0.0
var _pitch: float = 0.0
var _pending_skill: Dictionary = {}
var _pending_age: float = 0.0
var _progress_pos: Vector3 = Vector3.ZERO
var _progress_dist: float = INF
var _no_progress: float = 0.0
var _recover_left: float = 0.0
var _recover_dir: Vector3 = Vector3.ZERO
var _blocked: Dictionary = {}
var _nav_target: Vector3 = Vector3.INF
var _repath_left: float = 0.0
var _player: SquadHero
var _connected: bool = false
## Idle look-around: direction (yaw) the camera turns to while standing with nothing to aim at.
var _idle_yaw: float = 0.0
var _idle_left: float = 0.0


func _ready() -> void:
	process_physics_priority = -10
	if profile == null:
		profile = load(DEFAULT_PROFILE) as BotProfile
	add_to_group(&"squad_bot_brain")
	if auto_attach_parent and hero == null and get_parent() is SquadHero:
		# The hero is still setting up its children; attach once it is ready.
		attach.call_deferred(get_parent() as SquadHero)


## AI teammate classes for a player choice: first two of patch, root, daemon, sudo not taken.
static func default_bot_ids(player_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in BOT_ORDER:
		if id != player_id and out.size() < 2:
			out.append(id)
	return out


## Take control of `target`: becomes its only input writer and marks it as a bot.
func attach(target: SquadHero) -> void:
	if hero != null and hero != target:
		detach()
	hero = target
	hero.is_bot = true
	hero.set_input_owner(&"bot")
	if rng_seed != 0:
		rng.seed = rng_seed
	else:
		rng.randomize()
	senses = Senses.new()
	senses.call(&"setup", hero, profile, rng)
	skills = Skills.new()
	_yaw = hero.view_yaw
	_decide_left = rng.randf() * profile.decision_interval
	_ensure_agent()
	_ensure_nameplate()
	_connect_events()
	goal = Goal.IDLE
	_reset_progress()


## Release the hero: clears every held input and hands the intent to nobody.
func detach() -> void:
	if hero != null and is_instance_valid(hero):
		hero.intent.clear()
		if hero.input_owner == &"bot":
			hero.set_input_owner(&"none")
	_disconnect_events()
	_pending_skill = {}
	goal = Goal.IDLE
	goal_node = null
	if senses != null:
		senses.call(&"forget_all")
	hero = null


func goal_name() -> StringName:
	return StringName(String(Goal.keys()[goal]).to_lower())


func player_hero() -> SquadHero:
	if _player != null and is_instance_valid(_player) and not _player.is_bot:
		return _player
	_player = null
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var h := node as SquadHero
		if h != null and not h.is_bot:
			_player = h
			break
	return _player


func _exit_tree() -> void:
	_disconnect_events()


# --- Events (things a player could see or hear) -------------------------------------------------

func _connect_events() -> void:
	if _connected:
		return
	_connected = true
	SquadEvents.hero_downed.connect(_on_hero_downed)
	SquadEvents.telegraph.connect(_on_telegraph)
	CombatEvents.hit_landed.connect(_on_hit_landed)
	CombatEvents.enemy_attack.connect(_on_enemy_attack)


func _disconnect_events() -> void:
	if not _connected:
		return
	_connected = false
	SquadEvents.hero_downed.disconnect(_on_hero_downed)
	SquadEvents.telegraph.disconnect(_on_telegraph)
	CombatEvents.hit_landed.disconnect(_on_hit_landed)
	CombatEvents.enemy_attack.disconnect(_on_enemy_attack)


func _on_hero_downed(downed: Node3D) -> void:
	if hero != null and downed is SquadHero:
		senses.call(&"note_downed", now, downed as SquadHero)


func _on_telegraph(_enemy: Node3D, _kind: StringName, position: Vector3, radius: float, duration: float) -> void:
	if hero != null:
		senses.call(&"see_telegraph", now, position, radius, duration, _eye())


func _on_hit_landed(info: HitInfo) -> void:
	if hero == null:
		return
	senses.call(&"hear", now, info.position)
	var player: SquadHero = player_hero()
	if player != null and info.attacker == player and info.target != null and not info.killed:
		senses.call(&"note_player_hit", now, info.target)


func _on_enemy_attack(enemy: Node3D, _attack_id: StringName) -> void:
	if hero != null and is_instance_valid(enemy):
		senses.call(&"hear", now, enemy.global_position)


# --- Tick ---------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	var t0: int = Time.get_ticks_usec()
	now += delta
	if hero.input_owner != &"bot":
		# Someone else took the hero (scripted cutscene, test): keep hands off.
		return
	if not hero.is_alive():
		hero.intent.clear()
		_record_cost(t0)
		return
	_decide_left -= delta
	if _decide_left <= 0.0:
		_decide_left += profile.decision_interval
		senses.call(&"scan", now, _eye(), _view_dir())
		_decide()
	_execute(delta)
	_record_cost(t0)


func _record_cost(t0: int) -> void:
	cost_last_usec = Time.get_ticks_usec() - t0
	cost_max_usec = maxi(cost_max_usec, cost_last_usec)
	cost_total_usec += cost_last_usec
	cost_samples += 1


func _eye() -> Vector3:
	return hero.aim_origin() + Vector3.UP * 0.3


func _view_dir() -> Vector3:
	return Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch) * Vector3.FORWARD


# --- Decision -----------------------------------------------------------------------------------

func _decide() -> void:
	var player: SquadHero = player_hero()
	var pos: Vector3 = hero.global_position
	var prev_goal: Goal = goal
	var prev_node: Node3D = goal_node
	attack = false
	aim_target = Vector3.INF
	if hero.is_downed():
		# Crawl toward the nearest standing ally so help arrives sooner.
		goal = Goal.FOLLOW
		goal_node = null
		move_target = _nearest_ally_pos(pos)
		return
	var target: Node3D = _pick_target(player)
	var downed: Array[SquadHero] = senses.call(&"downed_ready", now)
	var danger: Dictionary = senses.call(&"danger_at", now, pos, 1.0)
	var zone_tp: Node3D = _charging_teleporter()
	var core: Node3D = _repair_core(pos)
	# 1. Revive the closest downed teammate (unless it stands in a red circle).
	var revive_target: SquadHero = null
	var best_d: float = INF
	for d in downed:
		if _is_blocked(d) or _someone_closer_reviving(d):
			continue
		if not (senses.call(&"danger_at", now, d.global_position, 0.5) as Dictionary).is_empty():
			continue
		var dist: float = d.global_position.distance_to(pos)
		if dist < best_d:
			best_d = dist
			revive_target = d
	if not danger.is_empty():
		goal = Goal.EVADE
		goal_node = null
		move_target = _escape_point(danger)
	elif revive_target != null:
		goal = Goal.REVIVE
		goal_node = revive_target
		move_target = revive_target.global_position
	elif zone_tp != null and not _is_blocked(zone_tp) and _flat_dist(pos, zone_tp.global_position) > _zone_radius(zone_tp) - 3.0:
		goal = Goal.ZONE
		goal_node = zone_tp
		move_target = _zone_point(zone_tp)
	elif core != null:
		# D-36: hurt (< 60 %) and a 修复芯 within 8 m: walk over it (FOLLOW with the core as node).
		goal = Goal.FOLLOW
		goal_node = core
		move_target = core.global_position
	elif target != null:
		goal = Goal.FIGHT
		goal_node = target
		move_target = _fight_position(target, player)
	elif player != null and (_flat_dist(pos, player.global_position) > profile.follow_max \
			or (prev_goal == Goal.FOLLOW and _flat_dist(pos, _follow_point(player)) > 2.0 and _flat_dist(pos, player.global_position) > profile.follow_min)):
		# Hysteresis: once following, keep going to the slot (~10 m) instead of stopping at 14 m.
		goal = Goal.FOLLOW
		goal_node = player
		move_target = _follow_point(player)
	elif player != null and _flat_dist(pos, player.global_position) < profile.follow_min:
		goal = Goal.FOLLOW
		goal_node = player
		move_target = _follow_point(player)
	else:
		goal = Goal.IDLE
		goal_node = null
		move_target = Vector3.INF
	# During a teleporter charge stay inside the circle: no following out, fights clamped in.
	if zone_tp != null and (goal == Goal.FOLLOW or goal == Goal.FIGHT or goal == Goal.IDLE):
		var c: Vector3 = zone_tp.global_position
		var r: float = _zone_radius(zone_tp) - 2.0
		if goal == Goal.FOLLOW and player != null and _flat_dist(player.global_position, c) > r:
			goal = Goal.IDLE
			goal_node = null
			move_target = Vector3.INF
		elif move_target != Vector3.INF and _flat_dist(move_target, c) > r:
			move_target = c + SquadHero._flat(move_target - c) * r
	# Shoot whatever is visible while moving for another goal (except while reviving).
	if target != null and goal != Goal.REVIVE:
		attack = true
		aim_target = Combat.enemy_point(target)
	elif goal == Goal.REVIVE and target != null and pos.distance_to(target.global_position) < 6.0:
		aim_target = Combat.enemy_point(target)
	elif target == null:
		var noticed: Vector3 = senses.call(&"noticed_point", now)
		var glance: Vector3 = noticed if noticed != Vector3.INF else senses.call(&"glance_point", now)
		if glance != Vector3.INF:
			aim_target = glance
	# New aim error each decision: sigma = error / 2, clamped.
	var err: float = deg_to_rad(profile.aim_error_deg)
	_aim_error = Vector2(clampf(rng.randfn(0.0, err * 0.5), -err, err), clampf(rng.randfn(0.0, err * 0.5), -err, err))
	if goal != prev_goal or goal_node != prev_node:
		_on_goal_changed()
	# Skills (one request at a time, executed once the camera faces it).
	if _pending_skill.is_empty():
		var ctx: Dictionary = {
			"now": now, "target": target, "zone": zone_tp != null and _flat_dist(pos, zone_tp.global_position) <= _zone_radius(zone_tp),
			"reviving": revive_target, "allies": _standing_allies(), "downed": downed,
		}
		var req: Dictionary = skills.call(&"decide", self, ctx)
		if not req.is_empty():
			_pending_skill = req
			_pending_age = 0.0


## Nearest available 修复芯 (group push_core) within 8 m while this bot is below 60 % health.
## D36-TUNE (push.bot_yield): skips cores SquadPushDrops reserves for the hurt player hero.
func _repair_core(pos: Vector3) -> Node3D:
	if hero.health >= hero.max_health() * 0.6:
		return null
	var drops: Node = get_tree().get_first_node_in_group(&"push_drops")
	var best: Node3D = null
	var best_d: float = 8.0
	for node in get_tree().get_nodes_in_group(&"push_core"):
		var core: Node3D = node as Node3D
		if core != null and core.get(&"kind") == "health" and not _is_blocked(core) and _flat_dist(pos, core.global_position) < best_d:
			if drops != null and bool(drops.call(&"reserved_for_player", core, hero)):
				continue
			best_d = _flat_dist(pos, core.global_position)
			best = core
	return best


## Another teammate (visibly) already heads to or revives `downed` from closer: let them.
func _someone_closer_reviving(downed: SquadHero) -> bool:
	var my_d: float = hero.global_position.distance_to(downed.global_position)
	for node in get_tree().get_nodes_in_group(&"squad_bot_brain"):
		var other := node as BotBrain
		if other == null or other == self or other.hero == null or not is_instance_valid(other.hero):
			continue
		if other.goal == Goal.REVIVE and other.goal_node == downed and other.hero.global_position.distance_to(downed.global_position) < my_d:
			return true
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var h := node as SquadHero
		if h != null and h != hero and not h.is_bot and h.reviving_target() == downed:
			return true
	return false


func _pick_target(player: SquadHero) -> Node3D:
	var visible: Array[Node3D] = senses.call(&"actionable", now)
	if visible.is_empty():
		return null
	# The player's target can be freed between scans (killed this frame): check before casting.
	var pt_raw: Variant = senses.get(&"player_target")
	if is_instance_valid(pt_raw):
		var pt: Node3D = pt_raw as Node3D
		if pt != null and visible.has(pt):
			return pt
	var pos: Vector3 = hero.global_position
	var anchor: Vector3 = player.global_position if player != null else pos
	var best: Node3D = null
	var best_score: float = INF
	for e in visible:
		var d: float = e.global_position.distance_to(pos)
		if _flat_dist(e.global_position, anchor) > profile.leash and d > 12.0:
			continue
		var score: float = d
		# Keep the current target unless something is much closer.
		if e == goal_node:
			score -= 4.0
		if StringName(str(e.get(&"size_class"))) == &"boss":
			score -= 3.0
		if score < best_score:
			best_score = score
			best = e
	return best


func _fight_position(target: Node3D, player: SquadHero) -> Vector3:
	var pos: Vector3 = hero.global_position
	var tp: Vector3 = target.global_position
	var d: float = _flat_dist(pos, tp)
	var want: Vector2 = _engage_band()
	var anchor: Vector3 = player.global_position if player != null else pos
	if d > want.y:
		return tp + SquadHero._flat(pos - tp) * (want.y - 1.0)
	if d < want.x:
		return tp + SquadHero._flat(pos - tp) * (want.x + 1.0)
	# In range: stay near the player.
	if _flat_dist(pos, anchor) > profile.follow_max:
		return _follow_point(player)
	return Vector3.INF


## Preferred distance band to the target per class (melee vs ranged).
func _engage_band() -> Vector2:
	match hero.hero_id:
		&"root":
			return Vector2(0.0, 2.6)
		&"patch":
			if StringName(str(hero.kit.get(&"form"))) == &"hammer":
				return Vector2(0.0, 2.4)
			return Vector2(6.0, 20.0)
		&"daemon":
			return Vector2(6.0, 22.0)
	return Vector2(8.0, 26.0)


func _follow_point(player: SquadHero) -> Vector3:
	if player == null:
		return Vector3.INF
	# Slots behind the player, one per side, so the two bots do not stack.
	var pp: Vector3 = player.global_position
	var back: Vector3 = -SquadHero._flat(player.facing_direction())
	if back == Vector3.ZERO:
		back = Vector3.BACK
	var side: float = 1.0 if _slot_index() == 0 else -1.0
	var dir: Vector3 = back.rotated(Vector3.UP, side * deg_to_rad(40.0))
	var mid: float = (profile.follow_min + profile.follow_max) * 0.5
	return pp + dir * mid


func _slot_index() -> int:
	var index: int = 0
	for node in get_tree().get_nodes_in_group(&"squad_bot_brain"):
		if node == self:
			return index
		index += 1
	return index


func _escape_point(danger: Dictionary) -> Vector3:
	var c: Vector3 = danger["pos"]
	var pos: Vector3 = hero.global_position
	var out: Vector3 = SquadHero._flat(pos - c)
	if out == Vector3.ZERO:
		out = SquadHero._flat(hero.facing_direction()).rotated(Vector3.UP, PI * 0.5)
	var player: SquadHero = player_hero()
	# Prefer escaping toward the player when that also leaves the circle.
	if player != null:
		var to_p: Vector3 = SquadHero._flat(player.global_position - c)
		if to_p != Vector3.ZERO and to_p.dot(out) > -0.2:
			out = (out * 2.0 + to_p).normalized()
	return c + out * (float(danger["radius"]) + 2.5)


func _charging_teleporter() -> Node3D:
	for node in get_tree().get_nodes_in_group(&"squad_teleporter"):
		var tp := node as Node3D
		if tp == null:
			continue
		var charging: bool = false
		if tp.has_method(&"is_charging"):
			charging = bool(tp.call(&"is_charging"))
		else:
			# SQ-RUN SquadTeleporter: enum State { IDLE, CHARGING, READY, USED }.
			charging = int(tp.get(&"state")) == 1
		if charging:
			return tp
	return null


func _zone_radius(tp: Node3D) -> float:
	var v: Variant = tp.call(&"charge_radius") if tp.has_method(&"charge_radius") else tp.get(&"charge_radius")
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return 18.0


func _zone_point(tp: Node3D) -> Vector3:
	var c: Vector3 = tp.global_position
	var r: float = _zone_radius(tp)
	var dir: Vector3 = SquadHero._flat(hero.global_position - c)
	if dir == Vector3.ZERO:
		dir = Vector3.FORWARD
	return c + dir * minf(r * 0.5, maxf(r - 5.0, 1.0))


func _nearest_ally_pos(pos: Vector3) -> Vector3:
	var best: Vector3 = Vector3.INF
	var best_d: float = INF
	for a in _standing_allies():
		if a == hero:
			continue
		var d: float = a.global_position.distance_to(pos)
		if d < best_d:
			best_d = d
			best = a.global_position
	return best


func _standing_allies() -> Array[SquadHero]:
	var out: Array[SquadHero] = []
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var h := node as SquadHero
		if h != null and h.is_alive() and not h.is_downed():
			out.append(h)
	return out


func _on_goal_changed() -> void:
	# Release the previous goal's held inputs (game-bot-players §3).
	hero.intent.primary = false
	hero.intent.interact = false
	_reset_progress()
	recover_attempts = 0
	recover_stage = 0


# --- Execution ----------------------------------------------------------------------------------

func _execute(delta: float) -> void:
	var intent: HeroIntent = hero.intent
	var pos: Vector3 = hero.global_position
	# Skill aim overrides the combat aim while a request is pending.
	var aim_point: Vector3 = aim_target
	var skill_aim: Vector3 = Vector3.INF
	if not _pending_skill.is_empty():
		skill_aim = _pending_skill.get("aim", Vector3.INF)
		if skill_aim != Vector3.INF:
			aim_point = skill_aim
	# Movement direction (navigation path, recovery or skill direction).
	var move_dir: Vector3 = _steer(delta)
	# Turn the virtual camera: toward the aim point, else along the movement.
	var look_at_point: Vector3 = aim_point
	if look_at_point == Vector3.INF and move_dir != Vector3.ZERO:
		look_at_point = _eye() + move_dir * 10.0
	elif look_at_point == Vector3.INF:
		look_at_point = _idle_look(delta)
	var turned: bool = _turn_camera(look_at_point, delta)
	var cam := Basis(Vector3.UP, _yaw)
	hero.set_camera_basis(cam)
	hero.view_yaw = _yaw
	hero.view_pitch = _pitch
	intent.look = Vector2.ZERO
	intent.move = hero.world_to_move(move_dir) if move_dir != Vector3.ZERO else Vector2.ZERO
	# Aim point = camera ray with the aim error applied, at the target distance.
	if aim_point != Vector3.INF:
		var dist: float = maxf(_eye().distance_to(aim_point), 1.0)
		var dir: Vector3 = (Basis(Vector3.UP, _yaw + _aim_error.x) * Basis(Vector3.RIGHT, _pitch + _aim_error.y)) * Vector3.FORWARD
		intent.aim_point = _eye() + dir * dist
	else:
		intent.aim_point = Vector3.ZERO
	intent.primary = attack and turned and goal != Goal.REVIVE
	# Reviving: hold interact once in range.
	var reviving: bool = goal == Goal.REVIVE and goal_node != null and is_instance_valid(goal_node) \
			and (goal_node as SquadHero).is_downed() and _flat_dist(pos, goal_node.global_position) <= hero.revive_range - 0.3
	intent.interact = reviving
	# Pending skill: fire once the camera is on it (or it needs no aim).
	if not _pending_skill.is_empty():
		_pending_age += delta
		if _pending_age > 1.0:
			_pending_skill = {}
		elif skill_aim == Vector3.INF or turned:
			_press(StringName(_pending_skill["slot"]))
			_pending_skill = {}


## Standing with nothing to aim at: look around like a player would (where the player looks,
## then to either side), so threats beside or behind the squad get noticed.
func _idle_look(delta: float) -> Vector3:
	_idle_left -= delta
	if _idle_left <= 0.0:
		_idle_left = rng.randf_range(1.0, 2.0)
		var player: SquadHero = player_hero()
		if player != null and rng.randf() < 0.4:
			var f: Vector3 = player.facing_direction()
			_idle_yaw = atan2(-f.x, -f.z)
		else:
			_idle_yaw = wrapf(_yaw + rng.randf_range(deg_to_rad(60.0), deg_to_rad(120.0)) * (1.0 if rng.randf() < 0.5 else -1.0), -PI, PI)
	return _eye() + Basis(Vector3.UP, _idle_yaw) * Vector3.FORWARD * 10.0


func _press(slot: StringName) -> void:
	var intent: HeroIntent = hero.intent
	match slot:
		&"secondary":
			intent.secondary_pressed = true
		&"mobility":
			intent.mobility_pressed = true
		&"utility":
			intent.utility_pressed = true
		&"burst":
			intent.burst_pressed = true


## Rotate the bot camera toward `point` at the profile's turn rate. True when within 6 degrees.
func _turn_camera(point: Vector3, delta: float) -> bool:
	if point == Vector3.INF:
		return true
	var to: Vector3 = point - _eye()
	var flat := Vector2(to.x, to.z)
	if flat.length() < 0.05:
		return true
	var want_yaw: float = atan2(-to.x, -to.z)
	var want_pitch: float = atan2(to.y, flat.length())
	var step: float = deg_to_rad(profile.turn_rate_deg) * delta
	_yaw = rotate_toward(_yaw, want_yaw, step)
	_pitch = move_toward(_pitch, clampf(want_pitch, deg_to_rad(-75.0), deg_to_rad(75.0)), step)
	return absf(angle_difference(_yaw, want_yaw)) < deg_to_rad(6.0) and absf(_pitch - want_pitch) < deg_to_rad(10.0)


# --- Navigation and stuck recovery --------------------------------------------------------------

func _ensure_nameplate() -> void:
	if hero.get_node_or_null(^"BotNameplate") != null:
		return
	var scene: PackedScene = load("res://game/squad/bots/BotNameplate.tscn") as PackedScene
	var plate: Node = scene.instantiate()
	plate.name = "BotNameplate"
	hero.add_child(plate)


func _ensure_agent() -> void:
	_agent = hero.get_node_or_null(^"BotNavAgent") as NavigationAgent3D
	if _agent == null:
		var scene: PackedScene = load("res://game/squad/bots/BotNavAgent.tscn") as PackedScene
		_agent = scene.instantiate() as NavigationAgent3D
		_agent.name = "BotNavAgent"
		hero.add_child(_agent)


## World movement direction for this tick (unit length or ZERO).
func _steer(delta: float) -> Vector3:
	var pos: Vector3 = hero.global_position
	if not _pending_skill.is_empty():
		var sm: Vector3 = _pending_skill.get("move", Vector3.ZERO)
		if sm != Vector3.ZERO:
			return sm
	if recover_stage == 1:
		_recover_left -= delta
		if _recover_left <= 0.0:
			recover_stage = 2
			_force_repath()
			_reset_progress()
		return _recover_dir
	if move_target == Vector3.INF:
		_no_progress = 0.0
		return Vector3.ZERO
	var arrive: float = hero.revive_range - 0.6 if goal == Goal.REVIVE else 1.0
	if _flat_dist(pos, move_target) <= arrive:
		_reset_progress()
		return Vector3.ZERO
	var next: Vector3 = _next_path_point(move_target, delta)
	var dir: Vector3 = SquadHero._flat(next - pos)
	_track_progress(delta, move_target)
	return dir


func _next_path_point(target: Vector3, delta: float) -> Vector3:
	if _agent == null or NavigationServer3D.map_get_iteration_id(_agent.get_navigation_map()) == 0:
		return target
	_repath_left -= delta
	# Repath only when the target moved enough or the throttle expired (performance §1).
	if _nav_target == Vector3.INF or _nav_target.distance_to(target) > 1.5 or _repath_left <= 0.0:
		_nav_target = target
		_agent.target_position = target
		_repath_left = 1.0
	if _agent.is_navigation_finished():
		return target
	var next: Vector3 = _agent.get_next_path_position()
	# No navmesh under the bot or the target (empty region): steer straight; recovery handles walls.
	if _agent.get_current_navigation_path().is_empty():
		return target
	return next


func _force_repath() -> void:
	_nav_target = Vector3.INF
	_repath_left = 0.0


func _reset_progress() -> void:
	if hero == null:
		return
	_progress_pos = hero.global_position
	_progress_dist = INF
	_no_progress = 0.0


## Progress = moved 1 m since the last mark or got 1 m closer to the target.
func _track_progress(delta: float, target: Vector3) -> void:
	var pos: Vector3 = hero.global_position
	var d: float = _flat_dist(pos, target)
	if _flat_dist(pos, _progress_pos) >= 1.0 or d < _progress_dist - 1.0:
		_progress_pos = pos
		_progress_dist = d
		_no_progress = 0.0
		if recover_stage == 2:
			recover_stage = 0
		return
	if hero.is_rooted():
		return
	_no_progress += delta
	if _no_progress >= profile.stuck_time:
		_start_recovery(target)


func _start_recovery(target: Vector3) -> void:
	_reset_progress()
	recover_attempts += 1
	recover_count += 1
	if recover_attempts > profile.max_recover_attempts:
		# Give up on this goal for a while; the next decision picks something else.
		if goal_node != null:
			_blocked[goal_node] = now + profile.blocked_time
		recover_attempts = 0
		recover_stage = 0
		move_target = Vector3.INF
		return
	var to: Vector3 = SquadHero._flat(target - hero.global_position)
	if to == Vector3.ZERO:
		to = SquadHero._flat(hero.facing_direction())
	var side: float = 1.0 if rng.randf() < 0.5 else -1.0
	_recover_dir = (-to + to.rotated(Vector3.UP, PI * 0.5) * side * 1.2).normalized()
	_recover_left = 0.8
	recover_stage = 1


func _is_blocked(node: Node3D) -> bool:
	if not _blocked.has(node):
		return false
	if now >= float(_blocked[node]):
		_blocked.erase(node)
		return false
	return true


static func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
