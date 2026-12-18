extends SceneTree
## D40-AC-04 / part of D40-AC-05 (docs/design_v2.md §16, §17.1): block, parry, dodge, telegraphs,
## vulnerability, glory kill and the finisher dispatch, driven by real xeno attacks and the
## player's intent (block held, dodge one-shot, melee one-shot). Run rendered for screenshots:
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_defence_check.gd --label D40-DEF
## Prints V2_DEFENCE_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"
const DRILL_XENO := "res://game/v2/training/TrainingXeno.tscn"
const CUES := [
	&"telegraph_parry",
	&"telegraph_unblockable",
	&"telegraph_end",
	&"parried",
	&"blocked",
	&"dodged",
	&"perfect_dodge",
	&"vulnerable_start",
	&"vulnerable_end",
	&"finisher_ready",
]

var u: Util
var game: Node
var player: CharacterBody3D
var intent: Object
var enemies: Node
var mission: Node
var cues: Array = []
var events: Array = []
var kills: Array = []
var home := Vector3(30, 0.05, 40.5)
var hit_frames: int = 21


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	game.get_node("MenuLayer/Menus").call(&"start_mission")
	await u.frames(40)
	var level: Node = game.get("level")
	var intro: Node = level.get_node_or_null("IntroShot")
	if intro != null:
		intro.call(&"skip")
	await u.frames(4)
	player = game.get("player")
	intent = player.get("intent")
	enemies = level.get_node("Enemies")
	mission = level.get_node("Mission")
	for node in enemies.get_children():
		node.queue_free()
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(
			&"enemy_cue",
			func(
					e: Node3D,
					cue: StringName
			) -> void: cues.append([e, cue, Engine.get_physics_frames()])
	)
	bus.connect(
			&"enemy_killed",
			func(
					e: Node3D,
					info: Object
			) -> void: kills.append(
					[e, info.get("weapon_id"), bool(info.get("is_melee")), int(info.get("tier"))]
			)
	)
	player.connect(
			&"defence_event",
			func(
					result: StringName,
					attacker: Node3D
			) -> void: events.append([result, attacker, Engine.get_physics_frames()])
	)
	var indicator: Control = (
			load("res://game/v2/hud/DefenceIndicator.tscn") as PackedScene
	).instantiate()
	game.get_node("HudLayer").add_child(indicator)
	await u.frames(4)

	await _classic_mode_check()
	player.set(&"defence_enabled", true)
	player.call(&"set_input_owner", &"script")
	await _touch_check()
	await _block_check(indicator)
	await _parry_check()
	await _parry_blue_check()
	await _unblockable_check()
	await _dodge_move_check(indicator)
	await _dodge_attack_checks()
	await _mash_check(indicator)
	await _glory_check()
	await _cinematic_check()
	_charge_ratio_check()
	# With the real FinisherStage (D40-ELITE) the cinematic path skips the fake stage's wait, so
	# let any perfect-dodge slow motion finish on real time before the final time-scale assertion.
	await _settle()
	await u.frames(60)
	var seen := {}
	for c in cues:
		seen[c[1]] = true
	for cue_name in CUES:
		u.check(seen.has(cue_name), "cue broadcast: %s" % cue_name)
	u.data["cues_seen"] = seen.keys().map(func(k: StringName) -> String: return String(k))
	u.check(is_equal_approx(Engine.time_scale, 1.0), "time scale back to 1.0 at the end")
	u.finish("V2_DEFENCE_RESULT")


# ---------- helpers ----------


func _place_player() -> void:
	player.global_position = home
	player.rotation.y = 0.0
	player.set(&"pitch", 0.0)
	(player.get("head") as Node3D).rotation.x = 0.0
	player.set(&"velocity", Vector3.ZERO)
	player.call(&"set_armor_capacity", 100.0)
	player.set(&"armor", 50.0)
	player.set(&"health", 100.0)
	player.set(&"invulnerable", false)
	intent.call(&"clear")


## Look down at a close xeno for the screenshots (pitch only; movement and hits are unaffected).
func _look_down() -> void:
	player.set(&"pitch", -0.38)
	(player.get("head") as Node3D).rotation.x = -0.38


func _forward() -> Vector3:
	return Vector3(0, 0, -1)


func _spawn(
		scene_path: String,
		node_name: String,
		offset: Vector3,
		charger: bool = false
) -> Node3D:
	var e: Node3D = (load(scene_path) as PackedScene).instantiate()
	e.name = node_name
	if scene_path == DRILL_XENO:
		e.set(&"stationary", true)
	enemies.add_child(e)
	e.global_position = home + offset
	e.rotation.y = 0.0
	if e.has_method(&"set_charger"):
		e.call(&"set_charger", charger)
	return e


func _settle(extra: int = 6) -> void:
	var guard := 0
	while Engine.time_scale < 0.999 and guard < 300:
		await u.frames(1)
		guard += 1
	await u.frames(extra)


func _await_state(e: Node3D, wanted: StringName, limit: int = 180) -> bool:
	var n := 0
	while is_instance_valid(e) and e.get("state") != wanted and n < limit:
		await u.frames(1)
		n += 1
	return is_instance_valid(e) and e.get("state") == wanted


func _pool() -> float:
	return float(player.get("armor")) + float(player.get("health"))


func _event_for(e: Node3D) -> Array:
	for ev in events:
		if ev[1] == e:
			return ev
	return []


func _cue_for(e: Node3D, cue: StringName) -> bool:
	for c in cues:
		if c[0] == e and c[1] == cue:
			return true
	return false


func _kill_for(e: Node3D) -> Array:
	for k in kills:
		if k[0] == e:
			return k
	return []


func _mission_armor() -> float:
	return float((mission.get("stats") as Dictionary).get("armor_gained", 0.0))


func _drop(e: Node3D) -> void:
	if is_instance_valid(e):
		e.queue_free()


func _key(physical: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = physical
	ev.pressed = pressed
	Input.parse_input_event(ev)


# ---------- scenarios ----------

## defence_enabled == false: Q kicks, Space jumps, enemy damage takes the old path.
func _classic_mode_check() -> void:
	_place_player()
	player.set(&"defence_enabled", false)
	player.call(&"set_input_owner", &"desktop")
	var kicked: Array = []
	var bus: Node = root.get_node("/root/CombatEvents")
	var on_kick := func(_hit: bool) -> void: kicked.append(true)
	bus.connect(&"kicked", on_kick)
	_key(KEY_Q, true)
	await u.frames(2)
	u.check(not bool(player.call(&"is_blocking")), "classic: Q does not block")
	_key(KEY_Q, false)
	await u.frames(40)
	u.check(kicked.size() == 1, "classic: Q kicks")
	bus.disconnect(&"kicked", on_kick)
	_key(KEY_SPACE, true)
	await u.frames(3)
	u.check(float(player.get("velocity").y) > 1.0, "classic: Space jumps")
	u.check(not bool(player.call(&"is_dodging")), "classic: Space does not dodge")
	_key(KEY_SPACE, false)
	await u.frames(50)
	# Old damage path: a held block intent changes nothing; the bite is full damage.
	player.call(&"set_input_owner", &"script")
	_place_player()
	await u.frames(2)
	intent.set(&"block", true)
	var x := _spawn(XENO, "ClassicBiter", _forward() * 1.4)
	var before := _pool()
	x.call(&"setup_swarm", player, false, Vector3.INF)
	await _await_state(x, &"attack")
	await u.frames(2)
	u.check(
			is_equal_approx(before - _pool(), float(x.get("data").attack_damage)),
			"classic: bite is full damage with block held"
	)
	u.check(_event_for(x).is_empty(), "classic: no defence_event")
	u.check(
			String(player.call(&"resolve_enemy_attack", x, 5.0, &"parry", &"xeno")) == "hit",
			"classic: resolve_enemy_attack == take_damage"
	)
	_drop(x)
	# Desktop keys in V2 mode: Q blocks, Space dodges, neither kicks nor jumps.
	player.set(&"defence_enabled", true)
	player.call(&"set_input_owner", &"desktop")
	_place_player()
	await u.frames(30)
	var kicked2: Array = []
	var on_kick2 := func(_hit: bool) -> void: kicked2.append(true)
	bus.connect(&"kicked", on_kick2)
	_key(KEY_Q, true)
	await u.frames(3)
	u.check(
			bool(player.call(&"is_blocking")) and bool(player.call(&"in_parry_window")),
			"V2 desktop: Q held blocks with a parry window"
	)
	_key(KEY_Q, false)
	await u.frames(40)
	u.check(kicked2.is_empty(), "V2 desktop: Q does not kick")
	bus.disconnect(&"kicked", on_kick2)
	_key(KEY_SPACE, true)
	await u.frames(3)
	u.check(bool(player.call(&"is_dodging")), "V2 desktop: Space dodges")
	u.check(float(player.get("velocity").y) < 1.0, "V2 desktop: Space does not jump")
	_key(KEY_SPACE, false)
	await u.frames(60)


func _touch_check() -> void:
	var touch: Control = game.get_node("HudLayer/TouchControls")
	await u.frames(3)
	var block_b: Button = touch.call(&"button", &"block")
	var dodge_b: Button = touch.call(&"button", &"dodge")
	u.check(
			block_b != null and block_b.visible and dodge_b != null and dodge_b.visible,
			"touch: block and dodge buttons shown in V2"
	)
	u.check(
			not (touch.call(&"button", &"kick") as Button).visible
			and not (touch.call(&"button", &"jump") as Button).visible,
			"touch: kick and jump hidden in V2"
	)
	block_b.button_down.emit()
	await u.frames(3)
	u.check(bool(player.call(&"is_blocking")), "touch: holding block blocks")
	block_b.button_up.emit()
	await u.frames(2)
	u.check(not bool(player.call(&"is_blocking")), "touch: releasing block ends it")
	player.set(&"defence_enabled", false)
	await u.frames(3)
	u.check(
			not block_b.visible and (touch.call(&"button", &"jump") as Button).visible,
			"touch: classic shows jump, hides block"
	)
	player.set(&"defence_enabled", true)
	player.call(&"set_input_owner", &"script")
	await u.frames(30)


## Block outside the window: 20 % damage, attacker staggers and turns vulnerable (x1.5 for 2.2 s).
func _block_check(indicator: Control) -> void:
	await _settle()
	_place_player()
	intent.set(&"block", true)
	await u.frames(30)
	u.check(
			bool(player.call(&"is_blocking")) and not bool(player.call(&"in_parry_window")),
			"block held past the window is a plain block"
	)
	u.check(indicator.get("shown_state") == &"block", "indicator: block shield")
	await u.screenshot("indicator_block")
	var x := _spawn(XENO, "BlockBiter", _forward() * 1.4)
	var before := _pool()
	x.call(&"setup_swarm", player, false, Vector3.INF)
	await _await_state(x, &"windup")
	var windup_frame := Engine.get_physics_frames()
	var n := 0
	while _event_for(x).is_empty() and n < 90:
		await u.frames(1)
		n += 1
	var ev := _event_for(x)
	u.check(not ev.is_empty() and ev[0] == &"blocked", "outside window: attack is blocked")
	if not ev.is_empty():
		hit_frames = int(ev[2]) - windup_frame
	u.data["hit_frames"] = hit_frames
	var bite: float = float(x.get("data").attack_damage)
	u.check(
			absf((before - _pool()) - bite * 0.2) < 0.01,
			"block takes 20 %% damage (%.2f of %.1f)" % [before - _pool(), bite]
	)
	u.check(x.get("state") == &"stagger", "blocked attacker staggers")
	u.check(bool(x.call(&"is_vulnerable")), "blocked attacker is vulnerable")
	u.check(
			_cue_for(x, &"blocked") and _cue_for(x, &"vulnerable_start"),
			"cues blocked + vulnerable_start"
	)
	intent.set(&"block", false)
	player.set(&"invulnerable", true)
	# Vulnerable: x1.5 damage from any hit.
	var hp: float = float(x.get("health"))
	_hit(x, 10.0)
	u.check(absf((hp - float(x.get("health"))) - 15.0) < 0.01, "vulnerable takes x1.5 damage")
	var start := Engine.get_physics_frames()
	n = 0
	while not _cue_for(x, &"vulnerable_end") and n < 200:
		await u.frames(1)
		n += 1
	var seconds := float(Engine.get_physics_frames() - start) / 60.0
	u.data["vulnerable_seconds"] = seconds
	u.check(
			_cue_for(x, &"vulnerable_end") and seconds > 2.0 and seconds < 2.4,
			"vulnerability ends after ~2.2 s (%.2f)" % seconds
	)
	hp = float(x.get("health"))
	_hit(x, 10.0)
	u.check(absf((hp - float(x.get("health"))) - 10.0) < 0.01, "after vulnerability damage is x1.0")
	_drop(x)
	player.set(&"invulnerable", false)
	await u.frames(4)


func _hit(e: Node3D, damage: float) -> void:
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.attacker = player
	info.target = e
	info.position = e.call(&"aim_point")
	info.direction = Vector3(0, 0, -1)
	info.damage = damage
	info.weapon_id = &"bolter"
	info.distance = 2.0
	load("res://game/core/combat_rules.gd").call(&"resolve", info, false, false)


## Parry inside the window on a normal bite: xeno dies (weapon parry, melee), +15 armour,
## enemies within 3 m are shoved and stagger, one at 4.5 m is not.
func _parry_check() -> void:
	await _settle()
	_place_player()
	await u.frames(20)
	var near := _spawn(DRILL_XENO, "ParryNear", Vector3(2.4, 0, 0.6))
	var far := _spawn(DRILL_XENO, "ParryFar", Vector3(-4.5, 0, 0.4))
	var x := _spawn(XENO, "ParryBiter", _forward() * 1.4)
	_look_down()
	await u.frames(2)
	var near_pos: Vector3 = near.global_position
	var far_pos: Vector3 = far.global_position
	x.call(&"setup_swarm", player, false, Vector3.INF)
	await _await_state(x, &"windup")
	await u.frames(maxi(0, hit_frames - 12))
	var armor_before: float = float(player.get("armor"))
	var mission_before := _mission_armor()
	var pool_before := _pool()
	intent.set(&"block", true)
	var n := 0
	while _event_for(x).is_empty() and n < 40:
		await u.frames(1)
		n += 1
	await u.screenshot("parry_moment")
	var ev := _event_for(x)
	u.check(not ev.is_empty() and ev[0] == &"parried", "inside window: normal bite is parried")
	var k := _kill_for(x)
	u.check(
			not k.is_empty() and k[1] == &"parry" and bool(k[2]),
			"parried xeno dies (weapon parry, melee)"
	)
	var armor_gain := (
			float(player.get("armor"))
			- armor_before
			- (_mission_armor() - mission_before)
	)
	u.data["parry_armor_gain"] = armor_gain
	u.data["parry_mission_melee_armor"] = _mission_armor() - mission_before
	u.check(absf(armor_gain - 15.0) < 0.01, "parry grants 15 armour (%.2f)" % armor_gain)
	u.check(_pool() >= pool_before, "parry takes no damage")
	u.check(_cue_for(x, &"parried"), "cue parried")
	await u.frames(3)
	u.check(
			near.global_position.distance_to(home) > near_pos.distance_to(home) + 0.1,
			"enemy within 3 m is shoved away"
	)
	u.check(near.get("state") == &"stagger", "shoved enemy staggers")
	u.check(
			far.global_position.distance_to(far_pos) < 0.05 and far.get("state") != &"stagger",
			"enemy at 4.5 m is untouched"
	)
	intent.set(&"block", false)
	await u.frames(40)
	u.check(near.get("state") != &"stagger", "shove stagger ends after ~0.5 s")
	_drop(near)
	_drop(far)
	await u.frames(4)


## Blue telegraph (charged pounce): blue glow, 0.55 s windup, parried inside the window.
func _parry_blue_check() -> void:
	await _settle()
	_place_player()
	await u.frames(20)
	var x := _spawn(XENO, "ChargeBiter", _forward() * 1.4, true)
	x.call(&"setup_swarm", player, false, Vector3.INF)
	await _await_state(x, &"windup")
	var windup_frame := Engine.get_physics_frames()
	await u.frames(1)
	u.check(_cue_for(x, &"telegraph_parry"), "charged pounce broadcasts telegraph_parry")
	u.check(x.call(&"telegraph_kind") == &"parry", "telegraph kind parry")
	var glow: Node = x.get_node_or_null("TelegraphGlow")
	var state: Dictionary = glow.call(&"glow_state") if glow != null else {}
	var color: Color = state.get("color", Color.BLACK)
	u.check(
			bool(state.get("light", false)) and color.b > 0.8 and color.r < 0.5,
			"blue glow light on the charger"
	)
	_look_down()
	await u.frames(14)
	await u.screenshot("telegraph_blue")
	var blue_frames := hit_frames + 12
	await u.frames(maxi(0, blue_frames - 12 - 15))
	u.check(x.get("state") == &"windup", "charged windup is longer than the normal bite")
	intent.set(&"block", true)
	var n := 0
	while _event_for(x).is_empty() and n < 40:
		await u.frames(1)
		n += 1
	var ev := _event_for(x)
	u.data["blue_hit_frames"] = (int(ev[2]) - windup_frame) if not ev.is_empty() else -1
	u.check(not ev.is_empty() and ev[0] == &"parried", "blue attack parried inside the window")
	u.check(not bool(x.call(&"is_alive")), "parried charger dies")
	u.check(_cue_for(x, &"telegraph_end"), "telegraph_end after the attack")
	intent.set(&"block", false)
	await u.frames(20)


## Red telegraph: block (even inside the parry window) does nothing: full damage and a shove.
func _unblockable_check() -> void:
	await _settle()
	_place_player()
	await u.frames(20)
	var x := _spawn(XENO, "RedBiter", _forward() * 1.4)
	x.call(&"setup_swarm", player, false, Vector3.INF)
	await _await_state(x, &"windup")
	x.call(&"telegraph", &"unblockable", 0.35)
	await u.frames(1)
	u.check(_cue_for(x, &"telegraph_unblockable"), "telegraph_unblockable broadcast")
	var glow: Node = x.get_node_or_null("TelegraphGlow")
	var color: Color = (
			(glow.call(&"glow_state") as Dictionary).get("color", Color.BLACK) if glow != null
			else Color.BLACK
	)
	u.check(color.r > 0.8 and color.b < 0.4, "red glow light")
	_look_down()
	await u.frames(4)
	await u.screenshot("telegraph_red")
	await u.frames(maxi(0, hit_frames - 17))
	var before := _pool()
	var pos: Vector3 = player.global_position
	intent.set(&"block", true)
	var n := 0
	while _event_for(x).is_empty() and n < 40:
		await u.frames(1)
		n += 1
	var ev := _event_for(x)
	u.check(
			not ev.is_empty() and ev[0] == &"hit",
			"red attack goes through the block / parry window"
	)
	u.check(
			absf((before - _pool()) - float(x.get("data").attack_damage)) < 0.01,
			"red attack deals full damage"
	)
	await u.frames(14)
	u.check(
			player.global_position.distance_to(pos) > 1.0,
			"red attack shoves the blocking marine back"
	)
	u.check(
			bool(x.call(&"is_alive")) and not bool(x.call(&"is_vulnerable")),
			"red attacker is not parried or vulnerable"
	)
	intent.set(&"block", false)
	_drop(x)
	await u.frames(10)


## Dodge travel and cooldown without an attack; the view never turns.
func _dodge_move_check(indicator: Control) -> void:
	await _settle()
	_place_player()
	await u.frames(10)
	var yaw: float = player.rotation.y
	var start: Vector3 = player.global_position
	intent.set(&"dodge", true)
	await u.frames(2)
	u.check(bool(player.call(&"is_dodging")), "dodge starts")
	await u.frames(24)
	var moved: Vector3 = player.global_position - start
	moved.y = 0.0
	u.data["dodge_back_distance"] = moved.length()
	u.check(
			moved.length() > 3.5 and moved.length() < 4.5,
			"dodge travels about 4 m (%.2f)" % moved.length()
	)
	u.check(moved.normalized().dot(Vector3(0, 0, 1)) > 0.95, "no input dodges straight back")
	u.check(
			is_equal_approx(player.rotation.y, yaw)
			and is_equal_approx(float(player.get("pitch")), 0.0),
			"dodge keeps the view direction"
	)
	u.check(float(indicator.get("shown_ring")) > 0.0, "indicator: dodge cooldown ring")
	await u.screenshot("indicator_dodge_cooldown")
	intent.set(&"dodge", true)
	await u.frames(2)
	u.check(not bool(player.call(&"is_dodging")), "dodge on cooldown is refused")
	await u.frames(40)
	intent.set(&"move", Vector2(1, 0))
	start = player.global_position
	intent.set(&"dodge", true)
	await u.frames(26)
	moved = player.global_position - start
	moved.y = 0.0
	u.check(
			bool(moved.length() > 3.0) and moved.normalized().dot(Vector3(1, 0, 0)) > 0.9,
			"dodge follows the move input (right)"
	)
	intent.set(&"move", Vector2.ZERO)
	await u.frames(40)


## Dodge against a bite: i-frames evade (0 damage); the last 0.15 s is a perfect dodge with slow
## motion that ends at time scale 1.0 and opens the attacker's finisher window.
func _dodge_attack_checks() -> void:
	for perfect in [false, true]:
		await _settle()
		_place_player()
		await u.frames(20)
		var x := _spawn(XENO, "DodgeBiter%d" % int(perfect), _forward() * 1.4)
		x.call(&"setup_swarm", player, false, Vector3.INF)
		await _await_state(x, &"windup")
		var lead := 6 if perfect else 11
		await u.frames(maxi(0, hit_frames - lead))
		var before := _pool()
		intent.set(&"dodge", true)
		var n := 0
		while _event_for(x).is_empty() and n < 40:
			await u.frames(1)
			n += 1
		var ev := _event_for(x)
		var wanted: StringName = &"perfect_dodge" if perfect else &"dodged"
		u.check(
				not ev.is_empty() and ev[0] == wanted,
				"dodge %d frames before the bite -> %s (got %s)"
				% [lead, wanted, ev[0] if not ev.is_empty() else "none"]
		)
		u.check(is_equal_approx(before, _pool()), "dodged bite deals 0 damage")
		u.check(_cue_for(x, wanted), "cue %s" % wanted)
		if perfect:
			u.check(is_equal_approx(Engine.time_scale, 0.4), "perfect dodge slows time to 0.4")
			u.check(
					bool(x.call(&"finisher_window_open")) and _cue_for(x, &"finisher_ready"),
					"perfect dodge opens finisher_ready"
			)
			await u.frames(30)
			u.check(is_equal_approx(Engine.time_scale, 1.0), "slow motion ends at time scale 1.0")
		_drop(x)
		await u.frames(40)


## Mashing Q cannot farm parry windows: only the first press opens one until 0.25 s idle.
func _mash_check(indicator: Control) -> void:
	await _settle()
	_place_player()
	await u.frames(30)
	var windows := 0
	var was := false
	var saw_parry_indicator := false
	for i in 12:
		intent.set(&"block", true)
		await u.frames(2)
		var now := bool(player.call(&"in_parry_window"))
		if now and not was:
			windows += 1
		if now and indicator.get("shown_state") == &"parry" and not saw_parry_indicator:
			saw_parry_indicator = true
			await u.screenshot("indicator_parry_window")
		was = now
		intent.set(&"block", false)
		await u.frames(2)
		was = false
	u.data["mash_windows"] = windows
	u.check(windows == 1, "mashing Q opens a single parry window (%d)" % windows)
	u.check(saw_parry_indicator, "indicator: parry window flash")
	await u.frames(20)
	intent.set(&"block", true)
	await u.frames(2)
	u.check(
			bool(player.call(&"in_parry_window")),
			"after 0.25 s idle a press opens the window again"
	)
	intent.set(&"block", false)
	await u.frames(4)


## Glory kill (§17.1): low-health xeno shows the marker; F plays 0.8 s invulnerable and locked,
## camera lunges, +25 armour, a 3.5 m bystander is shoved, control and camera return.
func _glory_check() -> void:
	await _settle()
	_place_player()
	await u.frames(20)
	var x := _spawn(DRILL_XENO, "GloryTarget", _forward() * 2.0)
	var by := _spawn(DRILL_XENO, "GloryBystander", Vector3(3.3, 0, -1.0))
	await u.frames(2)
	u.check(not bool(x.call(&"is_executable")), "healthy idle xeno is not executable")
	u.check(String(x.call(&"finisher_kind")) == "glory", "xeno finisher kind is glory")
	_hit(x, 36.0)
	await u.frames(30)
	u.check(bool(x.call(&"is_executable")), "xeno at <= 30 % health is executable")
	u.check(_cue_for(x, &"finisher_ready"), "finisher_ready cue for the glory target")
	var glow: Node = x.get_node_or_null("TelegraphGlow")
	u.check(
			glow != null and bool(glow.call(&"marker_visible")),
			"finisher marker visible over the head"
	)
	var by_pos: Vector3 = by.global_position
	var armor_before: float = float(player.get("armor"))
	var mission_before := _mission_armor()
	var frames: Array = []
	var on_exec := func(active: bool) -> void: frames.append([active, Engine.get_physics_frames()])
	player.connect(&"execution_changed", on_exec)
	var head: Node3D = player.get("head")
	var eye: float = float(player.get("eye_height"))
	intent.set(&"melee", true)
	await u.frames(2)
	u.check(
			bool(player.get("locked")) and bool(player.get("invulnerable")),
			"glory: locked and invulnerable"
	)
	u.check(player.get("execution_kind") == &"glory", "glory: first-person kind")
	var dummy := _spawn(DRILL_XENO, "GloryProbe", Vector3(0, 0, 3.0))
	var pool := _pool()
	u.check(
			String(player.call(&"resolve_enemy_attack", dummy, 20.0, &"normal", &"xeno"))
			== "immune"
			and is_equal_approx(pool, _pool()),
			"glory: attacks during the finisher deal nothing"
	)
	_drop(dummy)
	await u.frames(20)
	u.check(
			head.position.z < -0.3,
			"glory: camera lunges toward the target (%.2f)" % head.position.z
	)
	await u.screenshot("glory_mid")
	var n := 0
	while bool(player.get("locked")) and n < 120:
		await u.frames(1)
		n += 1
	player.disconnect(&"execution_changed", on_exec)
	var span := int(frames[1][1]) - int(frames[0][1]) if frames.size() >= 2 else -1
	u.data["glory_frames"] = span
	u.check(span >= 46 and span <= 50, "glory lasts 0.8 s (%d frames)" % span)
	u.check(
			not bool(player.get("locked")) and not bool(player.get("invulnerable")),
			"glory: control returns (locked false)"
	)
	u.check(
			head.position.is_equal_approx(Vector3(0, eye, 0)) and absf(head.rotation.x) < 0.001,
			"glory: camera returns to the eye"
	)
	u.check(
			root.get_viewport().get_camera_3d() == player.get("camera"),
			"glory: player camera is current"
	)
	var k := _kill_for(x)
	u.check(not k.is_empty() and int(k[3]) == 4, "glory kills the xeno at execution tier")
	var gain := float(player.get("armor")) - armor_before - (_mission_armor() - mission_before)
	u.data["glory_armor_gain"] = gain
	u.check(absf(gain - 25.0) < 0.01, "glory grants 25 armour (%.2f)" % gain)
	await u.frames(12)
	u.check(
			by.global_position.distance_to(home) > by_pos.distance_to(home) + 0.1,
			"glory shoves a xeno within 4 m"
	)
	_drop(by)
	await u.frames(30)


## Cinematic targets go to the FinisherStage contract (fake stage here) and settle on finished;
## without a stage scene they fall back to the glory kill.
func _cinematic_check() -> void:
	await _settle()
	_place_player()
	await u.frames(20)
	var stage_src := GDScript.new()
	(
			stage_src.source_code
	) = (
			"extends Node\nsignal finished()\nvar active: bool = false\nvar played_with: Array = []\nfunc play(p: Node, t: Node3D) -> void:\n\tactive = true\n\tplayed_with = [p, t]\n\tget_tree().create_timer(0.5, false).timeout.connect(_done)\nfunc _done() -> void:\n\tactive = false\n\tfinished.emit()\n"
	)
	stage_src.reload()
	var stage_node := Node.new()
	stage_node.set_script(stage_src)
	var packed := PackedScene.new()
	packed.pack(stage_node)
	stage_node.free()
	var elite_src := GDScript.new()
	(
			elite_src.source_code
	) = (
			'extends "res://game/v2/training/training_xeno.gd"\nfunc finisher_kind() -> StringName:\n\treturn &"cinematic"\n'
	)
	elite_src.reload()
	var x: Node3D = (load(DRILL_XENO) as PackedScene).instantiate()
	var keep := {}
	for prop in ["data", "ragdoll_scene", "ammo_drop_chance"]:
		keep[prop] = x.get(prop)
	x.set_script(elite_src)
	for prop in keep:
		x.set(prop, keep[prop])
	x.set(&"stationary", true)
	x.name = "FakeElite"
	enemies.add_child(x)
	x.global_position = home + _forward() * 2.0
	_hit(x, 40.0)
	await u.frames(30)
	player.set(&"finisher_stage_scene", packed)
	player.set(&"armor", 10.0)
	intent.set(&"melee", true)
	await u.frames(3)
	u.check(
			player.get("execution_kind") == &"cinematic" and bool(player.get("locked")),
			"cinematic target dispatches to the FinisherStage"
	)
	var stage: Node = player.get("_execution_stage")
	u.check(
			stage != null
			and bool(stage.get("active"))
			and (stage.get("played_with") as Array).size() == 2
			and (stage.get("played_with") as Array)[1] == x,
			"stage.play(player, target) called"
	)
	u.check(bool(x.call(&"is_alive")), "stage does not deal damage itself")
	var n := 0
	while bool(player.get("locked")) and n < 120:
		await u.frames(1)
		n += 1
	u.check(
			not bool(player.get("locked")) and not bool(x.call(&"is_alive")),
			"finished: target killed, control returned"
	)
	u.check(
			is_equal_approx(float(player.get("armor")), float(player.get("max_armor"))),
			"cinematic finisher refills armour"
	)
	await u.frames(4)
	u.check(stage == null or not is_instance_valid(stage), "stage freed after finished")
	player.set(&"finisher_stage_scene", null)
	if not ResourceLoader.exists("res://game/v2/finisher/FinisherStage.tscn"):
		var y: Node3D = (load(DRILL_XENO) as PackedScene).instantiate()
		var keep2 := {}
		for prop in ["data", "ragdoll_scene", "ammo_drop_chance"]:
			keep2[prop] = y.get(prop)
		y.set_script(elite_src)
		for prop in keep2:
			y.set(prop, keep2[prop])
		y.set(&"stationary", true)
		y.name = "FakeElite2"
		enemies.add_child(y)
		y.global_position = home + _forward() * 2.0
		_hit(y, 40.0)
		await u.frames(30)
		intent.set(&"melee", true)
		await u.frames(3)
		u.check(
				player.get("execution_kind") == &"glory",
				"no FinisherStage scene: cinematic falls back to the glory kill"
		)
		await u.frames(60)


func _charge_ratio_check() -> void:
	var script: Script = load("res://game/v2/enemies/xeno.gd")
	var count := 0
	for i in 200:
		if bool(script.call(&"rolls_charger", "Xeno_%d" % i, 0.15)):
			count += 1
	u.data["chargers_of_200"] = count
	u.check(
			count >= 15 and count <= 45,
			"about 15 %% of xenos use the charged pounce (%d / 200)" % count
	)
