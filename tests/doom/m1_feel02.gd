extends SceneTree
## FEEL-02: per-weapon hit feel through the real game path. Checks the axe contact direction and
## short recovery, Glock crispness, AK burst cap, MP-133 single blast, the overclock-kill time fix,
## camera-strength-0 fallback, repeat/burst deduplication and layer cleanup.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_feel02.gd --label FEEL-02 --headless

const Util = preload("res://tests/doom/check_util.gd")

var u: Object
var game: Node
var level: Node3D
var player: CharacterBody3D
var weapons: Node
var camera: Camera3D
var feedback: Node
var intent: Object
var bus: Node
var punch: Node
var gore: Node

var hits: Array = []
var feels: Array = []


class Probe extends StaticBody3D:
	var health: float = 10000.0
	var freeze_seconds: float = 0.0

	func _ready() -> void:
		collision_layer = 8
		collision_mask = 0
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.7, 1.3, 0.5)
		shape.shape = box
		shape.position = Vector3(0, 1.0, 0)
		add_child(shape)
		add_to_group(&"enemy")

	func aim_point() -> Vector3:
		return global_position + Vector3.UP * 1.2

	func is_hittable() -> bool:
		return health > 0.0

	func is_alive() -> bool:
		return health > 0.0

	func is_executable() -> bool:
		return false

	func hit_freeze(seconds: float) -> void:
		freeze_seconds = maxf(freeze_seconds, seconds)

	func receive_hit(info: Object) -> void:
		health -= float(info.get("damage"))
		if health <= 0.0:
			info.set("killed", true)

	func apply_knockback(_impulse: Vector3) -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	bus = root.get_node("CombatEvents")
	await u.enter_main(true, &"root")
	game = u.game_root()
	player = game.get("player") as CharacterBody3D
	level = game.get("level") as Node3D
	weapons = player.get_node("Weapons")
	camera = player.get_node("Head/Camera") as Camera3D
	feedback = game.get_node("FeedbackDirector")
	intent = player.get("intent")
	punch = game.find_child("ShotPunch", true, false)
	gore = game.find_child("Gore", true, false)
	player.call(&"set_input_owner", &"script")
	# Connected after the game's own handlers so each record already contains this hit's feel.
	bus.hit_landed.connect(func(info: Object) -> void:
		hits.append(String(info.get("weapon_id")))
		feels.append((feedback.get(&"last_hit_feel") as Dictionary).duplicate()))
	weapons.call(&"give_weapon", &"ak74n")
	weapons.call(&"give_weapon", &"mp133")
	for enemy in level.call(&"members", &"enemy"):
		var e := enemy as Node3D
		e.global_position = Vector3(90, 0, 90)
		e.set("target", null)
	await u.frames(4)

	await _test_per_weapon_hits()
	await _test_axe_contact()
	await _test_auto_cap()
	await _test_overclock_kill_time()
	await _test_shotgun_single_blast()
	await _test_strength_zero()
	await _test_repeat_and_cleanup()
	await _test_chapter_reset()
	u.finish("M1_FEEL02_RESULT")


# ---------------------------------------------------------------- per-weapon T1 identity

func _test_per_weapon_hits() -> void:
	var probe := _spawn_probe(3.0)
	await u.frames(3)
	var glock: Dictionary = await _shot_feel(&"glock17", probe, 20)
	var ak: Dictionary = await _shot_feel(&"ak74n", probe, 20)
	var mp: Dictionary = await _shot_feel(&"mp133", probe, 70)
	u.data["t1"] = {"glock": glock, "ak": ak, "mp": mp}
	u.check(int(glock.get("tier", 0)) == 1 and String(glock.get("weapon", "")) == "glock17",
			"a Glock body hit is tier 1 with its own profile")
	u.check(float(glock.get("freeze", 0.0)) > 0.02 and float(glock.get("freeze", 0.0)) < 0.03,
			"the Glock freezes its target briefly and crisply")
	u.check(float(glock.get("kick", 0.0)) > 0.3 and float(glock.get("kick", 0.0)) < 0.6,
			"the Glock adds a small crisp camera kick on tier 1")
	u.check(float(ak.get("kick", 1.0)) < float(glock.get("kick", 0.0)) * 0.6,
			"the AK's single hit kicks much less than the Glock")
	u.check(float(mp.get("kick", 0.0)) > float(glock.get("kick", 0.0)) * 1.6,
			"the MP-133 hit is a bigger single burst than the Glock")
	u.check(glock.get("burst") == true and ak.get("burst") == true and mp.get("burst") == true,
			"first hits from all three guns open a burst")
	u.check(is_equal_approx(Engine.time_scale, 1.0),
			"no per-shot global freeze on any tier-1 gun hit")
	probe.queue_free()
	await u.frames(3)


func _shot_feel(id: StringName, probe: Probe, cooldown: int) -> Dictionary:
	await _select(id)
	hits.clear()
	feels.clear()
	_aim_at(probe.call(&"aim_point"))
	intent.set(&"fire_pressed", true)
	await u.frames(2)
	intent.set(&"fire_pressed", false)
	await u.frames(cooldown)
	var first: Dictionary = feels[0] if not feels.is_empty() else {}
	return first


# ---------------------------------------------------------------- axe contact + recovery

func _test_axe_contact() -> void:
	await _reset_pose()
	await _select(&"glock17")
	var probe := _spawn_probe(1.6)
	await u.frames(3)
	_aim_at(probe.call(&"aim_point"))
	hits.clear()
	feels.clear()
	intent.set(&"melee", true)
	await u.frames(2)
	intent.set(&"melee", false)
	var waited := 0
	while hits.is_empty() and waited < 30:
		await u.frames(1)
		waited += 1
	var axe: Dictionary = feels[0] if not feels.is_empty() else {}
	var roll_now: float = absf(float(camera.call(&"roll_degrees")))
	u.data["axe"] = {"feel": axe, "roll_at_hit": roll_now, "freeze_target": probe.freeze_seconds}
	u.check(not hits.is_empty() and String(axe.get("weapon", "")) == "axe" and int(axe.get("tier", 0)) == 2,
			"the axe lands a tier-2 melee hit through the real swing")
	u.check(float(axe.get("roll", 0.0)) >= 1.0 and roll_now > 0.05,
			"an axe contact adds a directional camera roll")
	u.check(float(axe.get("freeze", 1.0)) < 0.06 and probe.freeze_seconds > 0.0,
			"the axe freezes its target briefly (short recovery) and still holds contact")
	u.check(float(axe.get("kick", 0.0)) > 1.0, "the axe contact kick is stronger than a gun hit")
	waited = 0
	while absf(float(camera.call(&"roll_degrees"))) > 0.08 and waited < 40:
		await u.frames(1)
		waited += 1
	u.check(absf(float(camera.call(&"roll_degrees"))) < 0.08,
			"the axe contact roll recovers on its fast spring")
	while bool(weapons.get("swinging")) and waited < 60:
		await u.frames(1)
		waited += 1
	probe.queue_free()
	await u.frames(3)


# ---------------------------------------------------------------- automatic fire cap

func _test_auto_cap() -> void:
	await _reset_pose()
	await _select(&"ak74n")
	var probe := _spawn_probe(4.0)
	probe.health = 100000.0
	await u.frames(3)
	_aim_at(probe.call(&"aim_point"))
	hits.clear()
	intent.set(&"fire", true)
	var max_kick := 0.0
	var frozen := false
	for i in 90:
		await physics_frame
		var kick: Vector2 = feedback.get(&"_kick") as Vector2
		max_kick = maxf(max_kick, kick.length())
		if Engine.time_scale < 0.999:
			frozen = true
	intent.set(&"fire", false)
	var cap_rad: float = deg_to_rad(0.8)
	var star_pool: int = -1
	if gore != null:
		var stars: Node = gore.find_child("Stars", true, false)
		star_pool = stars.get_child_count() if stars != null else -1
	# A pre-loaded kick plus one more real hit must clamp to the profile cap.
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set("weapon_id", &"ak74n")
	info.set("tier", 1)
	var forward: Vector3 = player.call(&"forward_dir")
	info.set("position", player.global_position + forward * 4.0)
	info.set("direction", forward)
	feedback.set(&"_kick", Vector2(deg_to_rad(1.2), 0.0))
	bus.hit_landed.emit(info)
	var capped: Vector2 = feedback.get(&"_kick") as Vector2
	u.data["auto"] = {"hits": hits.size(), "max_kick_deg": rad_to_deg(max_kick),
			"frozen": frozen, "capped_deg": rad_to_deg(capped.length()), "star_pool": star_pool}
	u.check(hits.size() >= 5, "holding the AK produced a real automatic burst")
	u.check(max_kick <= cap_rad + 0.02, "the AK camera kick stays under its 0.8 degree cap")
	u.check(capped.length() <= cap_rad + 0.01 and capped.length() > deg_to_rad(0.5),
			"an accumulated AK kick clamps to the profile cap on the next hit")
	u.check(not frozen, "automatic fire never freezes global time")
	u.check((feedback.get(&"last_time_effect") as Dictionary).is_empty(),
			"automatic hits do not leave a time effect behind")
	u.check(star_pool == -1 or star_pool == _star_pool_size(),
			"automatic hits reuse the fixed starburst pool instead of adding nodes")
	probe.queue_free()
	await u.frames(6)


# ---------------------------------------------------------------- overclock kill time

func _test_overclock_kill_time() -> void:
	await _reset_pose()
	await _select(&"ak74n")
	var probe := _spawn_probe(2.0)
	probe.health = 1.0
	await u.frames(3)
	_aim_at(probe.call(&"aim_point"))
	player.set("overclock", float((player.get("balance") as Object).get("overclock_max")))
	var started: bool = bool(player.call(&"start_overclock"))
	var min_scale := 1.0
	for i in 30:
		await process_frame
		min_scale = minf(min_scale, Engine.time_scale)
	var waited := 0
	while Engine.time_scale < 1.0 and waited < 120:
		await process_frame
		waited += 1
	feedback.call(&"reset")
	await _select(&"ak74n")
	_aim_at(probe.call(&"aim_point"))
	hits.clear()
	feels.clear()
	intent.set(&"fire_pressed", true)
	await u.frames(2)
	intent.set(&"fire_pressed", false)
	await u.frames(4)
	var kill: Dictionary = feels[0] if not feels.is_empty() else {}
	var effect: Dictionary = feedback.get(&"last_time_effect")
	u.data["overclock"] = {"start_min_scale": min_scale, "kill": kill, "effect": effect,
			"scale_after_kill": Engine.time_scale}
	u.check(started and min_scale <= 0.06, "the overclock start keeps its one-time 300 ms freeze")
	u.check(not hits.is_empty() and int(kill.get("tier", 0)) == 5,
			"the shot kills during overclock at tier 5")
	u.check(is_equal_approx(Engine.time_scale, 1.0),
			"an overclock kill never freezes global time")
	u.check(String(effect.get("kind", "")) != "hitstop",
			"an overclock kill does not report a hit-stop")
	u.check(float(kill.get("freeze", 0.0)) >= 0.04,
			"the overclock kill still freezes its target briefly")
	probe.queue_free()
	await u.frames(3)


# ---------------------------------------------------------------- shotgun single blast

func _test_shotgun_single_blast() -> void:
	await _reset_pose()
	await _select(&"mp133")
	var a := _spawn_probe(2.4)
	var b := _spawn_probe(2.4)
	b.global_position += Vector3(0.12, 0.0, 0.0)
	await u.frames(3)
	_aim_at(a.call(&"aim_point"))
	hits.clear()
	feels.clear()
	intent.set(&"fire_pressed", true)
	await u.frames(2)
	intent.set(&"fire_pressed", false)
	await u.frames(6)
	var bursts := 0
	for feel in feels:
		if bool((feel as Dictionary).get("burst", false)):
			bursts += 1
	u.data["shotgun"] = {"infos": feels.size(), "bursts": bursts, "scale": Engine.time_scale}
	u.check(feels.size() >= 1, "the shotgun blast resolved at least one real hit")
	u.check(bursts == 1, "one shotgun blast starts exactly one shared feedback burst")
	u.check(is_equal_approx(Engine.time_scale, 1.0), "a non-killing shotgun hit keeps global time")
	a.queue_free()
	b.queue_free()
	await u.frames(4)


# ---------------------------------------------------------------- strength 0 fallback

func _test_strength_zero() -> void:
	await _reset_pose()
	await _select(&"glock17")
	var probe := _spawn_probe(3.0)
	await u.frames(3)
	feedback.set(&"camera_strength", 0.0)
	var kicks_before: Vector2 = camera.get(&"feedback_kick") as Vector2
	hits.clear()
	feels.clear()
	_aim_at(probe.call(&"aim_point"))
	intent.set(&"fire_pressed", true)
	await u.frames(2)
	intent.set(&"fire_pressed", false)
	var stars := _visible_stars()
	var after: Vector2 = camera.get(&"feedback_kick") as Vector2
	var punch_rect: ColorRect = punch.get("_rect") as ColorRect if punch != null else null
	u.data["strength_zero"] = {"hits": hits.size(), "stars": stars,
			"kick_before": kicks_before.length(), "kick_after": after.length(),
			"punch_visible": punch_rect != null and punch_rect.visible}
	u.check(not hits.is_empty(), "a hit still resolves with camera strength 0")
	u.check(probe.freeze_seconds > 0.0, "target hit freeze is kept at camera strength 0")
	u.check(stars >= 1, "the hit starburst still plays at camera strength 0")
	u.check(after.length() <= kicks_before.length() + 0.0001,
			"camera strength 0 suppresses the extra camera kick")
	feedback.set(&"camera_strength", 1.0)
	await u.frames(20)
	probe.queue_free()
	await u.frames(3)


# ---------------------------------------------------------------- repeat + cleanup

func _test_repeat_and_cleanup() -> void:
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set("weapon_id", &"mp133")
	info.set("tier", 1)
	bus.hit_landed.emit(info)
	var first: Dictionary = (feedback.get(&"last_hit_feel") as Dictionary).duplicate()
	bus.hit_landed.emit(info)
	var second: Dictionary = (feedback.get(&"last_hit_feel") as Dictionary).duplicate()
	u.check(first.get("burst") == true and second.get("burst") != true,
			"two hits inside the shotgun refractory window share one burst")
	await create_timer(0.15, true, false, true).timeout
	await u.frames(15)
	bus.hit_landed.emit(info)
	var third: Dictionary = (feedback.get(&"last_hit_feel") as Dictionary).duplicate()
	u.check(third.get("burst") == true, "a later hit opens a new burst")

	# Two tier-4 hits on one tick must not stack two global slow motions.
	feedback.call(&"reset")
	await u.frames(2)
	var forward: Vector3 = player.call(&"forward_dir")
	var t4: Object = load("res://game/core/hit_info.gd").new()
	t4.set("tier", 4)
	t4.set("position", player.global_position + forward * 4.0)
	t4.set("direction", forward)
	bus.hit_landed.emit(t4)
	bus.hit_landed.emit(t4)
	await u.frames(2)
	var applied: int = int(feedback.get(&"time_effects_applied"))
	u.data["time_cap"] = {"applied": applied, "scale": Engine.time_scale}
	u.check(applied == 1 and Engine.time_scale < 0.9,
			"two same-tick tier-4 hits apply one global slow motion")
	feedback.call(&"reset")
	await u.frames(2)

	var director: Node = game.get_node("EffectsDirector")
	var handlers_before: int = int(director.call(&"handler_count", &"hit_landed"))
	var extra: Node = (load("res://effects/screen/ShotPunch.tscn") as PackedScene).instantiate()
	director.add_child(extra)
	await u.frames(3)
	var handlers_during: int = int(director.call(&"handler_count", &"hit_landed"))
	extra.queue_free()
	await u.frames(3)
	var handlers_after: int = int(director.call(&"handler_count", &"hit_landed"))
	u.data["cleanup"] = {"before": handlers_before, "during": handlers_during, "after": handlers_after}
	u.check(handlers_during >= handlers_before + 1, "a temporary effect layer registers its handler")
	u.check(handlers_after == handlers_before, "freeing the layer unregisters its owner handlers")
	var shot_punches := 0
	for child in director.get_children():
		var script: Script = child.get_script() as Script
		if script != null and script.resource_path.ends_with("shot_punch.gd"):
			shot_punches += 1
	u.check(shot_punches == 1, "no full-screen layer accumulates after the cleanup check")
	feedback.call(&"reset")
	await u.frames(2)


# ---------------------------------------------------------------- chapter reset

func _test_chapter_reset() -> void:
	var menus: Node = game.get_node("MenuLayer/Menus")
	menus.call(&"choose_and_start", &"sudo", "c2_m1")
	await u.frames(45)
	u.data["chapter_reset"] = {"scale": Engine.time_scale,
			"last_hit": feedback.get(&"last_hit_feel"), "effect": feedback.get(&"last_time_effect")}
	u.check(is_equal_approx(Engine.time_scale, 1.0), "a chapter switch restores normal time")
	u.check((feedback.get(&"last_hit_feel") as Dictionary).is_empty(),
			"a chapter switch clears the last hit feel")
	u.check((feedback.get(&"last_time_effect") as Dictionary).is_empty(),
			"a chapter switch clears the last time effect")
	if punch != null:
		var rect: ColorRect = punch.get("_rect") as ColorRect
		u.check(rect != null and not rect.visible, "a chapter switch hides the screen punch layer")


# ---------------------------------------------------------------- helpers

func _spawn_probe(distance: float) -> Probe:
	var probe := Probe.new() as Probe
	root.add_child(probe)
	var forward := -player.global_basis.z
	forward.y = 0.0
	probe.global_position = player.global_position + forward.normalized() * distance
	return probe


func _select(id: StringName) -> void:
	for slot in 4:
		var data: Object = weapons.call(&"weapon_in_slot", slot + 1)
		if data != null and String(data.get("id")) == String(id):
			weapons.call(&"select_slot", slot + 1)
			break
	await u.frames(20)


func _reset_pose() -> void:
	player.set("velocity", Vector3.ZERO)
	intent.set(&"move", Vector2.ZERO)
	intent.set(&"fire_pressed", false)
	intent.set(&"fire", false)
	intent.set(&"melee", false)
	await u.frames(12)


func _aim_at(point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to := point - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set("pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch


func _visible_stars() -> int:
	if gore == null:
		return 0
	var container: Node = gore.find_child("Stars", true, false)
	if container == null:
		return 0
	var count := 0
	for star in container.get_children():
		if (star as Node3D).visible:
			count += 1
	return count


func _star_pool_size() -> int:
	if gore == null:
		return -1
	var container: Node = gore.find_child("Stars", true, false)
	return container.get_child_count() if container != null else -1
