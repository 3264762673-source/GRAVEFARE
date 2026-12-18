extends RefCounted
## Class skill rules for AI teammates (design.md §11 and SQ-BOT card). Called on decision ticks;
## returns a request {"slot", "aim" (Vector3 or Vector3.INF = keep), "move" (world dir or ZERO)}
## that the brain executes through HeroIntent once the bot's camera has turned to it. Bots use
## exactly the same skills, cooldowns and charges as the player.

const Combat := preload("res://game/squad/heroes/squad_combat.gd")

## Minimum seconds between PATCH form switches (avoids flip-flopping).
const FORM_HOLD := 4.0

var _last_form_switch: float = -100.0


func ready(hero: SquadHero, slot: StringName) -> bool:
	if slot == &"burst":
		return hero.burst_value() >= SquadHero.BURST_MAX and not hero.is_overclocked()
	return hero.skill_charges(slot).x > 0


static func request(slot: StringName, aim: Vector3 = Vector3.INF, move: Vector3 = Vector3.ZERO) -> Dictionary:
	return {"slot": slot, "aim": aim, "move": move}


## `ctx`: now, target (Node3D or null), zone (teleporter charging and bot inside), reviving
## (SquadHero or null), allies (Array[SquadHero] standing), downed (Array[SquadHero]).
func decide(brain: Node, ctx: Dictionary) -> Dictionary:
	var hero: SquadHero = brain.get(&"hero")
	var senses: RefCounted = brain.get(&"senses")
	var profile: BotProfile = brain.get(&"profile")
	var now: float = ctx["now"]
	var target: Node3D = ctx.get("target") as Node3D
	var pos: Vector3 = hero.global_position
	# Burst first: same rule for every class except PATCH (team rescue).
	if ready(hero, &"burst"):
		if hero.hero_id == &"patch":
			var downed: Array = ctx.get("downed", [])
			var low_team: int = 0
			for a in ctx.get("allies", []):
				if (a as SquadHero).health < (a as SquadHero).max_health() * 0.35:
					low_team += 1
			if not downed.is_empty() or low_team >= 2:
				return request(&"burst")
		elif int(senses.call(&"count_near", now, pos, profile.burst_radius)) >= profile.burst_enemy_count or bool(senses.call(&"boss_visible", now)):
			var aim: Vector3 = Vector3.INF
			if hero.hero_id == &"daemon" and target != null:
				aim = _cluster_center(senses, now, Combat.enemy_point(target), 8.0)
			elif target != null:
				aim = Combat.enemy_point(target)
			return request(&"burst", aim)
	match hero.hero_id:
		&"root":
			return _root(hero, senses, profile, now, target)
		&"sudo":
			return _sudo(hero, senses, profile, now, target)
		&"daemon":
			return _daemon(hero, senses, now, target, bool(ctx.get("zone", false)))
		&"patch":
			return _patch(hero, senses, profile, now, target, ctx)
	return {}


func _root(hero: SquadHero, senses: RefCounted, _profile: BotProfile, now: float, target: Node3D) -> Dictionary:
	var pos: Vector3 = hero.global_position
	# Firewall when surrounded (3+ enemies within 6 m).
	if ready(hero, &"utility") and int(senses.call(&"count_near", now, pos, 6.0)) >= 3:
		var aim: Vector3 = Combat.enemy_point(target) if target != null else Vector3.INF
		return request(&"utility", aim)
	if target == null:
		return {}
	var tp: Vector3 = Combat.enemy_point(target)
	var d: float = pos.distance_to(target.global_position)
	# Shield charge opens the way to a target 4-9 m ahead.
	if ready(hero, &"mobility") and d >= 4.0 and d <= 9.0:
		var dir: Vector3 = SquadHero._flat(target.global_position - pos)
		return request(&"mobility", tp, dir)
	if ready(hero, &"secondary") and d <= 10.0:
		return request(&"secondary", tp)
	return {}


func _sudo(hero: SquadHero, senses: RefCounted, profile: BotProfile, now: float, target: Node3D) -> Dictionary:
	var pos: Vector3 = hero.global_position
	var hurt: bool = hero.health < hero.max_health() * profile.low_health
	# Smoke blink out of trouble: hurt with an enemy close, or 3+ enemies within 5 m.
	if ready(hero, &"mobility"):
		var close: int = int(senses.call(&"count_near", now, pos, 5.0))
		if (hurt and close >= 1) or close >= 3:
			var away: Vector3 = _away_from_enemies(hero, senses, now)
			return request(&"mobility", Vector3.INF, away)
	if target == null:
		return {}
	var d: float = pos.distance_to(target.global_position)
	var size: StringName = StringName(str(target.get(&"size_class")))
	if ready(hero, &"utility") and (size == &"large" or size == &"boss") and d <= 15.0:
		return request(&"utility", target.global_position)
	if ready(hero, &"secondary") and d <= 12.0:
		return request(&"secondary", Combat.enemy_point(target))
	return {}


func _daemon(hero: SquadHero, senses: RefCounted, now: float, target: Node3D, zone: bool) -> Dictionary:
	var pos: Vector3 = hero.global_position
	var visible: int = (senses.call(&"actionable", now) as Array).size()
	# Teleporter charge: dig in with turrets and the cover wall.
	if zone:
		if ready(hero, &"mobility"):
			var aim: Vector3 = Combat.enemy_point(target) if target != null else pos + hero.facing_direction() * 6.0
			return request(&"mobility", aim)
		if ready(hero, &"utility") and target != null:
			return request(&"utility", Combat.enemy_point(target))
	elif ready(hero, &"mobility") and visible >= 4:
		var aim2: Vector3 = Combat.enemy_point(target) if target != null else Vector3.INF
		return request(&"mobility", aim2)
	if target == null:
		return {}
	var tp: Vector3 = Combat.enemy_point(target)
	var size: StringName = StringName(str(target.get(&"size_class")))
	var cluster: int = int(senses.call(&"count_near", now, target.global_position, 4.0))
	if ready(hero, &"secondary") and pos.distance_to(target.global_position) > 5.0 and (size == &"large" or size == &"boss" or cluster >= 3):
		return request(&"secondary", tp)
	return {}


func _patch(hero: SquadHero, senses: RefCounted, profile: BotProfile, now: float, target: Node3D, ctx: Dictionary) -> Dictionary:
	var pos: Vector3 = hero.global_position
	var hurt: bool = hero.health < hero.max_health() * profile.low_health
	# Judgment heals inside its circle: drop it on self when hurt, or on a hurt ally under fire.
	if ready(hero, &"secondary"):
		if hurt:
			return request(&"secondary", pos)
		for a in ctx.get("allies", []):
			var ally := a as SquadHero
			if ally != hero and ally.health < ally.max_health() * profile.low_health and ally.global_position.distance_to(pos) <= 25.0 \
					and int(senses.call(&"count_near", now, ally.global_position, 6.0)) >= 1:
				return request(&"secondary", ally.global_position)
	# Light leap toward a downed ally that is far away.
	var reviving: SquadHero = ctx.get("reviving") as SquadHero
	if reviving != null and ready(hero, &"mobility") and reviving.global_position.distance_to(pos) > 8.0:
		return request(&"mobility", Vector3.INF, SquadHero._flat(reviving.global_position - pos))
	# Form: hammer when 2+ enemies are in melee range and health is fine, spell otherwise.
	if ready(hero, &"utility") and now - _last_form_switch >= FORM_HOLD:
		var form: StringName = StringName(str(hero.kit.get(&"form")))
		var close: int = int(senses.call(&"count_near", now, pos, 4.0))
		var want: StringName = &"hammer" if close >= 2 and not hurt else &"spell"
		if want != form:
			_last_form_switch = now
			return request(&"utility")
	if target != null and ready(hero, &"secondary") and int(senses.call(&"count_near", now, target.global_position, 4.0)) >= 3:
		return request(&"secondary", target.global_position)
	return {}


func _away_from_enemies(hero: SquadHero, senses: RefCounted, now: float) -> Vector3:
	var push := Vector3.ZERO
	for e in senses.call(&"actionable", now):
		var off: Vector3 = hero.global_position - (e as Node3D).global_position
		off.y = 0.0
		if off.length() > 0.01:
			push += off.normalized() / maxf(off.length(), 1.0)
	if push.length() < 0.01:
		return -SquadHero._flat(hero.facing_direction())
	return push.normalized()


func _cluster_center(senses: RefCounted, now: float, around: Vector3, radius: float) -> Vector3:
	var sum := Vector3.ZERO
	var n: int = 0
	for e in senses.call(&"actionable", now):
		var p: Vector3 = (e as Node3D).global_position
		if p.distance_to(around) <= radius:
			sum += p
			n += 1
	return sum / float(n) if n > 0 else around
