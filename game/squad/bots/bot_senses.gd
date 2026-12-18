extends RefCounted
## What one AI teammate knows (game-bot-players "只用玩家能知道的信息"): enemies it has seen
## (40 m, 120-degree view from its own virtual camera, world-layer line of sight) or heard (12 m:
## hit, attack and red-circle events), downed teammates (shown on the HUD), red circles it can see,
## and the player's latest target (visible from the player's shots). Never reads hidden state.
## Every stimulus becomes actionable only after the profile's reaction delay.

const Combat := preload("res://game/squad/heroes/squad_combat.gd")
## Enemies at most this close are noticed outside the view cone (bumping into them).
const TOUCH_RANGE := 3.0
## Line-of-sight rays per scan (nearest candidates first).
const MAX_RAYS := 10

var hero: SquadHero
var profile: BotProfile
var rng: RandomNumberGenerator
## enemy -> {"pos": Vector3, "ready_at": float, "last_seen": float, "visible": bool}
var known: Dictionary = {}
## Heard positions to glance at: [{"pos": Vector3, "ready_at": float, "expire": float}]
var heard: Array[Dictionary] = []
## Visible red circles: [{"pos", "radius", "ready_at", "expire"}]
var dangers: Array[Dictionary] = []
## downed teammate -> ready_at
var downed: Dictionary = {}
var player_target: Node3D
var player_target_at: float = -100.0
## Rays cast during the last scan (performance record).
var last_rays: int = 0


func setup(owner_hero: SquadHero, bot_profile: BotProfile, generator: RandomNumberGenerator) -> void:
	hero = owner_hero
	profile = bot_profile
	rng = generator


func reaction() -> float:
	return maxf(profile.reaction_delay + rng.randf_range(-profile.reaction_jitter, profile.reaction_jitter), 0.0)


## Refresh sight: called on decision ticks only. `view` is the bot camera's direction.
func scan(now: float, eye: Vector3, view: Vector3) -> void:
	var space: PhysicsDirectSpaceState3D = hero.get_world_3d().direct_space_state
	var flat_view := Vector3(view.x, 0.0, view.z).normalized()
	var cos_half: float = cos(deg_to_rad(profile.fov_deg * 0.5))
	var candidates: Array[Node3D] = []
	for e in Combat.enemies(hero.get_tree()):
		if e.global_position.distance_to(eye) <= profile.sight_range:
			candidates.append(e)
	candidates.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.global_position.distance_squared_to(eye) < b.global_position.distance_squared_to(eye))
	for entry: Dictionary in known.values():
		entry["visible"] = false
	last_rays = 0
	for e in candidates:
		if last_rays >= MAX_RAYS:
			break
		var p: Vector3 = Combat.enemy_point(e)
		var to := Vector3(p.x - eye.x, 0.0, p.z - eye.z)
		var dist: float = to.length()
		var in_view: bool = dist <= TOUCH_RANGE or (dist > 0.01 and to.normalized().dot(flat_view) >= cos_half)
		if not in_view:
			continue
		last_rays += 1
		if not Combat.line_clear(space, eye, p):
			continue
		if known.has(e):
			var entry: Dictionary = known[e]
			entry["pos"] = p
			entry["last_seen"] = now
			entry["visible"] = true
		else:
			known[e] = {"pos": p, "ready_at": now + reaction(), "last_seen": now, "visible": true}
	for e in known.keys():
		var entry: Dictionary = known[e]
		if not is_instance_valid(e) or not Combat.enemy_alive(e as Node) or now - float(entry["last_seen"]) > profile.memory_time:
			known.erase(e)
	var i: int = 0
	while i < dangers.size():
		if now >= float(dangers[i]["expire"]):
			dangers.remove_at(i)
		else:
			i += 1
	i = 0
	while i < heard.size():
		if now >= float(heard[i]["expire"]):
			heard.remove_at(i)
		else:
			i += 1
	for h in downed.keys():
		if not is_instance_valid(h) or not (h as SquadHero).is_downed():
			downed.erase(h)
	# Downed teammates are on the HUD for every player.
	for node in hero.get_tree().get_nodes_in_group(&"squad_hero"):
		var mate := node as SquadHero
		if mate != null and mate != hero and mate.is_downed() and not downed.has(mate):
			downed[mate] = now + reaction()
	if player_target != null and (not is_instance_valid(player_target) or now - player_target_at > profile.player_target_time):
		player_target = null


## Visible enemies the bot has had time to react to.
func actionable(now: float) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for e in known.keys():
		var entry: Dictionary = known[e]
		if bool(entry["visible"]) and now >= float(entry["ready_at"]) and is_instance_valid(e):
			out.append(e as Node3D)
	return out


## Last known position of the closest noticed enemy (seen but still within the reaction delay,
## or remembered after losing sight), or Vector3.INF. Players keep looking there.
func noticed_point(now: float) -> Vector3:
	var best: Vector3 = Vector3.INF
	var best_d: float = INF
	for e in known.keys():
		var entry: Dictionary = known[e]
		if bool(entry["visible"]) and now >= float(entry["ready_at"]):
			continue
		var p: Vector3 = entry["pos"]
		var d: float = p.distance_to(hero.global_position)
		if d < best_d:
			best_d = d
			best = p
	return best


func is_visible(enemy: Node3D) -> bool:
	return known.has(enemy) and bool((known[enemy] as Dictionary)["visible"])


func count_near(now: float, center: Vector3, radius: float) -> int:
	var n: int = 0
	for e in actionable(now):
		if e.global_position.distance_to(center) <= radius + Combat.enemy_radius(e):
			n += 1
	return n


func boss_visible(now: float) -> bool:
	for e in actionable(now):
		if StringName(str(e.get(&"size_class"))) == &"boss":
			return true
	return false


## Hit and attack sounds within hearing range: remember where to look (identity is not revealed).
func hear(now: float, pos: Vector3) -> void:
	if hero == null or pos.distance_to(hero.global_position) > profile.hearing_range:
		return
	heard.append({"pos": pos, "ready_at": now + reaction(), "expire": now + 2.0})
	if heard.size() > 8:
		heard.pop_front()


## Latest heard position that is ready to glance at, or Vector3.INF.
func glance_point(now: float) -> Vector3:
	for i in range(heard.size() - 1, -1, -1):
		if now >= float(heard[i]["ready_at"]):
			return heard[i]["pos"]
	return Vector3.INF


## A red circle (telegraph): known when within sight range and in view or line of sight, or heard.
func see_telegraph(now: float, pos: Vector3, radius: float, duration: float, eye: Vector3) -> void:
	if radius <= 0.0 or duration <= 0.0:
		return
	var d: float = pos.distance_to(hero.global_position)
	if d > profile.sight_range + radius:
		return
	var space: PhysicsDirectSpaceState3D = hero.get_world_3d().direct_space_state
	var visible: bool = d <= profile.hearing_range + radius or Combat.line_clear(space, eye, pos + Vector3.UP * 0.3)
	if not visible:
		return
	dangers.append({"pos": pos, "radius": radius, "ready_at": now + reaction(), "expire": now + duration})


## The circle the bot stands in (within radius + margin), soonest first; empty if none.
func danger_at(now: float, pos: Vector3, margin: float) -> Dictionary:
	var best: Dictionary = {}
	for d in dangers:
		if now < float(d["ready_at"]):
			continue
		var c: Vector3 = d["pos"]
		var flat := Vector2(pos.x - c.x, pos.z - c.z).length()
		if flat <= float(d["radius"]) + margin and absf(pos.y - c.y) < 4.0:
			if best.is_empty() or float(d["expire"]) < float(best["expire"]):
				best = d
	return best


func note_downed(now: float, teammate: SquadHero) -> void:
	if teammate != hero and not downed.has(teammate):
		downed[teammate] = now + reaction()


func downed_ready(now: float) -> Array[SquadHero]:
	var out: Array[SquadHero] = []
	for h in downed.keys():
		if is_instance_valid(h) and (h as SquadHero).is_downed() and now >= float(downed[h]):
			out.append(h as SquadHero)
	return out


func note_player_hit(now: float, target: Node3D) -> void:
	player_target = target
	player_target_at = now


func forget_all() -> void:
	known.clear()
	heard.clear()
	dangers.clear()
	downed.clear()
	player_target = null
