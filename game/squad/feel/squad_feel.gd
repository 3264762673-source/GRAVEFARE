extends Node
## SQ-FEEL hit-stop director (docs/execution/SQ-FEEL.md, docs/art/d35_reference_board.md §2.3).
## One instance lives under SquadRoot/Effects (SquadFeel.tscn). It listens to CombatEvents.hit_landed /
## enemy_killed and SquadEvents.boss_phase / boss_defeated and turns each resolved hit into:
##   - a target freeze (SquadEnemy.hit_freeze) by feel tier: light / heavy / kill / boss from
##     `feel.hitstop_*_ms`. Automatic fire freezes only the first hit of a burst (same attacker, more
##     than `burst_gap` seconds since its previous light hit; every hit in the burst's first physics
##     frame counts, so one blast still freezes all its targets) and the last hit once a held primary
##     attack is released (hits landed while the trigger was not held, e.g. turrets, never get this
##     final freeze). Overlapping freezes keep the longest remaining time, never a sum.
##   - an attacker freeze for melee hits only: the hero's two AnimationPlayers stop processing
##     (manual callback mode, so the animator's per-tick speed writes cannot restart them) until the
##     real-time deadline. Movement and input keep running; several targets in one swing keep the max.
##   - a global slow motion only for boss blows (the hit that changes a boss phase), boss phase
##     changes and boss / colossus deaths: Engine.time_scale holds `slowmo_scale` (never below 0.1,
##     never 0) for `feel.hitstop_boss_ms`, then returns linearly to 1.0 over `slowmo_recover`.
## Every timer runs on the real clock (Time.get_ticks_usec()). UI, audio and particles are never
## frozen. Leaving squad mode (this node exits the tree) and starting a run or map restore 1.0.
## Presentation only: never changes damage, health, cooldowns or hit results.

const FeelRules = preload("res://game/squad/feel/feel_rules.gd")

## Lowest Engine.time_scale of the boss slow motion (clamped to 0.1 or more).
@export_range(0.1, 1.0, 0.01) var slowmo_scale: float = 0.2
## Real seconds the slow motion takes to return to 1.0 after the hold.
@export var slowmo_recover: float = 0.2
## Real seconds without a light hit from the same attacker that start a new automatic burst.
@export var burst_gap: float = 0.25
## The last hit of a burst is frozen when the primary attack is released at most this many real
## seconds after that hit.
@export var final_shot_window: float = 0.2

## Recent target freezes for checks and debug overlays (newest last, at most 32):
## {"tier", "seconds", "target_id", "attacker_id", "kind" ("hit" | "final"), "usec"}.
var freeze_log: Array[Dictionary] = []
## Light hits that did not freeze because they continued an automatic burst.
var light_suppressed: int = 0
## Slow motions started since the last reset.
var slowmo_count: int = 0
## Melee attacker freezes started (hero animations held), for checks.
var attacker_freezes: int = 0

var _slow_active: bool = false
var _slow_hold_until: int = 0
var _slow_scale: float = 0.2
## AnimationPlayer instance id -> {"player": WeakRef, "mode": int, "until": int, "hero_id": int}.
var _anim_freezes: Dictionary = {}
## Attacker instance id -> {"attacker": WeakRef, "start_frame": int, "at": int, "target": WeakRef,
## "dir": Vector3, "pending": bool} (automatic bursts of light hits).
var _bursts: Dictionary = {}


func _ready() -> void:
	var combat: Node = get_node_or_null(^"/root/CombatEvents")
	if combat != null:
		combat.connect(&"hit_landed", _on_hit_landed)
		combat.connect(&"enemy_killed", _on_enemy_killed)
	var squad: Node = get_node_or_null(^"/root/SquadEvents")
	if squad != null:
		squad.connect(&"boss_phase", _on_boss_phase)
		squad.connect(&"boss_defeated", _on_boss_defeated)
		squad.connect(&"run_started", _on_run_started)
		squad.connect(&"map_started", _on_map_started)


func _exit_tree() -> void:
	reset()


## Drop every effect: time scale back to 1.0, attacker animations released, bursts forgotten.
func reset() -> void:
	if _slow_active or not is_equal_approx(Engine.time_scale, 1.0):
		Engine.time_scale = 1.0
	_slow_active = false
	_slow_hold_until = 0
	for id: int in _anim_freezes.keys():
		_release_anim(id)
	_anim_freezes.clear()
	_bursts.clear()


## True while the boss slow motion (hold or recovery) owns Engine.time_scale.
func slowmo_active() -> bool:
	return _slow_active


## True while `hero`'s animation is held by a melee attacker freeze.
func is_attacker_frozen(hero: Node) -> bool:
	return attacker_freeze_left(hero) > 0.0


## Real seconds left on `hero`'s attacker freeze (0 when none).
func attacker_freeze_left(hero: Node) -> float:
	if hero == null or not is_instance_valid(hero):
		return 0.0
	var now: int = Time.get_ticks_usec()
	var left: int = 0
	var hero_id: int = hero.get_instance_id()
	for rec: Dictionary in _anim_freezes.values():
		if int(rec["hero_id"]) == hero_id:
			left = maxi(left, int(rec["until"]) - now)
	return maxf(0.0, float(left) / 1000000.0)


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_usec()
	_step_slowmo(now)
	_step_anim_freezes(now)
	_step_bursts(now)


# --- Events --------------------------------------------------------------------------------------

func _on_hit_landed(info: HitInfo) -> void:
	if info == null or info.target == null or not is_instance_valid(info.target):
		return
	var tier: StringName = FeelRules.tier_of(info)
	var seconds: float = FeelRules.hitstop_seconds(self, tier)
	var now: int = Time.get_ticks_usec()
	var freeze_target: bool = true
	if tier == FeelRules.TIER_LIGHT:
		freeze_target = _light_starts_burst(info, now)
		if not freeze_target:
			light_suppressed += 1
	if freeze_target and seconds > 0.0:
		_freeze_target(info.target, seconds, info.direction, tier, info.attacker, &"hit")
	if info.is_melee and seconds > 0.0:
		_freeze_attacker(info.attacker, seconds, now)
	if tier == FeelRules.TIER_BOSS:
		_start_slowmo()


func _on_enemy_killed(enemy: Node3D, _info: HitInfo) -> void:
	var size: StringName = FeelRules.size_class_of(enemy)
	if size == &"large" or size == &"boss":
		_start_slowmo()


func _on_boss_phase(boss: Node3D, _phase: int) -> void:
	FeelRules.mark_boss_blow(boss)
	_start_slowmo()


func _on_boss_defeated(_boss: Node3D) -> void:
	_start_slowmo()


func _on_run_started(_hero_ids: Array[StringName], _difficulty: StringName) -> void:
	reset()


func _on_map_started(_index: int, _map_id: StringName) -> void:
	reset()


# --- Target freeze -------------------------------------------------------------------------------

func _freeze_target(target: Node3D, seconds: float, direction: Vector3, tier: StringName, attacker: Node3D,
		kind: StringName) -> void:
	if target == null or not is_instance_valid(target) or not target.has_method(&"hit_freeze"):
		return
	target.call(&"hit_freeze", seconds, direction)
	freeze_log.append({
		"tier": tier,
		"seconds": seconds,
		"target_id": target.get_instance_id(),
		"attacker_id": attacker.get_instance_id() if attacker != null and is_instance_valid(attacker) else 0,
		"kind": kind,
		"usec": Time.get_ticks_usec(),
	})
	if freeze_log.size() > 32:
		freeze_log.pop_front()


## Light-hit burst rule. True when this hit freezes its target: a new burst (gap > burst_gap since
## the attacker's previous light hit, or no attacker) or another hit in the burst's first physics
## frame. Later hits only remember themselves for the final-shot freeze on release.
func _light_starts_burst(info: HitInfo, now: int) -> bool:
	var attacker: Node3D = info.attacker
	if attacker == null or not is_instance_valid(attacker):
		return true
	var key: int = attacker.get_instance_id()
	var frame: int = Engine.get_physics_frames()
	var rec: Dictionary = _bursts.get(key, {})
	var first: bool = rec.is_empty() or now - int(rec["at"]) > int(burst_gap * 1000000.0) \
			or int(rec["start_frame"]) == frame
	if rec.is_empty() or (first and int(rec["start_frame"]) != frame):
		rec = {"attacker": weakref(attacker), "start_frame": frame, "pending": false}
	rec["at"] = now
	rec["target"] = weakref(info.target)
	rec["dir"] = info.direction
	rec["held"] = _primary_held(attacker)
	if not first:
		rec["pending"] = true
	_bursts[key] = rec
	return first


## Final-shot freeze: when a burst's attacker releases the held primary attack shortly after its
## last (suppressed) hit, that last target freezes for the light time. Stale bursts are dropped.
func _step_bursts(now: int) -> void:
	if _bursts.is_empty():
		return
	for key: int in _bursts.keys():
		var rec: Dictionary = _bursts[key]
		var attacker: Node3D = (rec["attacker"] as WeakRef).get_ref() as Node3D
		var age: int = now - int(rec["at"])
		if attacker == null or age > int(maxf(burst_gap, final_shot_window) * 1000000.0) + 100000:
			_bursts.erase(key)
			continue
		if not bool(rec["pending"]) or not bool(rec.get("held", false)) or _primary_held(attacker):
			continue
		rec["pending"] = false
		if age <= int(final_shot_window * 1000000.0):
			var target: Node3D = (rec["target"] as WeakRef).get_ref() as Node3D
			if target != null:
				_freeze_target(target, FeelRules.hitstop_seconds(self, FeelRules.TIER_LIGHT), rec["dir"] as Vector3,
						FeelRules.TIER_LIGHT, attacker, &"final")


func _primary_held(attacker: Node) -> bool:
	var intent: Variant = attacker.get(&"intent")
	if intent is Object and intent != null:
		return bool((intent as Object).get(&"primary"))
	return false


# --- Attacker freeze -----------------------------------------------------------------------------

## Hold the attacking hero's body and upper-body AnimationPlayers for `seconds` (real clock).
func _freeze_attacker(attacker: Node3D, seconds: float, now: int) -> void:
	if attacker == null or not is_instance_valid(attacker):
		return
	var animator: Node = attacker.get_node_or_null(^"Animator")
	if animator == null:
		return
	var until: int = now + int(seconds * 1000000.0)
	attacker_freezes += 1
	for prop: StringName in [&"player", &"upper"]:
		var anim: AnimationPlayer = animator.get(prop) as AnimationPlayer
		if anim == null:
			continue
		var id: int = anim.get_instance_id()
		if _anim_freezes.has(id):
			var rec: Dictionary = _anim_freezes[id]
			rec["until"] = maxi(int(rec["until"]), until)
			continue
		_anim_freezes[id] = {
			"player": weakref(anim),
			"mode": anim.callback_mode_process,
			"until": until,
			"hero_id": attacker.get_instance_id(),
		}
		anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL


func _step_anim_freezes(now: int) -> void:
	if _anim_freezes.is_empty():
		return
	for id: int in _anim_freezes.keys():
		var rec: Dictionary = _anim_freezes[id]
		if now >= int(rec["until"]) or (rec["player"] as WeakRef).get_ref() == null:
			_release_anim(id)
			_anim_freezes.erase(id)


func _release_anim(id: int) -> void:
	var rec: Dictionary = _anim_freezes.get(id, {})
	if rec.is_empty():
		return
	var anim: AnimationPlayer = (rec["player"] as WeakRef).get_ref() as AnimationPlayer
	if anim != null:
		anim.callback_mode_process = int(rec["mode"]) as AnimationMixer.AnimationCallbackModeProcess


# --- Global slow motion --------------------------------------------------------------------------

func _start_slowmo() -> void:
	var hold: float = FeelRules.hitstop_seconds(self, FeelRules.TIER_BOSS)
	var now: int = Time.get_ticks_usec()
	_slow_scale = clampf(slowmo_scale, 0.1, 1.0)
	_slow_hold_until = maxi(_slow_hold_until, now + int(hold * 1000000.0))
	_slow_active = true
	slowmo_count += 1
	Engine.time_scale = maxf(_slow_scale, 0.1)


func _step_slowmo(now: int) -> void:
	if not _slow_active:
		return
	if now < _slow_hold_until:
		Engine.time_scale = maxf(_slow_scale, 0.1)
		return
	var t: float = 1.0
	if slowmo_recover > 0.0:
		t = float(now - _slow_hold_until) / (slowmo_recover * 1000000.0)
	if t >= 1.0:
		Engine.time_scale = 1.0
		_slow_active = false
		return
	Engine.time_scale = maxf(lerpf(_slow_scale, 1.0, t), 0.1)
