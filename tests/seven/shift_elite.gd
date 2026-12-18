extends "res://tests/induction/field_phone.gd"
## Keep the target moving while a held touch crosses a pair of explosions.
## After the last contact aim away to see the whole recoil and recovery.

const ELITE: String = "res://game/induction/creatures/FieldElite.tscn"
const BASE: String = "res://game/v2/enemies/XenoBrute.tscn"
var foe: CharacterBody3D
var events: Node
var rig: Node
var hits: int
var blasts: int
var first_stagger: float
var last_health: float
var _shot_ticks: Array[int] = []
var _hit_ticks: Array[int] = []
var _plate_ticks: Array[int] = []
var _regions: Array[StringName] = []


func _run() -> void:
	await _enter_phone()
	mission.set_physics_process(false)
	mission.set_process(false)
	for actor: Node in get_nodes_in_group(&"enemy"):
		actor.queue_free()
	game.settings.can_save = false
	game.settings.set_value(&"vibration", false)
	player.invulnerable = true
	await u.frames(5)
	events = root.get_node("CombatEvents")
	events.weapon_fired.connect(_record_shot)
	events.hit_landed.connect(_register)
	level.get_node("FieldSound/Handwork").plate_hit.connect(_record_plate)
	events.explosion.connect(func(_at: Vector3, _r: float) -> void: blasts += 1)
	await _burst(false)
	await _burst(true)
	await _other_actions()
	game.open_main_menu()
	await u.frames(4)
	u.finish("SHIFT_ELITE_RESULT")


func _spawn_target(distance: float, scene: String = ELITE) -> void:
	if is_instance_valid(foe):
		foe.queue_free()
		await u.frames(4)
	_face(player.eye_position() + Vector3.FORWARD)
	foe = load(scene).instantiate()
	level.add_child(foe)
	foe.global_position = player.global_position + Vector3.FORWARD * distance
	foe.look_at(player.global_position)
	foe.target = player
	foe._set_state(&"chase")
	foe._circle_left = 3.0
	rig = foe.get_node_or_null("Model/Model/Armature/Skeleton3D/FieldMotion")
	await u.frames(4)
	player.weapons._rng.seed = 54
	hits = 0
	_shots = 0
	blasts = 0
	first_stagger = 0.0
	_shot_ticks.clear()
	_hit_ticks.clear()
	_plate_ticks.clear()
	_regions.clear()


func _record_shot(_id: StringName, _at: Transform3D) -> void:
	_shots += 1
	_shot_ticks.append(Engine.get_physics_frames())


func _record_plate(info: RefCounted, _pitch: float) -> void:
	if info.target == foe and info.attacker == player:
		_plate_ticks.append(Engine.get_physics_frames())


func _register(info: RefCounted) -> void:
	if info.target != foe or info.attacker != player:
		return
	hits += 1
	_hit_ticks.append(Engine.get_physics_frames())
	_regions.append(info.region)
	if hits == 1:
		first_stagger = foe._stagger_override
	last_health = foe.health


func _burst(low: bool) -> void:
	await _spawn_target(5.0)
	if low:
		foe.health = foe.data.max_health * foe.low_health_fraction + 20.0
	var start: Vector3 = foe.global_position
	var chest: Area3D = foe.get_node(^"TorsoHitbox")
	var expected_hits: int = 2 if low else 3
	var primary: Vector2 = _point(&"fire")
	var clip: AnimationPlayer = foe._anim
	var rewinds: int = 0
	var previous: float = 0.0
	var freeze: int = 0
	var peak: float = 0.0
	var rebound: bool = false
	var saw_stagger: bool = false
	var steady: bool = true
	var held: bool = true
	var impact: bool = false
	var sent: bool = false
	var early: float = -1.0
	var after_hit: float = -1.0
	_tap(1, primary, true)
	# Physics ticks keep the same shot spacing at 30 and 60 rendered frames per second.
	for step: int in 48:
		if _shots < expected_hits:
			_face(chest.global_position)
		else:
			_face(player.eye_position() + Vector3(-4.5, 0, -4.0))
		if _shots == expected_hits and not sent:
			sent = true
			events.explosion.emit(player.eye_position() + Vector3(-1, 0, -3), 5.5)
			events.explosion.emit(player.eye_position() + Vector3(-1.8, 0, -2.5), 5.5)
		if held and _shots == expected_hits + 1:
			_tap(1, primary, false)
			held = false
		await physics_frame
		if hits == 1 and after_hit < 0.0:
			after_hit = foe._stagger_override
		if step == 25:
			early = foe.global_position.distance_to(start)
		if foe.state == &"stagger":
			saw_stagger = true
			if clip.current_animation_position + 0.003 < previous:
				rewinds += 1
			previous = clip.current_animation_position
		if foe._freeze_left > 0.0:
			freeze += 1
			steady = steady and clip.speed_scale == 0.0 and rig._hit_age == 0.0
		peak = maxf(peak, rig.impact_weight())
		impact = impact or rig.reaction_state() in [&"flinch", &"rattle"]
		rebound = rebound or rig.reaction_state() == &"rebound"
	u.data["threshold" if low else "steady"] = {
		"shots": _shots,
		"hits": hits,
		"shot_ticks": _shot_ticks.duplicate(),
		"hit_ticks": _hit_ticks.duplicate(),
		"plate_ticks": _plate_ticks.duplicate(),
		"regions": _regions.duplicate(),
		"blasts": blasts,
		"frozen_ticks": freeze,
		"peak": peak,
		"travel": early,
		"rewinds": rewinds,
		"health": foe.health,
		"stagger": after_hit,
		"phase": clip.current_animation_position,
	}
	u.check(
			_shots == expected_hits + 1
			and hits == expected_hits
			and blasts == 2
			and foe.health == last_health,
			"expected hits, simultaneous double blast and one miss"
	)
	u.check(
			_regions.count(&"torso") == expected_hits
			and _hit_ticks == _shot_ticks.slice(0, expected_hits)
			and _plate_ticks == _hit_ticks,
			"each moving chest hit rings on its shot tick and the final miss adds no plate hit"
	)
	u.check(
			freeze >= expected_hits and steady and peak > 0.25 and impact and rebound,
			"contact holds pose, then limb deflection and return"
	)
	u.check(
			foe._freeze_left <= 0.0 and rig.impact_weight() == 0.0 and rig.reaction_state() == &"",
			"miss allows recovery"
	)
	if low:
		u.check(
				first_stagger == 1.0
				and after_hit == 1.0
				and foe.state == &"stagger"
				and foe.is_executable(),
				"threshold grants intact one-second stagger"
		)
		u.check(rewinds == 0 and previous > 0.35, "follow-up freeze resumes the stagger clip")
		await u.frames(34)
		u.check(
				foe.state == &"chase" and foe.is_executable(),
				"movement returns before the finisher window closes"
		)
	else:
		u.check(
				not saw_stagger and early > 0.08 and foe.state == &"chase",
				"moving armour absorbs a burst"
		)


func _other_actions() -> void:
	await _spawn_target(1.3)
	_face(foe.aim_point())
	var saw: Resource = player.weapons.cycle_target(-1)
	u.check(
			saw.id == &"chainsword" and player.weapons._resolve_swing(saw) == 1,
			"one melee contact"
	)
	u.check(
			foe.state == &"stagger" and foe._stagger_override == foe.melee_stagger,
			"melee staggers armour"
	)
	await _spawn_target(1.3)
	_face(foe.aim_point())
	player.weapons._resolve_kick()
	u.check(foe.state == &"stagger" and foe.has_meta(&"kicked"), "kick staggers armour")
	await _spawn_target(5.0, BASE)
	_face(foe.aim_point() - Vector3.UP * 0.4)
	_press(&"fire")
	await u.frames(4)
	u.check(
			hits == 1 and foe.state == &"stagger" and foe._stagger_override == foe.melee_stagger,
			"campaign brute keeps original response"
	)
