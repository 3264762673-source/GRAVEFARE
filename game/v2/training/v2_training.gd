extends Node
## D-38 recruit training room controller (docs/design_v2.md §13.3). Lives as the `Mission` child of
## V2Training.tscn and implements the training contract of game/game_root.gd: group `v2_training`,
## start_mission(player), objective_info() (ObjectiveState drives the HUD line, world marker and
## edge arrow from it), `completed(stats)` (stats.skipped = true after holding T) and
## `staging(active)` (the game root blocks gameplay input and hides the HUD while true).
##
## Steps (one lesson each, completion reads real events / state, never a step index write):
##   0 intro staging -> 1 walk into the ring -> 2 kill the 3 drill targets -> 3 reload the bolter ->
##   4 two chainsword kills on the released pen xenos -> 5 melee kills restore armour, clear the pen
##   -> 6 parry a blue charged pounce (D40-TRAIN2: a real `parried` defence event) -> 7 dodge a red
##   pounce (a real `dodged` / `perfect_dodge`) -> 8 press E on the gate console -> 9 exit staging
##   -> completed. Wrong defences (blocking the red pounce, dodging the blue one, a held block
##   that misses the parry window) never advance; they get a one-line correction.
## The same current step drives the world cursor (WorldCursor), the HUD highlight box, the keycaps
## and the subtitles of the overlay (TrainingOverlay). Training safety: xenos bite for half damage
## and never take the marine below 1 health (training_xeno.gd); the pause menu stays available.

signal completed(stats: Dictionary)
signal staging(active: bool)
signal step_changed(step: int, id: StringName)

const XENO_SCENE := preload("res://game/v2/training/TrainingXeno.tscn")
const Tuning := preload("res://game/v2/v2_tuning.gd")

## Step ids in order (design §13.3 table rows 0-7, plus the D40-TRAIN2 defence steps after armour).
const STEPS: Array[StringName] = [
	&"train_intro", &"train_move", &"train_shoot", &"train_reload",
	&"train_melee", &"train_armor", &"train_parry", &"train_dodge", &"train_gate", &"train_exit",
]
const STEP_PARRY := 6
const STEP_DODGE := 7
const STEP_GATE := 8
const STEP_EXIT := 9
## Steps shown as "新兵训练 · n/LESSONS" (steps 1..8; 0 and 9 are staging).
const LESSONS := 8

## Armour at the start of training (out of the V2 maximum) so the armour lesson has room to refill.
@export var start_armor: float = 40.0
## Flat distance (m) from the move goal that completes step 1.
@export var move_radius: float = 1.6
@export var melee_kill_goal: int = 2
## Armour per melee kill (V2 tuning key v2.melee_armor overrides it, like the mission).
@export var melee_kill_armor: float = 6.0
@export_group("Staging")
@export var intro_time: float = 4.0
@export var intro_push_time: float = 1.1
@export var exit_time: float = 2.5
@export_group("Skip and slow motion")
@export var skip_hold_time: float = 1.0
@export var slowmo_scale: float = 0.3
## Real seconds the first armour kill runs in slow motion.
@export var slowmo_real_time: float = 0.35
@export_group("Pen")
@export var release_stagger: float = 0.45
@export_group("Defence drills")
## Bite scale of the defence drill xenos (the drill data bite is already half the swarm bite).
@export_range(0.0, 2.0, 0.05) var drill_damage_scale: float = 1.0
## Seconds before a replacement drill xeno walks out when the current one was killed.
@export var drill_respawn_delay: float = 1.2
## Rounds taken out of a full magazine when step 3 starts, so R always has something to do.
@export var reload_leave_rounds: int = 8

var step: int = -1
## Step whose control line the HUD shows (-1 = full line); resubmitted on a language change.
var _hint_index: int = -1
var player: FpsPlayer
var stats: Dictionary = {}
var staging_active: bool = false
var skip_held: float = 0.0
var slowmo_active: bool = false
## Every staging signal in order (checks: emitted in true/false pairs).
var staging_events: Array[bool] = []
var melee_kills_in_step: int = 0
var armor_rose_in_step: bool = false

var _done: bool = false
var _staging_t: float = 0.0
var _pushing: bool = false
var _push_start: Transform3D
var _slowmo_end_usec: int = 0
var _armor_lesson_shown: bool = false
var _gun_hint_shown: bool = false
var _reload_counts: bool = false
var _last_armor: float = 0.0
var _release_queue: Array[Node3D] = []
var _release_left: float = 0.0
var _spawned: int = 0
## Live drill xeno of steps 6 / 7 (objective target, world cursor).
var drill_xeno: Node3D
## Real defence results seen in the current step (checks and correction lines).
var defence_results: Array[StringName] = []
var _drill_respawn_left: float = -1.0
var _corrections: Dictionary = {}
## D40-AIMREAD (PT-D40D): consecutive step-2 shots without a hit, and whether the one-time aim hint
## ("move the crosshair onto the target, fire when it turns red") has been said (checks).
@export var miss_hint_after: int = 2
var miss_streak: int = 0
var miss_hint_shown: bool = false
## PT-D40E: seconds the short "命中！" line replacing a showing miss hint stays up.
@export var hit_confirm_time: float = 1.0
var shots_in_step: int = 0
var _shot_pending: bool = false
var _shot_hit: bool = false

@onready var level: Node3D = get_parent() as Node3D
@onready var move_goal: Marker3D = get_node("../MoveGoal") as Marker3D
@onready var targets_root: Node3D = get_node("../Enemies/Targets") as Node3D
@onready var pen_root: Node3D = get_node("../Enemies/Pen") as Node3D
@onready var pen_spawn: Marker3D = get_node("../PenSpawn") as Marker3D
@onready var pen_gate: Node3D = get_node("../PenGate") as Node3D
## The console is a navigation obstacle, so the builder keeps it under Generated/Navigation/Props.
@onready var console: Node3D = get_parent().find_child("ExitConsole", true, false) as Node3D
@onready var exit_gate: Node3D = get_node("../ExitGate") as Node3D
## D40-RANGE firing-line rail (optional so older builds of the scene still run).
@onready var firing_rail: Node3D = get_node_or_null("../FiringRail") as Node3D
@onready var cursor: Node3D = get_node("../WorldCursor") as Node3D
@onready var overlay: CanvasLayer = get_node("../Overlay") as CanvasLayer
@onready var stage_cam: Camera3D = get_node("../Staging/Camera") as Camera3D
@onready var intro_from: Node3D = get_node("../Staging/IntroFrom") as Node3D
@onready var intro_to: Node3D = get_node("../Staging/IntroTo") as Node3D
@onready var push_from: Node3D = get_node("../Staging/PushFrom") as Node3D
@onready var exit_from: Node3D = get_node("../Staging/ExitFrom") as Node3D
@onready var exit_to: Node3D = get_node("../Staging/ExitTo") as Node3D
@onready var marine: Node3D = get_node_or_null("../Staging/Marine") as Node3D


func _ready() -> void:
	add_to_group(&"v2_training")
	stage_cam.current = false
	if marine != null:
		marine.visible = false
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	CombatEvents.reload_started.connect(_on_reload_started)
	CombatEvents.reload_finished.connect(_on_reload_finished)
	CombatEvents.weapon_fired.connect(_on_weapon_fired)
	CombatEvents.hit_landed.connect(_on_hit_landed)
	console.connect(&"activated", _on_console_activated)
	# D40-WEBFIX: resubmit the current step's control line when the language changes.
	GameText.language_changed.connect(_on_language_changed)


func _exit_tree() -> void:
	if GameText.language_changed.is_connected(_on_language_changed):
		GameText.language_changed.disconnect(_on_language_changed)
	if slowmo_active:
		slowmo_active = false
		Engine.time_scale = 1.0
	# Leaving the room any other way (main menu, restart) must not keep the training hint line.
	if player != null:
		_apply_control_hint(-1)


func _notification(what: int) -> void:
	# The pause menu freezes the tree: never leave the world in slow motion behind it.
	if what == NOTIFICATION_PAUSED and slowmo_active:
		_end_slowmo()


## Called by the game root once the player stands at the spawn (fresh level on every entry).
func start_mission(new_player: FpsPlayer) -> void:
	player = new_player
	melee_kill_armor = Tuning.number(self, &"v2.melee_armor", melee_kill_armor)
	stats = {"time": 0.0, "skipped": false, "kills": 0, "melee_kills": 0, "armor_gained": 0.0, "step": 0}
	player.armor = minf(start_armor, player.max_armor)
	player.armor_changed.emit(player.armor, player.max_armor)
	_last_armor = player.armor
	if not player.armor_changed.is_connected(_on_armor_changed):
		player.armor_changed.connect(_on_armor_changed)
	if not player.defence_event.is_connected(_on_defence_event):
		player.defence_event.connect(_on_defence_event)
	if not CombatEvents.enemy_cue.is_connected(_on_enemy_cue):
		CombatEvents.enemy_cue.connect(_on_enemy_cue)
	if marine != null:
		marine.global_position = player.global_position
		marine.global_rotation = Vector3(0.0, player.global_rotation.y, 0.0)
	_enter(0)


# ---------- Objective (read by ObjectiveState every frame) ----------

func objective_info() -> Dictionary:
	var id: StringName = STEPS[clampi(step, 0, STEPS.size() - 1)]
	match step:
		1:
			return _info(id, GameText.text("v2.train.obj.move", "WASD to move · mouse to look: walk into the glowing ring ({dist} m)", {"dist": _dist_to(move_goal)}), move_goal, -1.0)
		2:
			var total := _enemies_in(targets_root).size()
			var done := total - _alive_in(targets_root).size()
			return _info(id, GameText.text("v2.train.obj.shoot", "LMB to shoot: kill the training targets ({done}/{total})", {"done": done, "total": total}), _nearest(_alive_in(targets_root)), float(done) / maxf(float(total), 1.0))
		3:
			if _holding_melee():
				return _info(id, GameText.text("v2.train.obj.reload_swap", "Press 2 to pick up the Iron Oath Heavy Rifle, then R to reload", {}), null, -1.0)
			return _info(id, GameText.text("v2.train.obj.reload", "Press R to reload: magazine and reserve are bottom right", {}), null, -1.0)
		4:
			return _info(id, GameText.text("v2.train.obj.melee", "F Rift-Toothed Chainblade: cut down the xenos ({done}/{total})", {"done": mini(melee_kills_in_step, melee_kill_goal), "total": melee_kill_goal}), _nearest(_alive_in(pen_root)), float(melee_kills_in_step) / maxf(float(melee_kill_goal), 1.0))
		5:
			return _info(id, GameText.text("v2.train.obj.armor", "Melee kills restore armour: clear the xenos with the Rift-Toothed Chainblade ({count} left)", {"count": _alive_in(pen_root).size()}), _nearest(_alive_in(pen_root)), -1.0)
		STEP_PARRY:
			return _info(id, GameText.text("v2.train.obj.parry", "Q to parry: tap Q when the blue light flashes ({dist} m)", {"dist": _dist_to(_live_drill())}), _live_drill(), -1.0)
		STEP_DODGE:
			return _info(id, GameText.text("v2.train.obj.dodge", "Space to dodge: red can't be blocked, get out of the way ({dist} m)", {"dist": _dist_to(_live_drill())}), _live_drill(), -1.0)
		STEP_GATE:
			if player != null and bool(console.call(&"in_reach", player)):
				return _info(id, GameText.text("v2.train.obj.gate_press", "Press E to open the gate", {}), console, -1.0)
			return _info(id, GameText.text("v2.train.obj.gate", "Walk to the gate console and press E to open the gate ({dist} m)", {"dist": _dist_to(console)}), console, -1.0)
		STEP_EXIT:
			return _info(id, GameText.text("v2.train.obj.exit", "Gate open · move out", {}), exit_gate, -1.0)
	return _info(&"train_intro", GameText.text("v2.train.obj.intro", "Calibrate the power armour", {}), move_goal, -1.0)


func _info(id: StringName, text: String, target: Node3D, progress: float) -> Dictionary:
	return {"id": id, "text": text, "target": target, "progress": progress}


## Node the world cursor points at for the current step (same node as objective_info().target).
func cursor_target() -> Node3D:
	if staging_active or _done:
		return null
	return objective_info().get("target", null) as Node3D


func current_step_id() -> StringName:
	return STEPS[clampi(step, 0, STEPS.size() - 1)]


# ---------- Step flow ----------

func _enter(index: int) -> void:
	step = index
	stats["step"] = index
	_apply_control_hint(index)
	# D40-RANGE: the firing line holds the marine back through the shooting and reload lessons and
	# drops when the melee lesson opens the pen.
	if index >= 4 and firing_rail != null and firing_rail.has_method(&"lower"):
		firing_rail.call(&"lower")
	melee_kills_in_step = 0
	miss_streak = 0
	shots_in_step = 0
	armor_rose_in_step = false
	_reload_counts = false
	defence_results.clear()
	_corrections.clear()
	_drill_respawn_left = -1.0
	overlay.call(&"set_keys", PackedStringArray(), "")
	overlay.call(&"set_big_key", "", "")
	overlay.call(&"set_highlight", &"")
	overlay.call(&"set_crosshair_ring", false)
	overlay.call(&"set_step_text", GameText.text("v2.train.step", "Recruit training · {step}/{total}", {"step": clampi(index, 1, LESSONS), "total": LESSONS}))
	match index:
		0:
			_begin_staging()
			if marine != null:
				marine.visible = true
			_pushing = false
			_say(GameText.text("v2.train.sub.intro", "Brother, one last power armour calibration. Follow the markers.", {}), intro_time)
		1:
			overlay.call(&"set_keys", PackedStringArray(["W", "A", "S", "D"]), GameText.text("v2.train.key.move", "Move · mouse to look", {}))
			_say(GameText.text("v2.train.sub.move", "Loosen up first. Walk into the glowing ring ahead.", {}), 3.0)
		2:
			overlay.call(&"set_keys", PackedStringArray([GameText.text("v2.train.key.lmb", "LMB", {})]), GameText.text("v2.train.key.fire", "Fire", {}))
			overlay.call(&"set_crosshair_ring", true)
			_say(GameText.text("v2.train.sub.shoot", "Three training targets. Put the crosshair on them and click to fire.", {}), 3.0)
		3:
			_prepare_reload()
			overlay.call(&"set_keys", PackedStringArray(["R"]), GameText.text("v2.train.key.reload", "Reload", {}))
			overlay.call(&"set_highlight", &"ammo")
			_say(GameText.text("v2.train.sub.reload", "Magazine and reserve are bottom right. Reload before you run dry — press R.", {}), 3.0)
		4:
			pen_gate.call(&"open")
			_release_queue.clear()
			var pen: Array[Node3D] = _alive_in(pen_root)
			pen.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.global_position.x < b.global_position.x)
			_release_queue.append_array(pen)
			_release_left = 0.0
			overlay.call(&"set_big_key", "F", GameText.text("v2.train.key.melee", "Rift-Toothed Chainblade", {}))
			_say(GameText.text("v2.train.sub.melee", "The pen is open. They're slow — get close and press F to swing the Rift-Toothed Chainblade!", {}), 3.5)
		5:
			overlay.call(&"set_keys", PackedStringArray(["F"]), GameText.text("v2.train.key.melee", "Rift-Toothed Chainblade", {}))
			_say(GameText.text("v2.train.sub.armor", "Armour chewed off? Kill them and you'll get it back.", {}), 3.0)
		STEP_PARRY:
			_spawn_drill(false)
			overlay.call(&"set_big_key", "Q", GameText.text("v2.train.key.parry", "Block/parry", {}))
			_say(GameText.text("v2.train.sub.parry", "Hold Q to block; tap Q the moment the blue light flashes — that's a parry.", {}), 3.5)
		STEP_DODGE:
			_dismiss_drills()
			_spawn_drill(true)
			overlay.call(&"set_big_key", "Space", GameText.text("v2.train.key.dodge", "Dodge", {}))
			_say(GameText.text("v2.train.sub.dodge", "Red can't be blocked — press Space to dodge.", {}), 3.5)
		STEP_GATE:
			_dismiss_drills()
			console.set(&"armed", true)
			overlay.call(&"set_keys", PackedStringArray(["E"]), GameText.text("v2.train.key.use", "Interact", {}))
			_say(GameText.text("v2.train.sub.gate", "Calibration done. Go to the gate console and press E.", {}), 3.0)
		STEP_EXIT:
			_begin_staging()
			exit_gate.call(&"unlock")
			_say(GameText.text("v2.train.sub.exit", "The relay station has gone dark. Move out.", {}), exit_time)
	step_changed.emit(index, STEPS[index])


func _process(delta: float) -> void:
	if player == null or _done:
		return
	var real := delta / maxf(Engine.time_scale, 0.001)
	stats["time"] = float(stats["time"]) + real
	if _update_skip(real):
		return
	if slowmo_active:
		if Time.get_ticks_usec() >= _slowmo_end_usec:
			_end_slowmo()
		else:
			# Hit feel (FeedbackDirector) may restore 1.0 early; hold the lesson's slow motion.
			Engine.time_scale = minf(Engine.time_scale, slowmo_scale)
	_update_release(real)
	match step:
		0:
			_update_intro(real)
		1:
			if _flat_distance(player.global_position, move_goal.global_position) <= move_radius:
				_enter(2)
		2:
			if _alive_in(targets_root).is_empty():
				_enter(3)
		4, 5:
			_restock()
			if step == 5 and armor_rose_in_step and _alive_in(pen_root).is_empty():
				_enter(STEP_PARRY)
		STEP_PARRY, STEP_DODGE:
			_update_drill(real)
		STEP_EXIT:
			_update_exit(real)
	if _done:
		return
	var target := cursor_target()
	var height := 2.6 if target is CharacterBody3D else (1.9 if target == move_goal else 2.4)
	cursor.call(&"point_at", target, height, 1.4 if target == move_goal else 0.75)


## Hold T for skip_hold_time real seconds: leave the training at once and go to the mission.
func _update_skip(real: float) -> bool:
	if Input.is_action_pressed(&"tutorial_skip"):
		skip_held += real
	else:
		skip_held = 0.0
	overlay.call(&"set_skip_progress", clampf(skip_held / maxf(skip_hold_time, 0.01), 0.0, 1.0))
	if skip_held >= skip_hold_time:
		_finish(true)
		return true
	return false


func _finish(skipped: bool) -> void:
	if _done:
		return
	_done = true
	_end_slowmo()
	if staging_active:
		_end_staging()
	console.set(&"armed", false)
	cursor.call(&"point_at", null)
	overlay.call(&"clear_all")
	_apply_control_hint(-1)
	stats["skipped"] = skipped
	completed.emit(stats.duplicate())


## D40-RANGE: the V2 HUD's bottom control line shows only the current step's keys (design §13.3:
## one lesson, one key). Staging steps and the end of training restore the full line.
func control_hint_for(index: int) -> String:
	match index:
		1:
			return GameText.text("v2.train.hint.move", "WASD move · mouse look", {})
		2:
			return GameText.text("v2.train.hint.shoot", "LMB fire", {})
		3:
			return GameText.text("v2.train.hint.reload", "R reload · 2 pick up the Iron Oath Heavy Rifle", {})
		4, 5:
			return GameText.text("v2.train.hint.melee", "F Rift-Toothed Chainblade", {})
		STEP_PARRY:
			return GameText.text("v2.train.hint.parry", "Q block (tap on blue to parry)", {})
		STEP_DODGE:
			return GameText.text("v2.train.hint.dodge", "Space dodge (red)", {})
		STEP_GATE:
			return GameText.text("v2.train.hint.gate", "E interact", {})
	return ""


func _apply_control_hint(index: int) -> void:
	_hint_index = index
	var hud := get_tree().get_first_node_in_group(&"v2_hud") if is_inside_tree() else null
	if hud != null and hud.has_method(&"set_control_hint_override"):
		hud.call(&"set_control_hint_override", control_hint_for(index))


func _on_language_changed() -> void:
	if _hint_index >= 0:
		_apply_control_hint(_hint_index)


# ---------- Staging (letterbox, camera, subtitle) ----------

func _begin_staging() -> void:
	staging_active = true
	_staging_t = 0.0
	stage_cam.current = true
	overlay.call(&"set_letterbox", true)
	staging_events.append(true)
	staging.emit(true)


func _end_staging() -> void:
	staging_active = false
	stage_cam.current = false
	if player != null:
		(player.get(&"camera") as Camera3D).current = true
	if marine != null:
		marine.visible = false
	overlay.call(&"set_letterbox", false)
	staging_events.append(false)
	staging.emit(false)


## Opening shot: the camera flies from the exit gate down the hall toward the marine standing at the
## spawn, cuts behind the helmet and pushes into the first-person eye.
func _update_intro(real: float) -> void:
	_staging_t += real
	var fly_end := maxf(intro_time - intro_push_time, 0.1)
	var eye := player.get(&"camera") as Camera3D
	if _staging_t < fly_end:
		var k := _smooth(_staging_t / fly_end)
		var pos := intro_from.global_position.lerp(intro_to.global_position, k)
		var look := player.global_position + Vector3(0, 1.7, 0)
		stage_cam.global_transform = Transform3D(Basis(), pos).looking_at(look, Vector3.UP)
		stage_cam.fov = 55.0
	else:
		if not _pushing:
			_pushing = true
			_push_start = push_from.global_transform
		var k := _smooth((_staging_t - fly_end) / maxf(intro_push_time, 0.01))
		stage_cam.global_transform = _push_start.interpolate_with(eye.global_transform, k)
		stage_cam.fov = lerpf(55.0, eye.fov, k)
		if marine != null and k > 0.55:
			marine.visible = false
	if _staging_t >= intro_time:
		_end_staging()
		_enter(1)


## Exit shot: the camera drifts toward the rising gate while the instructor sends the marine out.
func _update_exit(real: float) -> void:
	_staging_t += real
	var k := _smooth(_staging_t / maxf(exit_time, 0.1))
	var pos := exit_from.global_position.lerp(exit_to.global_position, k)
	stage_cam.global_transform = Transform3D(Basis(), pos).looking_at(exit_gate.global_position + Vector3(0, 2.0, 0), Vector3.UP)
	stage_cam.fov = 55.0
	if _staging_t >= exit_time:
		_finish(false)


func _unhandled_input(event: InputEvent) -> void:
	if not staging_active or _done:
		return
	if event.is_action(&"pause"):
		return
	var pressed: bool = (event is InputEventKey and event.pressed and not event.echo) \
			or (event is InputEventMouseButton and event.pressed) \
			or (event is InputEventScreenTouch and event.pressed)
	if not pressed:
		return
	get_viewport().set_input_as_handled()
	# Any key skips the current staging (not the training: that is the T hold).
	if step == 0:
		_end_staging()
		_enter(1)
	elif step == STEP_EXIT:
		_finish(false)


func _say(text: String, seconds: float) -> void:
	overlay.call(&"show_subtitle", text, seconds)


# ---------- D40-AIMREAD step-2 miss read ----------

## A player shot: hitscan hits resolve inside the same fire call, so the shot is judged at the end
## of the frame (any hit_landed by the marine in between makes it a hit).
func _on_weapon_fired(_weapon_id: StringName, _muzzle: Transform3D) -> void:
	if step != 2 or player == null or _done:
		return
	shots_in_step += 1
	if not _shot_pending:
		_shot_pending = true
		_shot_hit = false
		_judge_shot.call_deferred()


func _on_hit_landed(info: HitInfo) -> void:
	if info == null or player == null or info.attacker != player:
		return
	if _shot_pending:
		_shot_hit = true
	# PT-D40E: a hit on a drill target while the miss hint is still up swaps it at once for a short
	# "命中！" so the line never contradicts the hit (the hint itself stays one-shot).
	if step == 2 and info.target != null and targets_root.is_ancestor_of(info.target) and _miss_hint_up():
		_say(GameText.text("v2.train.hit_confirm", "Hit!", {}), hit_confirm_time)


## True while the instructor line on screen is the step-2 miss hint.
func _miss_hint_up() -> bool:
	return (
			miss_hint_shown
			and bool(overlay.call(&"subtitle_visible"))
			and String(overlay.get("subtitle_text")) == GameText.text("v2.train.miss_hint", "Missed. Put the crosshair on the target and fire when it turns red.", {})
	)


func _judge_shot() -> void:
	_shot_pending = false
	if step != 2:
		return
	if _shot_hit:
		miss_streak = 0
		return
	miss_streak += 1
	overlay.call(&"flash_miss_tick")
	if miss_streak >= miss_hint_after and not miss_hint_shown:
		miss_hint_shown = true
		_say(GameText.text("v2.train.miss_hint", "Missed. Put the crosshair on the target and fire when it turns red.", {}), 4.0)


# ---------- Combat and events ----------

func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	if player == null or _done or enemy == null or not level.is_ancestor_of(enemy):
		return
	stats["kills"] = int(stats["kills"]) + 1
	var melee: bool = info != null and info.is_melee
	if melee:
		stats["melee_kills"] = int(stats["melee_kills"]) + 1
		# Melee kills restore armour (same rule and tuning key as the V2 mission).
		var gained := player.add_armor(Tuning.number(self, &"v2.melee_armor", melee_kill_armor))
		stats["armor_gained"] = float(stats["armor_gained"]) + gained
	if not pen_root.is_ancestor_of(enemy):
		return
	if step == 4:
		if info != null and info.weapon_id == &"chainsword":
			melee_kills_in_step += 1
			if melee_kills_in_step >= melee_kill_goal:
				_enter(5)
		elif not _gun_hint_shown:
			_gun_hint_shown = true
			_say(GameText.text("v2.train.sub.melee_gun", "Iron Oath Heavy Rifle kills don't count for this lesson — cut them with F.", {}), 3.0)
	elif step == 5 and melee:
		if player.armor >= player.max_armor - 0.01:
			armor_rose_in_step = true
		if not _armor_lesson_shown:
			_armor_lesson_shown = true
			_start_slowmo()
			overlay.call(&"set_highlight", &"armor")
			_say(GameText.text("v2.train.sub.armor_kill", "Melee kill = armour back. Get close, cut it out of them.", {}), 3.0)


func _on_armor_changed(armor: float, _max_armor: float) -> void:
	if step == 5 and armor > _last_armor + 0.001:
		armor_rose_in_step = true
	_last_armor = armor


func _on_reload_started(weapon_id: StringName, _empty: bool) -> void:
	if step == 3 and weapon_id == &"bolter":
		_reload_counts = true


func _on_reload_finished(weapon_id: StringName) -> void:
	if step == 3 and weapon_id == &"bolter" and _reload_counts and not _done:
		_enter(4)


func _on_console_activated() -> void:
	if step == STEP_GATE and not _done:
		_enter(STEP_EXIT)


# ---------- Defence drills (D40-TRAIN2) ----------

## Real defence results drive steps 6 and 7; anything else only earns a correction line.
func _on_defence_event(result: StringName, attacker: Node3D) -> void:
	if _done or (step != STEP_PARRY and step != STEP_DODGE):
		return
	if attacker == null or not is_instance_valid(attacker) or not pen_root.is_ancestor_of(attacker):
		return
	defence_results.append(result)
	if step == STEP_PARRY:
		match result:
			&"parried":
				_say(GameText.text("v2.train.sub.parry_done", "Beautiful! A parry restores armour and knocks back everything nearby.", {}), 2.5)
				_enter(STEP_DODGE)
			&"blocked":
				_correct(&"block_early", GameText.text("v2.train.sub.parry_early", "That's a block — let go of Q and tap it right as the blue light flashes.", {}))
			&"dodged", &"perfect_dodge":
				_correct(&"dodge_blue", GameText.text("v2.train.sub.parry_dodged", "You dodged it, but blue can be parried: tap Q when it lights up.", {}))
	elif step == STEP_DODGE:
		match result:
			&"dodged", &"perfect_dodge":
				_say(GameText.text("v2.train.sub.dodge_done", "Nice moves. Red, you dodge; blue, you parry.", {}), 2.5)
				_enter(STEP_GATE)
			&"hit":
				if bool(player.call(&"is_blocking")):
					_correct(&"block_red", GameText.text("v2.train.sub.dodge_blocked", "Red can't be blocked — press Space to dodge!", {}))


## Just-in-time cue: the drill xeno's telegraph is the moment to press the key.
func _on_enemy_cue(enemy: Node3D, cue: StringName) -> void:
	if _done or enemy == null or enemy != drill_xeno:
		return
	if step == STEP_PARRY and cue == &"telegraph_parry":
		_say(GameText.text("v2.train.sub.parry_now", "Blue! Tap Q now!", {}), 1.2)
	elif step == STEP_DODGE and cue == &"telegraph_unblockable":
		_say(GameText.text("v2.train.sub.dodge_now", "Red! Space!", {}), 1.2)


## One correction per kind and step, so the line is not repeated every attack.
func _correct(kind: StringName, text: String) -> void:
	if _corrections.has(kind):
		return
	_corrections[kind] = true
	_say(text, 2.8)


func _spawn_drill(red: bool) -> void:
	var xeno := XENO_SCENE.instantiate() as Node3D
	xeno.name = "%s_%d" % ["DodgeDrill" if red else "ParryDrill", _spawned]
	_spawned += 1
	pen_root.add_child(xeno)
	xeno.global_position = pen_spawn.global_position
	xeno.rotation.y = PI * 0.5
	xeno.set(&"damage_scale", drill_damage_scale)
	if red:
		xeno.set(&"red_pounce", true)
	else:
		xeno.call(&"set_charger", true)
	GameState.register_enemies(1)
	xeno.call(&"release", player)
	drill_xeno = xeno


## A killed drill xeno (shot, or cut before it attacked) is replaced after a short delay.
func _update_drill(real: float) -> void:
	if _live_drill() != null:
		_drill_respawn_left = -1.0
		return
	if _drill_respawn_left < 0.0:
		_drill_respawn_left = drill_respawn_delay
		return
	_drill_respawn_left -= real
	if _drill_respawn_left <= 0.0:
		_drill_respawn_left = -1.0
		_spawn_drill(step == STEP_DODGE)


func _live_drill() -> Node3D:
	if drill_xeno != null and is_instance_valid(drill_xeno) and bool(drill_xeno.call(&"is_alive")):
		return drill_xeno
	return null


func _dismiss_drills() -> void:
	for node in _alive_in(pen_root):
		# Drill xenos leave with their lesson; anything else from the pen just stops attacking.
		if String(node.name).contains("Drill"):
			node.call(&"dismiss")
			node.queue_free()
		elif node.has_method(&"dismiss"):
			node.call(&"dismiss")
	drill_xeno = null


## Step 3 must always be completable: a reload already running counts, and a full magazine loses
## a few rounds so R has something to load.
func _prepare_reload() -> void:
	var weapons := player.weapons
	if weapons.reloading:
		_reload_counts = true
		return
	var bolter: WeaponData = null
	for data in weapons.loadout:
		if data != null and data.id == &"bolter":
			bolter = data
	if bolter == null:
		return
	var mag: int = int(weapons.magazine.get(&"bolter", 0))
	if mag >= bolter.magazine_size:
		weapons.magazine[&"bolter"] = maxi(0, bolter.magazine_size - reload_leave_rounds)
		weapons.ammo_changed.emit()


func _start_slowmo() -> void:
	slowmo_active = true
	_slowmo_end_usec = Time.get_ticks_usec() + int(slowmo_real_time * 1000000.0)
	Engine.time_scale = minf(Engine.time_scale, slowmo_scale)


func _end_slowmo() -> void:
	if not slowmo_active:
		return
	slowmo_active = false
	Engine.time_scale = 1.0


# ---------- Pen xenos ----------

func _update_release(real: float) -> void:
	if _release_queue.is_empty():
		return
	_release_left -= real
	if _release_left > 0.0:
		return
	_release_left = release_stagger
	var xeno := _release_queue.pop_front() as Node3D
	if xeno != null and is_instance_valid(xeno) and bool(xeno.call(&"is_alive")):
		xeno.call(&"release", player)


## Steps 4-5 need live xenos to cut: when gun kills leave too few, the pen sends another one.
func _restock() -> void:
	var needed := 0
	if step == 4:
		needed = melee_kill_goal - melee_kills_in_step
	elif step == 5 and not armor_rose_in_step:
		needed = 1
	var alive := _alive_in(pen_root).size()
	for i in maxi(0, needed - alive):
		var xeno := XENO_SCENE.instantiate() as Node3D
		xeno.name = "Extra_%d" % _spawned
		_spawned += 1
		pen_root.add_child(xeno)
		xeno.global_position = pen_spawn.global_position + Vector3(0, 0, randf_range(-0.6, 0.6))
		xeno.rotation.y = PI * 0.5
		xeno.set(&"damage_scale", 1.0)
		GameState.register_enemies(1)
		xeno.call(&"release", player)


# ---------- Helpers ----------

## Enemy children of `root` (dead ones stay as hidden children; corpses are not Enemy nodes).
func _enemies_in(root: Node) -> Array[Node3D]:
	var result: Array[Node3D] = []
	for node in root.get_children():
		if node is Enemy:
			result.append(node as Node3D)
	return result


func _alive_in(root: Node) -> Array[Node3D]:
	var result: Array[Node3D] = []
	for node in root.get_children():
		if node is Enemy and (node as Enemy).is_alive():
			result.append(node as Node3D)
	return result


func _nearest(nodes: Array[Node3D]) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for n in nodes:
		var d := n.global_position.distance_to(player.global_position) if player != null else 0.0
		if d < best_d:
			best_d = d
			best = n
	return best


func _holding_melee() -> bool:
	var current: WeaponData = player.weapons.current if player != null else null
	return current != null and current.kind == WeaponData.Kind.MELEE


func _dist_to(node: Node3D) -> int:
	if player == null or node == null:
		return 0
	return roundi(_flat_distance(player.global_position, node.global_position))


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _smooth(x: float) -> float:
	var k := clampf(x, 0.0, 1.0)
	return k * k * (3.0 - 2.0 * k)
