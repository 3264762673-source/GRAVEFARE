extends Node
## Hero-squad mode root (plan.md "D-34 技术方案"). Scene branches: RunState, World (maps loaded by
## RunFlow), Heroes (instantiated after hero select), Enemies (spawn director output), Run
## (RunSystems: flow, director, economy, objective), Camera (shoulder camera), Input (desktop and
## touch writers of the player's HeroIntent), Effects, Audio (SquadAudioDirector), HudLayer (mobile
## and PC HUD slots + minimal data binding + objective marker), MenuLayer (hero select, result).
## This script wires them: hero select → spawn the player hero and two AI teammates (BotBrain) →
## camera / input / HUD binding → Run.start_run(); failure or ending → result panel → main menu,
## or 「再来一次」(D-36): same heroes, teammates and difficulty from map 1 through start_squad().

enum HudMode { AUTO, MOBILE, PC }

## Scene shown when the player leaves squad mode (the classic GameRoot with its main menu).
@export_file("*.tscn") var menu_scene_path: String = "res://game/GameRoot.tscn"
## Which HUD variant to show; AUTO follows the last input device (touch -> mobile).
@export var hud_mode: HudMode = HudMode.AUTO
## Hero id -> hero scene (HeroRoot / HeroSudo / HeroDaemon / HeroPatch).
@export var hero_scenes: Dictionary = {}
## BotBrain scene instantiated under each AI teammate.
@export var bot_brain_scene: PackedScene

var _touch_seen: bool = false
## The player's hero once the run started.
var player_hero: SquadHero
## Camera pitch at rest (scene value); the hero's view pitch is added on top.
var _rest_pitch: float = 0.0
## Squad and difficulty of the last start, reused by retry().
var _last_ids: Array[StringName] = []
var _last_difficulty: StringName = &"standard"
var _retrying: bool = false

@onready var run_state: SquadRunState = $RunState
@onready var world: Node3D = $World
@onready var heroes: Node3D = $Heroes
@onready var enemies: Node3D = $Enemies
@onready var run: SquadRunFlow = $Run
@onready var camera: Node3D = $Camera
@onready var hud_layer: CanvasLayer = $HudLayer
@onready var hud_mobile: Control = $HudLayer/SquadHudMobile
@onready var hud_pc: Control = $HudLayer/SquadHudPc
@onready var hud_binder: SquadHudBinder = $HudLayer/HudBinder
@onready var touch_controls: Control = $HudLayer/SquadHudMobile/TouchControls
@onready var desktop_input: Node = $Input/DesktopInput
@onready var touch_input: Node = $Input/TouchInput
@onready var hero_select: Control = $MenuLayer/HeroSelect
@onready var result_panel: Control = $MenuLayer/ResultPanel
@onready var effects: Node3D = $Effects
@onready var audio: Node = $Audio


func _ready() -> void:
	_touch_seen = OS.has_feature("mobile")
	hero_select.connect(&"confirmed", start_squad)
	result_panel.connect(&"menu_requested", return_to_menu)
	result_panel.connect(&"retry_requested", retry)
	SquadEvents.map_started.connect(_on_map_started)
	SquadEvents.run_failed.connect(_on_run_over)
	SquadEvents.run_won.connect(_on_run_over)
	hud_layer.visible = false
	_rest_pitch = (camera.get_node(^"Yaw/Pitch") as Node3D).rotation.x
	_apply_hud_mode()


## The shoulder camera follows the player's view: HeroIntent.look turns hero.view_yaw/view_pitch
## (desktop and touch writers), and the camera mirrors them so camera_basis() and the hero agree.
func _process(_delta: float) -> void:
	if player_hero == null or not is_instance_valid(player_hero):
		return
	var yaw: Node3D = camera.get_node(^"Yaw") as Node3D
	var pitch: Node3D = camera.get_node(^"Yaw/Pitch") as Node3D
	yaw.rotation.y = player_hero.view_yaw
	pitch.rotation.x = clampf(_rest_pitch + player_hero.view_pitch, deg_to_rad(-65.0), deg_to_rad(40.0))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_viewport().set_input_as_handled()


## Hero select confirmed: spawn the squad and start the run. ids[0] is the player's hero.
func start_squad(ids: Array[StringName], difficulty: StringName) -> void:
	hero_select.visible = false
	_last_ids = ids.duplicate()
	_last_difficulty = difficulty
	_clear_heroes()
	# D-36 replay: with a run seed (--squad-seed / RunFlow.forced_seed) every hero and AI brain
	# derives its own random stream from it; without one they keep randomizing (normal play).
	var seed_base: int = int(run.call(&"resolve_seed")) if run != null and run.has_method(&"resolve_seed") else 0
	var squad: Array[Node3D] = []
	for i in ids.size():
		var scene: PackedScene = hero_scenes.get(ids[i]) as PackedScene
		if scene == null:
			push_error("SquadRoot: no hero scene for %s" % ids[i])
			continue
		var hero: SquadHero = scene.instantiate() as SquadHero
		hero.name = "Player" if i == 0 else "Bot%d" % i
		hero.is_bot = i > 0
		if seed_base != 0:
			hero.rng_seed = (seed_base ^ (0x4845_5230 + i)) & 0x7FFF_FFFF
		heroes.add_child(hero)
		squad.append(hero)
		if i == 0:
			player_hero = hero
		elif bot_brain_scene != null:
			var brain: Node = bot_brain_scene.instantiate()
			if seed_base != 0:
				brain.set(&"rng_seed", (seed_base ^ (0x424F_5430 + i)) & 0x7FFF_FFFF)
			hero.add_child(brain)
	if player_hero == null:
		return
	player_hero.camera_node = camera
	camera.call(&"set_target", player_hero)
	desktop_input.call(&"bind", player_hero, camera)
	touch_input.call(&"bind", player_hero, camera)
	touch_controls.call(&"bind", touch_input, player_hero)
	player_hero.set_input_owner(&"touch" if _touch_seen else &"desktop")
	hud_binder.bind(run_state, run.objective, player_hero, squad, camera.get_node(^"Yaw/Pitch/SpringArm3D/Camera3D") as Camera3D)
	hud_layer.visible = true
	run.start_run(ids, difficulty)


## 「再来一次」: close the old attempt (run_restarted with its run_id), clear what it left behind and
## start again through start_squad() with the same heroes and difficulty, like a new run.
func retry() -> void:
	if _retrying or _last_ids.is_empty():
		return
	_retrying = true
	SquadEvents.run_restarted.emit(run_state.run_id)
	result_panel.visible = false
	get_tree().paused = false
	Engine.time_scale = 1.0
	run.clear_for_retry()
	_clear_heroes()
	hud_binder.unbind()
	# Let the queued enemies, coins, map and heroes leave the tree before the new attempt starts.
	await get_tree().process_frame
	desktop_input.set(&"blocked", false)
	touch_input.set(&"blocked", false)
	start_squad(_last_ids, _last_difficulty)
	_retrying = false


## The current map root (SquadMap) under World, or null before the first map loads.
func current_map() -> Node3D:
	for child in world.get_children():
		if child.has_method(&"squad_starts"):
			return child as Node3D
	return null


## The hero the camera follows: the player's hero (first child of Heroes).
func followed_hero() -> Node3D:
	if player_hero != null and is_instance_valid(player_hero):
		return player_hero
	return heroes.get_child(0) as Node3D if heroes.get_child_count() > 0 else null


func set_hud_mode(mode: HudMode) -> void:
	hud_mode = mode
	_apply_hud_mode()


## True when the mobile HUD is the visible variant.
func mobile_hud_active() -> bool:
	return hud_mobile.visible


## Leave squad mode: the classic root (and its main menu) replaces this scene.
## SquadRoot leaves the tree before the menu is added: its nodes (for example the squad graphics
## hook in group "effects_director") must not be found by the classic effect modules' _ready().
func return_to_menu() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_detach_bots()
	var parent: Node = get_parent()
	if parent == null:
		return
	parent.remove_child(self)
	var menu: Node = (load(menu_scene_path) as PackedScene).instantiate()
	parent.add_child(menu)
	queue_free()


func _on_map_started(_index: int, _map_id: StringName) -> void:
	# RunFlow turned every hero along the landing marker; start the view level.
	if player_hero != null and is_instance_valid(player_hero):
		player_hero.view_pitch = 0.0


func _on_run_over(_stats: Dictionary) -> void:
	_detach_bots()
	desktop_input.set(&"blocked", true)
	touch_input.set(&"blocked", true)


func _detach_bots() -> void:
	for hero in heroes.get_children():
		for child in hero.get_children():
			if child.has_method(&"detach"):
				child.call(&"detach")


func _clear_heroes() -> void:
	_detach_bots()
	for hero in heroes.get_children():
		heroes.remove_child(hero)
		hero.queue_free()
	player_hero = null


func _input(event: InputEvent) -> void:
	if hud_mode != HudMode.AUTO:
		return
	var touch: bool = event is InputEventScreenTouch or event is InputEventScreenDrag
	var desk: bool = event is InputEventKey or (event is InputEventMouseButton and event.device >= 0)
	if touch and not _touch_seen:
		_touch_seen = true
		_apply_hud_mode()
	elif desk and _touch_seen:
		_touch_seen = false
		_apply_hud_mode()


func _apply_hud_mode() -> void:
	var mobile: bool = _touch_seen
	if hud_mode == HudMode.MOBILE:
		mobile = true
	elif hud_mode == HudMode.PC:
		mobile = false
	hud_mobile.visible = mobile
	hud_pc.visible = not mobile
	if player_hero != null and is_instance_valid(player_hero) and not player_hero.is_bot:
		player_hero.set_input_owner(&"touch" if mobile else &"desktop")
