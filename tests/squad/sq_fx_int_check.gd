extends SceneTree
## SQ-FX-INT check (rendered): wires the three squad effect scenes under SquadRoot/Effects, gives the
## shoulder camera an adjustable / switchable impact shake, connects the graphics tier to the effect
## modules, and confirms squad mode never plays the classic realistic gore.
##
## Part A (always): instantiates SquadRoot.tscn directly and asserts:
##   - SquadHitFx / SquadSkillFx / SquadWorldFx exist under Effects and are connected to the real
##     CombatEvents / SquadEvents buses (dispatch proven by a live emit);
##   - the shoulder camera shake follows enabled / scale / camera_feedback strength, and the
##     SquadHitFx `shake_requested` signal plus CombatEvents hits / explosions reach it;
##   - the FxQuality hook applies the tier from the shared GraphicsQuality node, forwards it to the
##     three modules (low halves every budget), and the ground ring + boss bar survive a low tier;
##   - no GoreFX (classic realistic gore) is instantiated in squad mode.
## Part C (rendered): enters the real map 1, fights with a HeroIntent pilot, and captures six shots
##   (hit, kill debris, skill, telegraph ring, node beacon, overclock) plus frame timing with ~30
##   enemies and a hit burst on screen.
##
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_fx_int_check.gd --label sq-fx-int --realtime
## Prints SQ_FX_INT_RESULT checks=N failures=M. Screenshots go to $CHECK_OUT.

const SQUAD_ROOT := "res://game/squad/SquadRoot.tscn"
const ENEMY_SCENE := "res://game/squad/enemies/Imp.tscn"
const STEP := 1.0 / 60.0
const TURN_RATE := 540.0
const FIGHT_RANGE := 40.0

var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}
var _shots: Array[String] = []
var _out: String = OS.get_environment("CHECK_OUT")
var _args: PackedStringArray = OS.get_cmdline_user_args()

var _squad: Node = null
var _camera: Node = null
var _hit: Node = null
var _skill: Node = null
var _world_fx: Node = null
var _bridge: Node = null
var _settings: Node = null
var _graphics: Node = null

var _pilot_on: bool = false
var _hero: CharacterBody3D = null
var _target: Node3D = null
var _retarget: float = 0.0
var _game_time: float = 0.0
var _watch: bool = false
var _last_us: int = 0
var _gaps: Array[float] = []
var _taken: Dictionary = {}
var _events: Node = null
var _combat: Node = null
## Throwaway enemy stand-ins handed to bus emits; freed on finish so nothing leaks.
var _fakes: Array[Node3D] = []


class FakeEnemy extends Node3D:
	var size_class: StringName = &"small"
	var aim_point: Vector3 = Vector3.ZERO


func _initialize() -> void:
	if _out.is_empty():
		_out = "res://docs/execution/SQ-FX-INT/shots"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		print("  FAIL: ", label)


func _frames(count: int) -> void:
	for i: int in count:
		await process_frame


func _rendered() -> bool:
	return DisplayServer.get_name() != "headless"


func _shot(shot_name: String) -> void:
	if not _rendered():
		return
	await RenderingServer.frame_post_draw
	var path: String = _out.path_join(shot_name + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	_shots.append(path)


func _take_once(shot_name: String) -> void:
	if _taken.has(shot_name):
		return
	_taken[shot_name] = true
	await _shot(shot_name)


func _process(_delta: float) -> bool:
	if _watch:
		var now: int = Time.get_ticks_usec()
		if _last_us > 0:
			_gaps.append(float(now - _last_us) / 1000.0)
		_last_us = now
	return false


func _bus(name: StringName) -> Node:
	return root.get_node_or_null(NodePath(name))


func _connected(bus: Node, sig: StringName, obj: Object) -> bool:
	if bus == null or not bus.has_signal(sig):
		return false
	for conn: Dictionary in bus.get_signal_connection_list(sig):
		var callable: Callable = conn["callable"]
		if callable.get_object() == obj:
			return true
	return false


func _run() -> void:
	await _part_a()
	if _rendered() and not "no-game" in _args:
		await _part_c()
	_finish()


# ------------------------------------------------------------------ Part A: wiring, shake, quality

func _part_a() -> void:
	var scene: PackedScene = load(SQUAD_ROOT) as PackedScene
	_squad = scene.instantiate() if scene != null else null
	_check(_squad != null, "SquadRoot.tscn loads")
	if _squad == null:
		return
	root.add_child(_squad)
	await _frames(3)
	_camera = _squad.get_node_or_null(^"Camera")
	_settings = _squad.get_node_or_null(^"GameSettings")
	_graphics = _squad.get_node_or_null(^"GraphicsQuality")
	var effects: Node = _squad.get_node_or_null(^"Effects")
	_check(effects != null, "SquadRoot has an Effects node")
	if effects == null:
		return
	_hit = effects.get_node_or_null(^"SquadHitFx")
	_skill = effects.get_node_or_null(^"SquadSkillFx")
	_world_fx = effects.get_node_or_null(^"SquadWorldFx")
	_bridge = effects.get_node_or_null(^"FxQuality")
	_check(_hit != null and _hit.has_method(&"spawn_hit"), "SquadHitFx instanced under Effects")
	_check(_skill != null and _skill.has_method(&"skill_used"), "SquadSkillFx instanced under Effects")
	_check(_world_fx != null and _world_fx.has_method(&"teleporter_activated"), "SquadWorldFx instanced under Effects")
	_check(_bridge != null and _bridge.has_method(&"set_quality"), "FxQuality hook instanced under Effects")
	_check(_settings != null and _settings.get(&"camera_strength") != null, "SquadRoot has the shared GameSettings node")
	_check(_graphics != null and _graphics.has_method(&"apply"), "SquadRoot has the shared GraphicsQuality node")
	_check(_camera != null and _camera.has_method(&"add_camera_shake"), "shoulder camera exposes add_camera_shake")
	if _hit == null or _skill == null or _world_fx == null or _camera == null:
		return
	_events = _bus(&"SquadEvents")
	_combat = _bus(&"CombatEvents")
	await _check_connections()
	await _check_dispatch()
	await _check_shake()
	await _check_quality()
	_check_no_gore(_squad)


func _check_connections() -> void:
	_check(_connected(_combat, &"hit_landed", _hit), "SquadHitFx listens to CombatEvents.hit_landed")
	_check(_connected(_combat, &"enemy_killed", _hit), "SquadHitFx listens to CombatEvents.enemy_killed")
	_check(_connected(_events, &"telegraph", _hit), "SquadHitFx listens to SquadEvents.telegraph")
	_check(_connected(_events, &"boss_phase", _hit), "SquadHitFx listens to SquadEvents.boss_phase")
	_check(_connected(_events, &"skill_used", _skill), "SquadSkillFx listens to SquadEvents.skill_used")
	_check(_connected(_events, &"burst_started", _skill), "SquadSkillFx listens to SquadEvents.burst_started")
	_check(_connected(_events, &"teleporter_activated", _world_fx), "SquadWorldFx listens to SquadEvents.teleporter_activated")
	_check(_connected(_events, &"chest_opened", _world_fx), "SquadWorldFx listens to SquadEvents.chest_opened")


## A live bus emit must reach the module, not just a static connection.
func _check_dispatch() -> void:
	var stars: Node = _hit.get_node_or_null(^"Stars")
	var before: int = stars.get_child_count() if stars != null else 0
	_combat.emit_signal(&"hit_landed", _make_hit(Vector3(0.0, 1.2, -4.0), HitInfo.TIER_HEAVY))
	await _frames(1)
	_check(stars != null and stars.get_child_count() > before, "real hit_landed drives SquadHitFx")
	var rings: Node = _hit.get_node_or_null(^"Rings")
	var rings_before: int = rings.get_child_count() if rings != null else 0
	_emit_telegraph(&"imp_bite", Vector3(0.0, 0.0, -4.0), 4.0)
	await _frames(1)
	_check(rings != null and rings.get_child_count() > rings_before, "real telegraph drives SquadHitFx")
	_hit.call(&"clear")
	await _frames(1)


## A throwaway enemy stand-in for bus emits; freed on finish.
func _fake() -> FakeEnemy:
	var fake := FakeEnemy.new()
	_fakes.append(fake)
	return fake


## True when `point` is inside the current camera's view (so a capture shows the effect).
func _on_screen(point: Vector3) -> bool:
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	if cam == null or cam.is_position_behind(point):
		return false
	return root.get_viewport().get_visible_rect().grow(-40.0).has_point(cam.unproject_position(point))


## Live captures: only fire when the effect is on screen, so the six shots show real combat.
func _on_live_hit(info: HitInfo) -> void:
	if not _taken.has("game_hit") and info != null and _on_screen(info.position):
		_take_once("game_hit")


func _on_live_kill(enemy: Node3D, _info: HitInfo) -> void:
	if _taken.has("game_kill") or not is_instance_valid(enemy):
		return
	var at: Vector3 = enemy.global_position + Vector3.UP
	if _on_screen(at) and _camera.global_position.distance_to(at) < 28.0:
		_take_once("game_kill")


func _on_live_skill(hero: Node3D, _slot: StringName, _skill_id: StringName) -> void:
	if _taken.has("game_skill") or not is_instance_valid(hero):
		return
	if _on_screen(hero.global_position + Vector3.UP * 1.2):
		_take_once("game_skill")


## Emit a real telegraph with a throwaway enemy.
func _emit_telegraph(kind: StringName, at: Vector3, radius: float) -> void:
	_events.emit_signal(&"telegraph", _fake(), kind, at, radius, 1.5)


func _make_hit(at: Vector3, tier: int) -> HitInfo:
	var info: HitInfo = HitInfo.new()
	info.position = at
	info.normal = Vector3(0.0, 0.0, 1.0)
	info.direction = Vector3(0.0, 0.0, -1.0)
	info.damage = 20.0
	info.weapon_id = &"root_slash"
	info.tier = tier
	return info


func _check_shake() -> void:
	var original_strength: float = float(_settings.get(&"camera_strength"))
	# Full strength: a light hit moves the view and the state reports the request.
	_settings.call(&"set_value", &"camera_strength", 1.0)
	_camera.call(&"set_shake_scale", 1.0)
	_camera.call(&"set_shake_enabled", true)
	_settings.call(&"set_value", &"camera_strength", original_strength)
	_combat.emit_signal(&"hit_landed", _make_hit(Vector3(0.0, 1.2, -4.0), HitInfo.TIER_LIGHT))
	await _frames(1)
	var light: Dictionary = _camera.call(&"shake_state") as Dictionary
	_check(float(light.get("h_offset")) != 0.0 or float(light.get("v_offset")) != 0.0 or float(light.get("roll")) != 0.0,
		"a hit shake offsets the camera view")
	_check(is_equal_approx(float(light.get("strength")), 1.0), "full feedback strength scales the shake by 1")
	_camera.call(&"set_shake_scale", 2.0)
	await _frames(1)
	var strong: Dictionary = _camera.call(&"shake_state") as Dictionary
	_check(is_equal_approx(float(strong.get("strength")), 2.0), "shake_scale multiplies the amplitude")
	_camera.call(&"set_shake_scale", 1.0)
	# Switchable off.
	_camera.call(&"set_shake_enabled", false)
	_combat.emit_signal(&"hit_landed", _make_hit(Vector3(0.0, 1.2, -4.0), HitInfo.TIER_OVERCLOCK))
	await _frames(2)
	var off: Dictionary = _camera.call(&"shake_state") as Dictionary
	_check(float(off.get("strength")) == 0.0 and is_equal_approx(float(off.get("h_offset")), 0.0)
		and is_equal_approx(float(off.get("roll")), 0.0), "shake_enabled = false silences the shake")
	_camera.call(&"set_shake_enabled", true)
	# The saved camera_feedback setting scales it too.
	_settings.call(&"set_value", &"camera_strength", 0.5)
	await _frames(1)
	var half: Dictionary = _camera.call(&"shake_state") as Dictionary
	_check(is_equal_approx(float(half.get("strength")), 0.5), "camera_feedback 0.5 halves the shake")
	_settings.call(&"set_value", &"camera_strength", 1.0)
	# Explosion and the SquadHitFx shake_requested signal both reach the camera.
	_camera.call(&"set_shake_enabled", true)
	await _frames(1)
	_combat.emit_signal(&"explosion", Vector3(0.0, 0.0, -5.0), 3.0)
	await _frames(1)
	var boom: Dictionary = _camera.call(&"shake_state") as Dictionary
	_check(float(boom.get("amplitude")) > 0.0, "an explosion requests shake")
	_check(_hit.is_connected(&"shake_requested", Callable(_camera, "_on_shake_requested")),
		"camera consumes SquadHitFx.shake_requested")
	_hit.emit_signal(&"shake_requested", 0.8, 0.5)
	await _frames(1)
	var req: Dictionary = _camera.call(&"shake_state") as Dictionary
	_check(float(req.get("amplitude")) > 0.5, "a colossus shake_requested reaches the camera")
	_camera.call(&"set_shake_enabled", false)
	await _frames(2)
	var cleared: Dictionary = _camera.call(&"shake_state") as Dictionary
	_check(is_equal_approx(float(cleared.get("h_offset")), 0.0), "disabling shake clears the view offset")
	_camera.call(&"set_shake_enabled", true)


func _check_quality() -> void:
	# The shared GraphicsQuality node resolves the tier and pushes it through the effects_director
	# group to the FxQuality hook, which forwards it to every module.
	_graphics.call(&"apply", &"low")
	await _frames(1)
	_check(StringName(_bridge.get(&"quality_level")) == &"low", "GraphicsQuality low reaches the squad hook")
	_check(is_equal_approx(float(_bridge.get(&"budget_scale")), 0.5), "low tier budget scale is 0.5")
	var stats: Dictionary = _hit.call(&"stats") as Dictionary
	var high_chunks: int = int(_hit.get(&"max_chunks"))
	_check(int(stats.get("chunk_limit", 0)) == high_chunks / 2, "low halves the hit-module chunk budget")
	_check(is_equal_approx(float(_skill.get(&"budget_scale")), 0.5), "low halves the skill-module budget")
	_check(is_equal_approx(float(_world_fx.get(&"budget_scale")), 0.5), "low halves the world-module budget")
	# Required information stays: the ground ring and the boss-phase bar still appear.
	var rings: Node = _hit.get_node_or_null(^"Rings")
	var before: int = rings.get_child_count() if rings != null else 0
	_emit_telegraph(&"imp_bite", Vector3(0.0, 0.0, -4.0), 4.0)
	_events.emit_signal(&"boss_phase", _fake(), 2)
	await _frames(1)
	_check(rings != null and rings.get_child_count() > before, "low tier still shows the threat ground ring")
	var bar: Node = _hit.get_node_or_null(^"BossBar")
	var label: Label = bar.get_node_or_null(^"Frame/Label") as Label if bar != null else null
	_check(label != null and not label.text.is_empty(), "low tier still shows the boss-phase warning")
	_hit.call(&"clear")
	# Restore.
	_graphics.call(&"apply", &"high")
	await _frames(1)
	_check(StringName(_bridge.get(&"quality_level")) == &"high", "high tier restores through the shared node")
	_check(int((_hit.call(&"stats") as Dictionary).get("chunk_limit", 0)) == high_chunks, "high restores the full budget")


func _check_no_gore(node: Node) -> void:
	_check(node.find_children("*", "GoreFX", true, false).is_empty(),
		"squad mode instantiates no realistic gore module (design §9 降级 4)")
	_check(node.find_children("*", "GoreGib", true, false).is_empty(), "squad mode has no classic gib nodes")
	var file := FileAccess.open("res://game/squad/SquadRoot.tscn", FileAccess.READ)
	var text: String = file.get_as_text() if file != null else ""
	if file != null:
		file.close()
	_check(not text.contains("effects/gore") and not text.contains("EffectsDirector"),
		"SquadRoot.tscn references no classic gore / EffectsDirector scene")


# ------------------------------------------------------------------ Part C: real run

func _part_c() -> void:
	# Drop the Part A instance so the real run is the only SquadRoot.
	if _squad != null:
		_squad.queue_free()
		_squad = null
	await _frames(2)
	var main_scene: String = str(ProjectSettings.get_setting("application/run/main_scene"))
	change_scene_to_file(main_scene)
	while current_scene == null:
		await process_frame
	await _frames(4)
	var classic: Node = current_scene.get_node_or_null("GameRoot")
	_check(classic != null, "classic root shows the menu first")
	if classic == null:
		return
	var button: Button = classic.get_node("MenuLayer/Menus").call(&"squad_button") as Button
	if button == null:
		_check(false, "英雄小队 menu button available")
		return
	button.pressed.emit()
	var squad: Node = null
	for i: int in 900:
		await process_frame
		squad = current_scene.get_node_or_null("SquadRoot")
		if squad != null:
			await _frames(2)
			var start: Button = squad.get_node("MenuLayer/HeroSelect").get_node("%StartButton") as Button
			if start != null:
				start.pressed.emit()
			break
	_check(squad != null, "SquadRoot enters the real squad mode")
	if squad == null:
		return
	_squad = squad
	var map: Node = null
	for i: int in 900:
		await RenderingServer.frame_post_draw
		var entered: Node = current_scene.get_node_or_null("SquadRoot")
		map = entered.call(&"current_map") as Node if entered != null else null
		if map != null and bool(map.call(&"is_revealed")):
			break
	_check(map != null, "map 1 revealed in the real run")
	await _frames(6)
	_hero = squad.get(&"player_hero") as CharacterBody3D
	_check(_hero != null, "player hero exists in the real run")
	if _hero == null:
		return
	# Wait for the landing to finish so the shots show real grounded combat, not the air-drop.
	var run: Node = squad.get_node_or_null(^"Run")
	var playing: bool = await _until(func() -> bool: return run != null and int(run.get(&"state")) == 3, 30.0)
	_check(playing, "the run reaches PLAYING before the combat shots")
	await _frames(6)
	_camera = squad.get_node_or_null(^"Camera")
	_hit = squad.get_node_or_null(^"Effects/SquadHitFx")
	_events = _bus(&"SquadEvents")
	_combat = _bus(&"CombatEvents")
	_check_no_gore(squad)
	# Capture the live combat shots as real events fire.
	_combat.connect(&"hit_landed", _on_live_hit)
	_combat.connect(&"enemy_killed", _on_live_kill)
	_events.connect(&"skill_used", _on_live_skill)
	_events.connect(&"burst_started", func(_h: Node3D) -> void: _take_once("game_overclock"))
	# A real fight: spawn a wave next to the hero so combat starts at once.
	var director: Node = squad.get_node_or_null(^"Run/SpawnDirector")
	var wave: Array = []
	if director != null:
		wave = director.call(&"spawn_wave_at", _hero.global_position, 6.0) as Array
	_check(wave.size() >= 1, "a wave of enemies spawns next to the hero (%d)" % wave.size())
	_pilot_on = true
	var natural: bool = await _until(_live_shots_done, 45.0)
	_data["natural_shots"] = natural
	await _fallback_shots(wave)
	# Ground threat ring in the real map: the pilot may only meet aim-line attacks, so drive one
	# ring explicitly (on a cleared module) and prove it lands on the real module.
	var rings: Node = _hit.get_node_or_null(^"Rings") if _hit != null else null
	if _hit != null:
		_hit.call(&"clear")
	await _frames(1)
	_events.emit_signal(&"telegraph", _fake(), &"colossus_slam",
		_hero.global_position + (-_camera.global_transform.basis.z) * 5.0, 5.0, 2.5)
	await _frames(3)
	_check(rings != null and rings.get_child_count() >= 1, "threat ground ring spawns in the real map")
	await _take_once("game_telegraph")
	# Node beacon: drive the real teleporter object in the real map (reaching it takes a full run).
	var tp: Node3D = (squad.get_node("Run")).get(&"teleporter") as Node3D
	if tp != null:
		_events.emit_signal(&"teleporter_activated", tp)
		await _frames(3)
		await _take_once("game_beacon")
	_check(tp != null, "the real map has a teleporter node for the beacon shot")
	# Overclock: the gold frame is driven by burst_started on the real hero.
	if not _taken.has("game_overclock"):
		_events.emit_signal(&"burst_started", _hero)
		await _frames(3)
		await _take_once("game_overclock")
	_check(_taken.has("game_hit") and _taken.has("game_kill") and _taken.has("game_skill")
		and _taken.has("game_telegraph"), "hit / kill / skill / telegraph shots captured in the real run")
	_check(_taken.has("game_beacon") and _taken.has("game_overclock"), "beacon and overclock shots captured")
	await _measure_frame_rate(director)


## Any live shot the natural fight did not produce is driven on the real buses in the real map, so
## every module still renders against the live camera, lighting and HUD.
func _live_shots_done() -> bool:
	return _taken.has("game_hit") and _taken.has("game_kill") and _taken.has("game_skill")


func _fallback_shots(wave: Array) -> void:
	var front: Vector3 = _hero.global_position + (-_camera.global_transform.basis.z) * 5.0
	var target: Node3D = null
	for e in wave:
		if not is_instance_valid(e):
			continue
		var node: Node3D = e as Node3D
		if node != null and _alive(node):
			target = node
			break
	if not _taken.has("game_hit"):
		_combat.emit_signal(&"hit_landed", _make_hit(front + Vector3.UP * 1.1, HitInfo.TIER_HEAVY))
		await _frames(2)
		await _take_once("game_hit")
	if not _taken.has("game_kill"):
		var corpse: Node3D = target if target != null else _fake()
		_combat.emit_signal(&"enemy_killed", corpse, _make_hit(front + Vector3.UP * 0.9, HitInfo.TIER_KILL))
		await _frames(1)
		await _take_once("game_kill")
	if not _taken.has("game_skill"):
		_events.emit_signal(&"skill_used", _hero, &"primary", &"root_slash")
		await _frames(2)
		await _take_once("game_skill")


## ~30 enemies on screen plus a hit burst; record frame times during the fight.
func _measure_frame_rate(director: Node) -> void:
	if director == null:
		return
	var center: Vector3 = _hero.global_position
	# Fill the screen through the real spawn director (ground-projected, respects alive_cap=40).
	var peak: int = 0
	for attempt: int in 6:
		director.call(&"spawn_wave_at", center, 80.0)
		await _seconds(0.25)
		peak = maxi(peak, int(director.call(&"alive_count")))
		if peak >= 30:
			break
	# Measure while ~30 enemies are on screen; keep topping the wave up and fire a hit burst.
	_gaps.clear()
	_last_us = Time.get_ticks_usec()
	_watch = true
	var frames: int = int(2.5 / STEP)
	for f: int in frames:
		if f == 0:
			for i: int in 20:
				var angle: float = TAU * float(i) / 20.0
				_combat.emit_signal(&"hit_landed", _make_hit(center + Vector3(cos(angle), 1.2, sin(angle)) * 5.0,
					HitInfo.TIER_HEAVY))
		elif f % 30 == 0:
			director.call(&"spawn_wave_at", center, 40.0)
		peak = maxi(peak, int(director.call(&"alive_count")))
		await physics_frame
	_watch = false
	var stats: Dictionary = _gap_stats()
	_data["frame_time"] = stats
	_data["peak_enemies"] = peak
	_check(int(stats.get("frames", 0)) > 0, "frame times measured during the fight")
	_check(peak >= 25, "~30 enemies on screen during the measurement (peak %d)" % peak)
	_pilot_on = false


# --- Pilot (writes the player's HeroIntent only) --------------------------------------------------

func _physics_process(delta: float) -> bool:
	_game_time += delta
	if not _pilot_on or _hero == null or not is_instance_valid(_hero):
		return false
	if _hero.get(&"input_owner") == &"desktop" or _hero.get(&"input_owner") == &"touch":
		_hero.call(&"set_input_owner", &"pilot")
	var intent: Object = _hero.get(&"intent")
	if intent == null:
		return false
	_retarget -= delta
	if _retarget <= 0.0:
		_retarget = 0.25
		_target = _pick_target()
	if _target != null and (not is_instance_valid(_target) or not _alive(_target)):
		_target = null
	var eye: Vector3 = _hero.call(&"aim_origin") as Vector3
	var dir: Vector3 = Vector3.ZERO
	var look: Vector3 = Vector3.INF
	if _target != null:
		var point: Vector3 = _enemy_point(_target)
		look = point
		dir = point - eye
		dir.y = 0.0
		dir = dir.normalized()
		if eye.distance_to(point) < 5.0:
			dir = -dir
	var turned: bool = false
	if look != Vector3.INF:
		turned = _turn(look, delta, intent)
	intent.set(&"move", _hero.call(&"world_to_move", dir) if dir != Vector3.ZERO else Vector2.ZERO)
	intent.set(&"aim_point", look if _target != null else Vector3.ZERO)
	intent.set(&"primary", _target != null and turned)
	var secondary: Vector2 = _hero.call(&"skill_cooldown", &"secondary") as Vector2
	if _target != null and turned and secondary.x <= 0.0 and randf() < 0.05:
		intent.set(&"secondary_pressed", true)
	return false


func _turn(point: Vector3, delta: float, intent: Object) -> bool:
	var to: Vector3 = point - (_hero.call(&"aim_origin") as Vector3)
	var flat: float = Vector2(to.x, to.z).length()
	if flat < 0.05:
		return true
	var yaw: float = float(_hero.get(&"view_yaw"))
	var pitch: float = float(_hero.get(&"view_pitch"))
	var want_yaw: float = atan2(-to.x, -to.z)
	var want_pitch: float = clampf(atan2(to.y, flat), deg_to_rad(-60.0), deg_to_rad(60.0))
	var step: float = deg_to_rad(TURN_RATE) * delta
	var dy: float = clampf(angle_difference(yaw, want_yaw), -step, step)
	var dp: float = clampf(want_pitch - pitch, -step, step)
	intent.set(&"look", Vector2(-dy, -dp))
	return absf(angle_difference(yaw + dy, want_yaw)) < deg_to_rad(8.0)


func _pick_target() -> Node3D:
	var eye: Vector3 = _hero.call(&"aim_origin") as Vector3
	var best: Node3D = null
	var best_d: float = FIGHT_RANGE
	for node in get_nodes_in_group(&"enemy"):
		var e := node as Node3D
		if e == null or not _alive(e):
			continue
		var d: float = eye.distance_to(_enemy_point(e))
		if d < best_d:
			best_d = d
			best = e
	return best


func _alive(e: Node) -> bool:
	return is_instance_valid(e) and e.is_inside_tree() and (not e.has_method(&"is_alive") or bool(e.call(&"is_alive")))


func _enemy_point(e: Node3D) -> Vector3:
	return e.call(&"aim_point") as Vector3 if e.has_method(&"aim_point") else e.global_position + Vector3.UP


# --- Timing helpers ------------------------------------------------------------------------------

func _seconds(game_seconds: float) -> void:
	var n: int = int(ceil(game_seconds / STEP))
	for i: int in n:
		await physics_frame


func _until(cond: Callable, limit: float) -> bool:
	var t: float = 0.0
	while t < limit:
		if bool(cond.call()):
			return true
		await _frames(2)
		t += 0.05
	return bool(cond.call())


func _gap_stats() -> Dictionary:
	if _gaps.is_empty():
		return {"frames": 0, "max_ms": 0.0, "p95_ms": 0.0, "avg_ms": 0.0, "over_500ms": 0}
	var sorted: Array[float] = _gaps.duplicate()
	sorted.sort()
	var total: float = 0.0
	var over: int = 0
	for g in _gaps:
		total += g
		if g > 500.0:
			over += 1
	var p95: float = sorted[clampi(int(float(sorted.size()) * 0.95), 0, sorted.size() - 1)]
	return {
		"frames": _gaps.size(),
		"max_ms": snappedf(sorted[sorted.size() - 1], 0.1),
		"p95_ms": snappedf(p95, 0.1),
		"avg_ms": snappedf(total / float(_gaps.size()), 0.1),
		"over_500ms": over,
	}


func _finish() -> void:
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["shots"] = _shots
	print("SQ_FX_INT_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _failures.is_empty():
		print("SQ_FX_INT_FAILURES ", _failures)
	print("SQ_FX_INT_DATA ", JSON.stringify(_data))
	var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		file.close()
	for bus in [_events, _combat]:
		if bus == null:
			continue
		for sig in bus.get_signal_list():
			for conn in bus.get_signal_connection_list(String(sig["name"])):
				var callable: Callable = conn["callable"]
				if callable.get_object() == self or callable.is_custom():
					bus.disconnect(String(sig["name"]), callable)
	if current_scene != null:
		current_scene.queue_free()
	for fake in _fakes:
		if is_instance_valid(fake):
			fake.free()
	_fakes.clear()
	for i: int in 3:
		await process_frame
	quit(1 if not _failures.is_empty() else 0)
