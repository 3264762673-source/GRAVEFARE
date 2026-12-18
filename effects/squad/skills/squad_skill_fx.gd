class_name SquadSkillFx
extends Node3D
## Squad skill presentation (design §10 FX-SQ-01 + FX-SQ-05 overclock). Subscribes to
## SquadEvents.skill_used / burst_started / burst_ended / form_changed and
## CombatEvents.weapon_fired. It spawns procedural carriers (disc / flash / beam), never deciding
## damage, ranges or durations: ranges and durations are read from the running hero's HeroData and
## kit, so every effect matches its judgement. Runs single-player on the client (D-09).
##
## The owning SquadRoot instances this scene under Effects. `autoconnect` wires the event buses in
## _ready (the main agent may instead call the methods directly with autoconnect off).

## Effect budgets are halved on the low graphics tier (design §9). The main agent may call
## set_quality("low"/"medium"/"high").
@export var budget_scale: float = 1.0
@export var autoconnect: bool = true

var spawned_total: int = 0
## Live hero outline count (overclock). Read by checks.
var outline_count: int = 0
## Radius (metres) of the most recent ground disc; read by checks.
var last_disc_radius: float = 0.0
## Record of the last spawn (carrier, pos, radius, color, life) for checks and debugging.
var last: Dictionary = {}
## SQ-VFX2 three-stage record: skill_id -> {"charge": int, "impact": int, "dissipate": int}.
var phase_log: Dictionary = {}

## SQ-VFX2 (board §2.4): each class's burst and heavy skill get charge -> impact -> dissipate.
## Value = [class colour key, impact delay s, dissipate delay s, scale].
const THREE_PHASE := {
	&"root_slam": [0.0, 0.08, 0.32, 1.4],
	&"root_cannon": [0.0, 0.0, 0.2, 0.8],
	&"sudo_mark": [0.0, 0.06, 0.4, 1.1],
	&"sudo_kunai": [0.0, 0.0, 0.22, 0.7],
	&"daemon_orbital": [0.0, 0.1, 0.5, 1.3],
	&"daemon_rocket": [0.0, 0.0, 0.25, 0.8],
	&"patch_descent": [0.0, 0.1, 0.55, 1.5],
	&"patch_judgment": [0.0, 0.06, 0.4, 1.0],
}

var _world: Node3D
var _screen: SquadFxScreen
var _outlines: Dictionary = {}
var _timers: Array = []
var _throttle: Dictionary = {}
var _rng := RandomNumberGenerator.new()

const _TROT := {
	&"daemon_minigun": 0.09,
	&"sudo_bolt": 0.04,
	&"patch_bolt": 0.05,
}


func _ready() -> void:
	_world = get_node_or_null(^"World") as Node3D
	if _world == null:
		_world = self
	_screen = get_node_or_null(^"Screen") as SquadFxScreen
	_rng.randomize()
	if autoconnect:
		_connect_bus()


func _exit_tree() -> void:
	unbind()


func _connect_bus() -> void:
	var bus: Node = get_node_or_null(^"/root/SquadEvents")
	if bus != null:
		bus.connect(&"skill_used", skill_used)
		bus.connect(&"burst_started", burst_started)
		bus.connect(&"burst_ended", burst_ended)
		bus.connect(&"form_changed", form_changed)
	var combat: Node = get_node_or_null(^"/root/CombatEvents")
	if combat != null:
		combat.connect(&"weapon_fired", weapon_fired)


func unbind() -> void:
	var bus: Node = get_node_or_null(^"/root/SquadEvents")
	if bus != null:
		if bus.is_connected(&"skill_used", skill_used):
			bus.disconnect(&"skill_used", skill_used)
		if bus.is_connected(&"burst_started", burst_started):
			bus.disconnect(&"burst_started", burst_started)
		if bus.is_connected(&"burst_ended", burst_ended):
			bus.disconnect(&"burst_ended", burst_ended)
		if bus.is_connected(&"form_changed", form_changed):
			bus.disconnect(&"form_changed", form_changed)
	var combat: Node = get_node_or_null(^"/root/CombatEvents")
	if combat != null and combat.is_connected(&"weapon_fired", weapon_fired):
		combat.disconnect(&"weapon_fired", weapon_fired)


func set_quality(level: StringName) -> void:
	match level:
		&"low":
			budget_scale = 0.5
		&"medium":
			budget_scale = 0.75
		_:
			budget_scale = 1.0


func clear() -> void:
	for child in _world.get_children():
		child.queue_free()
	for hero in _outlines.keys():
		var o: Node = _outlines[hero]
		if is_instance_valid(o):
			o.queue_free()
	_outlines.clear()
	outline_count = 0
	_timers.clear()
	_throttle.clear()
	if _screen != null:
		_screen.reset()


# --- Event entry points (names match SquadEvents / CombatEvents) --------------------------------

func skill_used(hero: Node3D, _slot: StringName, skill_id: StringName) -> void:
	if hero == null or not is_instance_valid(hero) or not _allow(skill_id):
		return
	if THREE_PHASE.has(skill_id):
		_phase_charge(hero, skill_id)
	match skill_id:
		&"root_slash":
			_melee_arc(hero, 1.0)
		&"root_slash_heavy":
			_melee_arc(hero, 1.35)
		&"patch_hammer":
			_melee_arc_hammer(hero)
		&"root_cannon":
			_cone(hero)
		&"root_charge":
			_dash(hero)
		&"root_firewall":
			_firewall(hero)
		&"root_slam":
			_slam_start(hero)
		&"sudo_kunai":
			_kunai(hero)
		&"sudo_blink":
			_blink(hero)
		&"sudo_trap":
			_deploy(hero, 15.0, 1.6, &"trap")
		&"sudo_mark":
			_mark(hero)
		&"daemon_minigun":
			_spin(hero)
		&"daemon_rocket":
			_rocket(hero)
		&"daemon_turret":
			_deploy(hero, 1.6, 1.0, &"turret")
		&"daemon_wall":
			_wall(hero)
		&"daemon_orbital":
			_orbital(hero)
		&"patch_judgment":
			_judgment(hero)
		&"patch_leap":
			_leap(hero)
		&"patch_descent":
			_descent(hero)
	if THREE_PHASE.has(skill_id):
		var cfg: Array = THREE_PHASE[skill_id]
		_after(float(cfg[1]), _phase_impact.bind(hero, skill_id))
		_after(float(cfg[2]), _phase_dissipate.bind(hero, skill_id))


# --- SQ-VFX2 three-stage (charge -> impact frame -> dissipate) -----------------------------------
# Presentation only: anchored on the hero / its hand at the moment of use; the skill's own
# judgement, range and duration are untouched (the original carriers above still show them).

func _phase_note(skill_id: StringName, phase: String) -> void:
	var rec: Dictionary = phase_log.get(skill_id, {"charge": 0, "impact": 0, "dissipate": 0})
	rec[phase] = int(rec.get(phase, 0)) + 1
	phase_log[skill_id] = rec


func _phase_anchor(hero: Node3D) -> Vector3:
	var hand: Node3D = hero.get_node_or_null(^"hand_r") as Node3D
	return hand.global_position if hand != null else hero.global_position + Vector3.UP * 1.1


## Charge: a bright converging ring + core glow on the hero (light gathers in).
func _phase_charge(hero: Node3D, skill_id: StringName) -> void:
	var s: float = float((THREE_PHASE[skill_id] as Array)[3])
	var c: Color = SquadFxLib.hero_color(hero)
	SquadFxLib.disc(_world, {
		"pos": hero.global_position, "radius": 1.6 * s, "life": 0.14, "grow": -0.6, "hold": 0.85,
		"fade_in": 0.02, "color": c, "color2": SquadFxLib.WHITE, "inner": 0.8, "outer": 1.0,
		"energy": 2.2, "pixels": 32.0,
	})
	SquadFxLib.flash(_world, {
		"pos": _phase_anchor(hero), "size": 0.45 * s, "life": 0.14, "color_core": SquadFxLib.WHITE,
		"color_edge": c, "energy": 2.4,
	})
	_phase_note(skill_id, "charge")


## Impact frame: a hard white star with a class-colour rim (1–2 rendered frames of peak).
## `hero_ref` is untyped: the delayed call may run after the hero was freed (scene change, tests),
## and a freed object cannot be passed to a typed Node3D parameter.
func _phase_impact(hero_ref: Variant, skill_id: StringName) -> void:
	if hero_ref == null or not is_instance_valid(hero_ref):
		return
	var hero: Node3D = hero_ref as Node3D
	var s: float = float((THREE_PHASE[skill_id] as Array)[3])
	SquadFxLib.flash(_world, {
		"pos": _phase_anchor(hero), "size": 1.3 * s, "life": 0.07, "color_core": SquadFxLib.WHITE,
		"color_edge": SquadFxLib.hero_color(hero), "shape": 1.0, "points": 8.0, "inner": 0.28,
		"energy": 3.0,
	})
	_phase_note(skill_id, "impact")


## Dissipate: a thin expanding pixel ring that erodes away (untyped `hero_ref`, see above).
func _phase_dissipate(hero_ref: Variant, skill_id: StringName) -> void:
	if hero_ref == null or not is_instance_valid(hero_ref):
		return
	var hero: Node3D = hero_ref as Node3D
	var s: float = float((THREE_PHASE[skill_id] as Array)[3])
	SquadFxLib.disc(_world, {
		"pos": hero.global_position, "radius": 1.4 * s, "life": 0.35, "grow": 1.2, "hold": 0.1,
		"fade_in": 0.01, "color": SquadFxLib.hero_color(hero), "color2": SquadFxLib.WHITE,
		"inner": 0.9, "outer": 1.0, "energy": 1.4, "pixels": 24.0,
	})
	_phase_note(skill_id, "dissipate")


func weapon_fired(weapon_id: StringName, muzzle: Transform3D) -> void:
	if not _allow_carrier(weapon_id):
		return
	var style: Dictionary = _weapon_style(weapon_id)
	var from: Vector3 = muzzle.origin
	var dir: Vector3 = -muzzle.basis.z.normalized()
	if dir.length() < 0.5:
		dir = Vector3.FORWARD
	_flash({
		"pos": from, "size": float(style["size"]), "life": 0.09,
		"color_core": style["core"], "color_edge": style["edge"],
		"shape": float(style.get("shape", 0.0)), "points": float(style.get("points", 6.0)),
		"energy": float(style.get("energy", 2.2)),
		"light": bool(style.get("light", false)), "light_color": style["edge"],
		"light_range": float(style.get("light_range", 5.0)),
	})
	if bool(style.get("tracer", false)):
		var length: float = float(style.get("tracer_len", 8.0))
		_beam({
			"from": from, "to": from + dir * length, "radius": float(style.get("tracer_r", 0.06)),
			"life": float(style.get("tracer_life", 0.1)), "color": style["edge"],
			"color_tip": style["core"], "head_pos": 0.35, "fade_pow": 1.6, "energy": 1.5,
		})
	if bool(style.get("shell", false)):
		var side: Vector3 = Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.9 else dir.cross(Vector3.UP).normalized()
		_flash({
			"pos": from + side * 0.15 + Vector3.DOWN * 0.05, "size": 0.12, "life": 0.2,
			"color_core": SquadFxLib.GOLD, "color_edge": SquadFxLib.ORANGE, "energy": 1.6,
		})


func burst_started(hero: Node3D) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	if _outlines.has(hero) and is_instance_valid(_outlines[hero]):
		(_outlines[hero] as Node).call(&"play", hero, SquadFxLib.GOLD, 2.2)
	else:
		_outlines[hero] = SquadFxLib.outline(_world, hero, SquadFxLib.GOLD, 2.2)
		outline_count += 1
	if _screen != null:
		_screen.start()


func burst_ended(hero: Node3D) -> void:
	if _outlines.has(hero):
		var o: Node = _outlines[hero]
		if is_instance_valid(o):
			o.call(&"stop")
		_outlines.erase(hero)
		outline_count = maxi(outline_count - 1, 0)
	if _screen != null:
		_screen.stop()


## Current overclock screen border strength (0..1); read by checks.
func screen_level() -> float:
	return _screen.level if _screen != null else 0.0


func form_changed(hero: Node3D, form: StringName) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	var hammer: bool = form == &"hammer"
	var c: Color = Color(1.0, 0.75, 0.35) if hammer else Color(0.95, 0.9, 0.6)
	_disc({
		"pos": hero.global_position, "radius": 2.2, "life": 0.32, "grow": 0.4, "hold": 0.2,
		"color": c, "color2": SquadFxLib.WHITE, "inner": 0.75, "outer": 1.0, "energy": 2.4,
		"yaw": SquadFxLib.facing_yaw(_facing(hero)),
	})
	_flash({
		"pos": hero.global_position + Vector3.UP * 1.1, "size": 1.3, "life": 0.28,
		"color_core": SquadFxLib.WHITE, "color_edge": c, "shape": 1.0, "points": 6.0,
		"energy": 2.6, "light": true, "light_color": c, "light_range": 6.0,
	})


# --- Reads -------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	var i: int = 0
	while i < _timers.size():
		var e: Dictionary = _timers[i]
		e["t"] = float(e["t"]) - delta
		if float(e["t"]) <= 0.0:
			_timers.remove_at(i)
			var fn: Callable = e["fn"]
			if fn.is_valid():
				fn.call()
		else:
			i += 1


func _after(seconds: float, fn: Callable) -> void:
	_timers.append({"t": seconds, "fn": fn})


func _allow(skill_id: StringName) -> bool:
	return _allow_carrier(skill_id)


func _allow_carrier(id: StringName) -> bool:
	var iv: float = float(_TROT.get(id, 0.0))
	if iv <= 0.0:
		return true
	var now: float = float(Time.get_ticks_msec()) * 0.001
	if now - float(_throttle.get(id, -99.0)) < iv:
		return false
	_throttle[id] = now
	return true


func _data(hero: Node3D) -> HeroData:
	var d: Variant = hero.get("data")
	return d if d is HeroData else null


func _rng_f(hero: Node3D, key: String, def: float) -> float:
	var kit: Variant = hero.get("kit")
	if kit == null:
		return def
	var v: Variant = (kit as Object).get(key)
	return float(v) if v != null else def


func _facing(hero: Node3D) -> Vector3:
	if hero.has_method(&"facing_direction"):
		var f: Variant = hero.call(&"facing_direction")
		if f is Vector3:
			return f
	var z: Vector3 = -hero.global_transform.basis.z
	z.y = 0.0
	return z.normalized() if z.length() > 0.001 else Vector3.FORWARD


func _aim_dir(hero: Node3D, from: Vector3) -> Vector3:
	if hero.has_method(&"aim_direction_from"):
		var d: Variant = hero.call(&"aim_direction_from", from)
		if d is Vector3:
			return d
	return _facing(hero)


func _target_ground(hero: Node3D, max_range: float) -> Vector3:
	var kit: Variant = hero.get("kit")
	if kit != null and (kit as Object).has_method(&"target_ground"):
		var p: Variant = (kit as Object).call(&"target_ground", max_range)
		if p is Vector3:
			return p
	return hero.global_position + _facing(hero) * minf(max_range, 8.0)


# --- Spawn helpers -----------------------------------------------------------------------------

func _disc(cfg: Dictionary) -> Node3D:
	spawned_total += 1
	last_disc_radius = float(cfg.get("radius", 0.0))
	last = cfg.duplicate()
	last["carrier"] = "disc"
	return SquadFxLib.disc(_world, cfg)


func _flash(cfg: Dictionary) -> Node3D:
	spawned_total += 1
	last = cfg.duplicate()
	last["carrier"] = "flash"
	return SquadFxLib.flash(_world, cfg)


func _beam(cfg: Dictionary) -> Node3D:
	spawned_total += 1
	last = cfg.duplicate()
	last["carrier"] = "beam"
	return SquadFxLib.beam(_world, cfg)


# --- Skill visuals -----------------------------------------------------------------------------

func _melee_arc(hero: Node3D, scale: float) -> void:
	var d: HeroData = _data(hero)
	var radius: float = (d.primary_range if d != null else 3.2) * scale
	var half: float = deg_to_rad(_rng_f(hero, "swing_angle", 110.0) * 0.5)
	var c: Color = SquadFxLib.hero_color(hero)
	_disc({
		"pos": hero.global_position, "radius": radius, "life": 0.26, "grow": 0.3, "hold": 0.25,
		"color": c, "color2": SquadFxLib.WHITE, "style": 2, "inner": 0.35, "outer": 1.0,
		"angle_a": -half, "angle_b": half, "soft": 0.09, "energy": 2.4, "pixels": 40.0,
		"yaw": SquadFxLib.facing_yaw(_facing(hero)),
	})


func _melee_arc_hammer(hero: Node3D) -> void:
	var reach: float = _rng_f(hero, "hammer_reach", 3.0)
	var half: float = deg_to_rad(_rng_f(hero, "hammer_angle", 110.0) * 0.5)
	_disc({
		"pos": hero.global_position, "radius": reach, "life": 0.28, "grow": 0.3, "hold": 0.25,
		"color": Color(1.0, 0.75, 0.35), "color2": SquadFxLib.WHITE, "style": 2,
		"inner": 0.3, "outer": 1.0, "angle_a": -half, "angle_b": half, "energy": 2.6, "pixels": 40.0,
		"yaw": SquadFxLib.facing_yaw(_facing(hero)),
	})


func _cone(hero: Node3D) -> void:
	var d: HeroData = _data(hero)
	if d == null:
		return
	var back: Node3D = hero.get_node_or_null(^"back") as Node3D
	var from: Vector3 = (back.global_position + Vector3.UP * 0.35) if back != null else hero.global_position + Vector3.UP * 1.1
	var dir: Vector3 = _aim_dir(hero, from)
	var pellets: int = SquadFxLib.budget(d.secondary_count, budget_scale)
	var spread: float = deg_to_rad(_rng_f(hero, "cannon_spread_deg", 7.0)) * float(d.secondary_count - 1)
	var c: Color = SquadFxLib.hero_color(hero)
	for i in pellets:
		var t: float = 0.0 if pellets == 1 else (float(i) / float(pellets - 1) - 0.5) * 2.0
		var dd: Vector3 = dir.rotated(Vector3.UP, t * spread * 0.5)
		_beam({
			"from": from, "to": from + dd * d.secondary_range, "radius": 0.05, "life": 0.14,
			"color": c, "color_tip": SquadFxLib.WHITE, "head_pos": 0.5, "fade_pow": 1.8, "energy": 1.6,
		})


func _dash(hero: Node3D) -> void:
	var d: HeroData = _data(hero)
	var dist: float = d.mobility_distance if d != null else 8.0
	var dur: float = maxf(d.mobility_duration if d != null else 0.35, 0.05)
	var dir: Vector3 = _facing(hero)
	var start: Vector3 = hero.global_position
	var c: Color = SquadFxLib.hero_color(hero)
	_beam({
		"from": start + Vector3.UP * 0.6, "to": start + dir * dist + Vector3.UP * 0.6,
		"radius": 0.35, "life": dur, "color": c, "color_tip": SquadFxLib.WHITE,
		"head_pos": 0.0, "fade_pow": 0.8, "energy": 1.1,
	})
	var puffs: int = SquadFxLib.budget(6, budget_scale)
	for i in puffs:
		var k: float = float(i) / float(maxi(puffs, 1))
		_after(dur * k, _dust.bind(start + dir * (dist * k), c))


func _dust(pos: Vector3, c: Color) -> void:
	_flash({
		"pos": pos + Vector3.UP * 0.3, "size": 0.9, "life": 0.35,
		"color_core": Color(c, 0.5), "color_edge": Color(c, 0.25), "energy": 1.4, "soft": 0.6,
	})


func _firewall(hero: Node3D) -> void:
	var dist: float = _rng_f(hero, "firewall_distance", 1.6)
	var dur: float = 4.0
	var d: HeroData = _data(hero)
	if d != null:
		dur = d.utility_duration
	var half: float = deg_to_rad(70.0)
	_disc({
		"pos": hero.global_position, "radius": dist + 0.6, "life": dur, "hold": 0.9,
		"color": Color(0.45, 0.85, 1.0), "color2": SquadFxLib.WHITE, "style": 2,
		"inner": 0.75, "outer": 1.0, "angle_a": -half, "angle_b": half, "soft": 0.2,
		"energy": 1.6, "yaw": SquadFxLib.facing_yaw(_facing(hero)), "follow": hero, "face_follow": true,
	})


func _slam_start(hero: Node3D) -> void:
	_disc({
		"pos": hero.global_position, "radius": 2.2, "life": 0.3, "grow": 0.8, "hold": 0.2,
		"color": SquadFxLib.hero_color(hero), "color2": SquadFxLib.WHITE,
		"inner": 0.6, "outer": 1.0, "energy": 2.0, "pixels": 32.0,
	})
	_beam({
		"from": hero.global_position, "to": hero.global_position + Vector3.UP * 3.0,
		"radius": 0.4, "life": 0.25, "color": SquadFxLib.hero_color(hero), "head_pos": 0.2,
		"fade_pow": 1.2, "energy": 1.4, "soft_radius": 0.7,
	})


func _kunai(hero: Node3D) -> void:
	var d: HeroData = _data(hero)
	if d == null:
		return
	var hand: Node3D = hero.get_node_or_null(^"hand_l") as Node3D
	var from: Vector3 = hand.global_position if hand != null else hero.global_position + Vector3.UP * 1.1
	var dir: Vector3 = _aim_dir(hero, from)
	var n: int = d.secondary_count
	var fan: float = deg_to_rad(d.secondary_spread_deg) * float(maxi(n - 1, 1))
	var c: Color = SquadFxLib.hero_color(hero)
	for i in n:
		var t: float = 0.0 if n == 1 else float(i) / float(n - 1) - 0.5
		var dd: Vector3 = dir.rotated(Vector3.UP, -t * fan)
		_beam({
			"from": from, "to": from + dd * d.secondary_range, "radius": 0.05, "life": 0.16,
			"color": c, "color_tip": SquadFxLib.WHITE, "head_pos": 0.5, "fade_pow": 1.8, "energy": 1.7,
		})


func _blink(hero: Node3D) -> void:
	var c: Color = SquadFxLib.hero_color(hero)
	_flash({
		"pos": hero.global_position + Vector3.UP * 1.0, "size": 1.6, "life": 0.4,
		"color_core": Color(c, 0.4), "color_edge": Color(c, 0.2), "energy": 1.5, "soft": 0.6,
	})
	_disc({
		"pos": hero.global_position, "radius": 1.4, "life": 0.4, "grow": 0.6, "hold": 0.25,
		"color": Color(0.75, 0.75, 0.85), "color2": SquadFxLib.WHITE, "inner": 0.6, "outer": 1.0,
		"energy": 1.2,
	})


func _deploy(hero: Node3D, range: float, radius: float, _kind: StringName) -> void:
	var at: Vector3 = _target_ground(hero, range)
	var c: Color = SquadFxLib.hero_color(hero)
	_disc({
		"pos": at, "radius": radius, "life": 0.5, "grow": 0.25, "hold": 0.4,
		"color": c, "color2": SquadFxLib.WHITE, "inner": 0.8, "outer": 1.0, "energy": 2.0,
		"pixels": 24.0,
	})
	_beam({
		"from": at, "to": at + Vector3.UP * 2.0, "radius": radius * 0.35, "life": 0.35,
		"color": c, "color_tip": SquadFxLib.WHITE, "head_pos": 0.3, "energy": 1.3, "soft_radius": 0.85,
	})


func _mark(hero: Node3D) -> void:
	var d: HeroData = _data(hero)
	var kit: Variant = hero.get("kit")
	var marked: Array = []
	if kit != null:
		var m: Variant = (kit as Object).get("marked")
		if m is Array:
			marked = m
	var c: Color = SquadFxLib.hero_color(hero)
	var count: int = mini(SquadFxLib.budget(marked.size(), budget_scale), marked.size())
	for i in count:
		var e: Node3D = marked[i] as Node3D
		if e == null or not is_instance_valid(e):
			continue
		var p: Vector3 = e.global_position + Vector3.UP * 1.5
		_flash({
			"pos": p, "size": 0.9, "life": 0.5, "color_core": SquadFxLib.WHITE, "color_edge": c,
			"shape": 1.0, "points": 4.0, "energy": 2.4,
		})
		_beam({
			"from": e.global_position, "to": p, "radius": 0.06, "life": 0.5, "color": c,
			"color_tip": SquadFxLib.WHITE, "head_pos": 0.4, "energy": 1.6,
		})
	if d != null:
		_disc({
			"pos": hero.global_position, "radius": 2.0, "life": 0.4, "grow": 0.5, "hold": 0.2,
			"color": c, "color2": SquadFxLib.WHITE, "inner": 0.85, "outer": 1.0, "energy": 1.6,
		})


func _spin(hero: Node3D) -> void:
	var hand: Node3D = hero.get_node_or_null(^"hand_r") as Node3D
	var from: Vector3 = hand.global_position if hand != null else hero.global_position + Vector3.UP * 1.1
	_flash({
		"pos": from, "size": 0.5, "life": 0.16, "color_core": SquadFxLib.WHITE,
		"color_edge": SquadFxLib.ORANGE, "energy": 1.6, "light": true,
		"light_color": SquadFxLib.ORANGE, "light_range": 4.0,
	})


func _rocket(hero: Node3D) -> void:
	var hand: Node3D = hero.get_node_or_null(^"hand_r") as Node3D
	var from: Vector3 = hand.global_position if hand != null else hero.global_position + Vector3.UP * 1.1
	var dir: Vector3 = _aim_dir(hero, from)
	_flash({
		"pos": from - dir * 0.3, "size": 0.9, "life": 0.22, "color_core": Color(1.0, 0.8, 0.5),
		"color_edge": SquadFxLib.ORANGE, "energy": 2.2, "light": true, "light_color": SquadFxLib.ORANGE,
		"light_range": 6.0,
	})


func _wall(hero: Node3D) -> void:
	var dist: float = _rng_f(hero, "wall_distance", 2.5)
	var dir: Vector3 = _facing(hero)
	var mid: Vector3 = hero.global_position + dir * dist
	var c: Color = SquadFxLib.hero_color(hero)
	_beam({
		"from": mid - dir.cross(Vector3.UP).normalized() * 3.0, "to": mid + dir.cross(Vector3.UP).normalized() * 3.0,
		"radius": 0.25, "life": 0.4, "color": c, "color_tip": SquadFxLib.WHITE, "head_pos": 0.6,
		"fade_pow": 1.0, "energy": 1.5,
	})
	_disc({
		"pos": mid, "radius": dist + 1.0, "life": 0.5, "hold": 0.4, "color": c,
		"color2": SquadFxLib.WHITE, "style": 2, "inner": 0.8, "outer": 1.0,
		"angle_a": -deg_to_rad(55.0), "angle_b": deg_to_rad(55.0), "soft": 0.2, "energy": 1.6,
		"yaw": SquadFxLib.facing_yaw(dir),
	})


func _orbital(hero: Node3D) -> void:
	var range: float = _rng_f(hero, "orbital_range", 40.0)
	var at: Vector3 = _target_ground(hero, range)
	var d: HeroData = _data(hero)
	var radius: float = d.burst_radius if d != null else 6.0
	var life: float = d.burst_duration if d != null else 3.0
	var c: Color = SquadFxLib.ORANGE
	_disc({
		"pos": at, "radius": radius, "life": life, "hold": 0.85, "color": c,
		"color2": Color(1.0, 0.9, 0.5), "inner": 0.9, "outer": 1.0, "energy": 1.8, "pixels": 48.0,
	})
	_beam({
		"from": at, "to": at + Vector3.UP * 24.0, "radius": radius * 0.3, "life": life,
		"color": Color(c, 0.5), "color_tip": SquadFxLib.WHITE, "head_pos": 0.0, "fade_pow": 1.5,
		"energy": 1.0, "soft_radius": 0.85,
	})


func _judgment(hero: Node3D) -> void:
	var range: float = _rng_f(hero, "pillar_range", 30.0)
	var at: Vector3 = _target_ground(hero, range)
	# design §4: judgment pillar = 4 m radius 500 % + friendly heal.
	_disc({
		"pos": at, "radius": 4.0, "life": 0.7, "hold": 0.3, "color": SquadFxLib.GOLD,
		"color2": SquadFxLib.WHITE, "style": 2, "inner": 0.0, "outer": 1.0, "soft": 0.25,
		"angle_a": -PI, "angle_b": PI, "energy": 1.6,
	})
	_disc({
		"pos": at, "radius": 4.0, "life": 0.9, "hold": 0.5, "color": SquadFxLib.HEAL,
		"color2": SquadFxLib.WHITE, "inner": 0.85, "outer": 1.0, "energy": 1.8,
	})
	_beam({
		"from": at, "to": at + Vector3.UP * 12.0, "radius": 1.2, "life": 0.7, "color": SquadFxLib.GOLD,
		"color_tip": SquadFxLib.WHITE, "head_pos": 0.0, "fade_pow": 1.4, "energy": 1.4, "soft_radius": 0.85,
	})


func _leap(hero: Node3D) -> void:
	var d: HeroData = _data(hero)
	var dist: float = d.mobility_distance if d != null else 7.0
	var dur: float = maxf(d.mobility_duration if d != null else 0.3, 0.05)
	var dir: Vector3 = _facing(hero)
	var start: Vector3 = hero.global_position
	var puffs: int = SquadFxLib.budget(5, budget_scale)
	for i in puffs:
		var k: float = float(i) / float(maxi(puffs, 1))
		_after(dur * k, _heal_spark.bind(start + dir * (dist * k)))


func _heal_spark(pos: Vector3) -> void:
	_flash({
		"pos": pos + Vector3.UP * 0.6, "size": 0.5, "life": 0.5, "color_core": SquadFxLib.WHITE,
		"color_edge": SquadFxLib.HEAL, "energy": 2.0,
	})
	_disc({
		"pos": pos, "radius": 1.1, "life": 0.5, "grow": 0.5, "hold": 0.3, "color": SquadFxLib.HEAL,
		"color2": SquadFxLib.WHITE, "inner": 0.8, "outer": 1.0, "energy": 1.6,
	})


func _descent(hero: Node3D) -> void:
	var d: HeroData = _data(hero)
	var radius: float = d.burst_radius if d != null else 20.0
	_disc({
		"pos": hero.global_position, "radius": radius, "life": 1.0, "grow": 0.6, "hold": 0.5,
		"color": SquadFxLib.GOLD, "color2": SquadFxLib.WHITE, "inner": 0.9, "outer": 1.0, "energy": 2.2,
	})
	_beam({
		"from": hero.global_position, "to": hero.global_position + Vector3.UP * 16.0,
		"radius": 2.0, "life": 0.9, "color": SquadFxLib.GOLD, "color_tip": SquadFxLib.WHITE,
		"head_pos": 0.0, "fade_pow": 1.5, "energy": 1.6, "soft_radius": 0.85,
	})
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var ally: Node3D = node as Node3D
		if ally == null or not is_instance_valid(ally):
			continue
		if ally.global_position.distance_to(hero.global_position) > radius:
			continue
		_disc({
			"pos": ally.global_position, "radius": 2.4, "life": 0.9, "grow": 0.4, "hold": 0.5,
			"color": SquadFxLib.GOLD if not _is_downed(ally) else Color(0.6, 1.0, 0.7),
			"color2": SquadFxLib.WHITE, "inner": 0.85, "outer": 1.0, "energy": 1.8,
		})
		_flash({
			"pos": ally.global_position + Vector3.UP * 1.0, "size": 1.2, "life": 0.6,
			"color_core": SquadFxLib.WHITE, "color_edge": SquadFxLib.GOLD, "energy": 2.2,
		})


func _is_downed(hero: Node3D) -> bool:
	if hero.has_method(&"is_downed"):
		return bool(hero.call(&"is_downed"))
	return false


func _weapon_style(id: StringName) -> Dictionary:
	match id:
		&"root_cannon":
			return {"core": SquadFxLib.WHITE, "edge": SquadFxLib.CYAN, "size": 0.75, "points": 7.0, "shape": 1.0, "energy": 2.6, "light": true, "light_range": 6.0, "tracer": true, "tracer_len": 14.0, "tracer_r": 0.05, "tracer_life": 0.12}
		&"sudo_bolt":
			return {"core": SquadFxLib.WHITE, "edge": Color(1.0, 0.35, 0.3), "size": 0.35, "tracer": true, "tracer_len": 12.0, "tracer_r": 0.035}
		&"sudo_bolt_charged":
			return {"core": SquadFxLib.WHITE, "edge": Color(1.0, 0.3, 0.25), "size": 0.55, "tracer": true, "tracer_len": 20.0, "tracer_r": 0.06, "light": true, "light_range": 5.0}
		&"sudo_kunai":
			return {"core": SquadFxLib.WHITE, "edge": Color(1.0, 0.35, 0.3), "size": 0.35, "shape": 1.0, "points": 3.0, "tracer": true, "tracer_len": 6.0, "tracer_r": 0.04}
		&"sudo_mark":
			return {"core": SquadFxLib.WHITE, "edge": Color(1.0, 0.4, 0.35), "size": 0.4, "tracer": true, "tracer_len": 10.0, "tracer_r": 0.04}
		&"daemon_minigun":
			return {"core": SquadFxLib.WHITE, "edge": SquadFxLib.ORANGE, "size": 0.3, "energy": 1.8, "shell": true, "tracer": true, "tracer_len": 6.0, "tracer_r": 0.03, "tracer_life": 0.08}
		&"daemon_rocket":
			return {"core": Color(1.0, 0.85, 0.6), "edge": SquadFxLib.ORANGE, "size": 0.5, "energy": 2.2, "light": true, "light_range": 5.0, "tracer": true, "tracer_len": 8.0, "tracer_r": 0.09, "tracer_life": 0.16}
		&"patch_bolt":
			return {"core": SquadFxLib.WHITE, "edge": Color(1.0, 0.9, 0.55), "size": 0.4, "light": true, "light_range": 4.0, "tracer": true, "tracer_len": 10.0, "tracer_r": 0.05}
		_:
			return {"core": SquadFxLib.WHITE, "edge": SquadFxLib.CYAN, "size": 0.3, "energy": 1.6}
