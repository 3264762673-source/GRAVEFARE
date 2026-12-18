class_name V2IntroShot
extends Node3D
## V2 mission intro (docs/design_v2.md §5 "a short natural full-body shot"): a front three-quarter
## camera watches the power-armoured marine stride in from the entrance vestibule (`MarineStart`)
## to the player spawn (this node's origin); then the shot cuts behind the helmet (`PushFrom`) and
## pushes into the first-person eye, handing the view back to the player camera.
## Any key / click / touch skips. Presentation only: the game root blocks input and starts the
## mission after `finished`. The marine body is `Marine` (a stand-in until V2-MARINE lands; any
## scene with an AnimationPlayer clip "walk" plays it).

signal finished(skipped: bool)

@export var duration: float = 3.2
## Last part of the shot where the camera pushes into the first-person eye.
@export var push_time: float = 0.7
@export var marine_scene: PackedScene
## Extra yaw (radians) applied to the marine after facing it along its walk. Models facing -Z need
## PI here because the walk heads toward -Z while the camera waits ahead of it.
@export var marine_yaw_offset: float = 0.0
## Playback speed of the marine's walk clip so the feet match the walk across the shot
## (V2-MARINE `walk` is authored at ~0.89 m/s; the shot covers 5.4 m in ~2.5 s).
@export var walk_anim_speed: float = 1.7
## Use the shot to draw each first-use combat look once (muzzle flash, hit gore, kill gore, xeno
## corpse, explosion, xeno model) behind the intro camera, so the first real shot / kill / gate
## burst does not stall on shader compilation (V2-BASE: 200-400 ms first-use spikes). The prewarm
## runs 40 m below the floor and is drawn by an offscreen `PrewarmView` SubViewport that shares
## the level's world (Compatibility compiles shaders on the first real draw), so the player never
## sees it.
@export var prewarm_enabled: bool = true
@export var prewarm_xeno: PackedScene
@export var prewarm_corpse: PackedScene
## D-42: the heavy xeno (XenoBrute) is not the opening-pack scene. Its scene, warning ring and
## ragdoll corpse are first loaded in `V2Mission._spawn_elite()` during the defence (elite_debut
## 15 s), which cost 314 ms in one physics frame (D42-PERF probe: 323.75 ms in D41). Load,
## instantiate and draw them here offscreen, and keep the PackedScene in a static cache so the
## mission's later `load()` is a cache hit for the whole session (the menu-level pass and the
## play-time pass are different levels; the static keeps the referenced resources alive).
@export var prewarm_elite: PackedScene
@export var prewarm_elite_corpse: PackedScene
@export var prewarm_elite_warning: PackedScene
@export var prewarm_weapon_ids: Array[StringName] = [&"bolter"]
## D-39: also draw every pickup weapon's first-use looks offscreen (catalog view models with their
## z-clip copies, pickup pads, muzzle flashes / shells / smoke, tracer and rail beams, projectiles,
## pellet / melee impacts and an overkill gib burst), so the first pickup, draw, shot and kill of
## each hall weapon does not stall on shader compilation (D39-ARSENAL probe: 6 frames of 78-137 ms).
@export var prewarm_arsenal: bool = true
## D-43: fullscreen CG that carries the first M1 entry while the authored 3D shot below still runs
## (it is the visible first act and the fallback when the clip is missing). The 3D shot is held at
## its final pose until the CG ends or is skipped, then the game root hands the view to the player.
@export_file("*.ogv") var intro_cg_path: String = "res://assets/video/intro_cg_v2.ogv"
## Any key / click skips the CG (and with it the hidden 3D shot).
@export var cutscene_skip_enabled: bool = true

## Presentation records for checks: event names actually prewarmed this play.
var prewarmed: Array[StringName] = []
## True once a full offscreen arsenal pass finished in this process: the compiled variants stay
## alive (catalog weapon data, the view-model z-clip cache, the hall's pads and the persistent
## EffectsDirector pools hold every material), so a later pass skips the arsenal part.
static var _arsenal_warmed: bool = false
## D-42: the heavy-xeno scene family kept loaded after the offscreen pass. V2Mission loads the
## brute only at `elite_debut` (15 s of defence); holding the PackedScene here turns that
## mid-fight load + instantiate (314 ms) into a cache hit + ordinary instantiate.
static var _elite_scene: PackedScene
static var _elite_corpse_scene: PackedScene
static var _elite_warning_scene: PackedScene

var active: bool = false
var _t: float = 0.0
var _player: Node3D
var _fp_camera: Camera3D
var _marine: Node3D
var _start_cam: Transform3D
var _marine_start: Vector3
## D-43 CG overlay (child CutscenePlayer) and whether it currently owns the visible screen.
var _cg: Node
var _cg_active: bool = false

@onready var camera: Camera3D = $Camera
@onready var marine_root: Node3D = $MarineStart
@onready var push_from: Node3D = $PushFrom

var _front_cam: Transform3D
var _pushing: bool = false


func _ready() -> void:
	camera.current = false
	set_process(false)
	set_process_unhandled_input(false)


## Menu-time prewarm: run the offscreen first-use pass (effects, xeno, corpse, overlays) while the
## main menu covers the screen, so its ~1 s of shader compilation does not land on the first frame
## after "Start mission" (v2_load_probe: 1083 ms with the pass at play time, 8 ms without it).
## The game root calls this on the menu-time level; Start then builds a fresh level whose own
## play-time pass reuses the compiled shaders. The view-model and overlay parts are left to the
## play-time pass: the menu level is discarded on Start, possibly mid-pass, and the overlay pass
## temporarily edits persistent EffectsDirector nodes that an interrupted pass would not restore.
func prewarm_offscreen() -> void:
	if active or not prewarm_enabled or not is_inside_tree():
		return
	_prewarm(true)


## Start the shot. The player should already stand at its spawn (the shot ends at its eye).
func play(player: Node3D) -> void:
	_player = player
	_fp_camera = player.get(&"camera") as Camera3D
	if _marine == null:
		var scene: PackedScene = marine_scene
		if scene == null and ResourceLoader.exists("res://game/v2/mission/IntroMarine.tscn"):
			scene = load("res://game/v2/mission/IntroMarine.tscn") as PackedScene
		if scene != null:
			_marine = scene.instantiate() as Node3D
			marine_root.add_child(_marine)
	_marine_start = marine_root.global_position
	if _marine != null:
		_marine.visible = true
		_marine.global_position = _marine_start
		# The marine walks toward the spawn (north, -Z): face it that way.
		var dir := global_position - _marine_start
		dir.y = 0.0
		if dir.length() > 0.01:
			_marine.global_rotation = Vector3(0.0, atan2(-dir.x, -dir.z) + marine_yaw_offset, 0.0)
		var anim := _marine.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if anim != null and anim.has_animation(&"walk"):
			anim.play(&"walk", 0.1, walk_anim_speed)
	_front_cam = camera.global_transform
	_start_cam = _front_cam
	_pushing = false
	camera.fov = 55.0
	_t = 0.0
	active = true
	camera.current = true
	set_process(true)
	set_process_unhandled_input(true)
	if prewarm_enabled:
		_prewarm.call_deferred()
	_start_cutscene()


func _prewarm(offscreen_only: bool = false) -> void:
	prewarmed.clear()
	# Cached: the level can leave the tree between awaits (Start replaces the menu-time level).
	var tree: SceneTree = get_tree()
	var director: Node = tree.get_first_node_in_group(&"effects_director")
	var parent: Node = get_parent()
	# Offscreen spot under the hall, drawn only by PrewarmView.
	var spot: Vector3 = global_position + Vector3(0, -40.0, 0)
	var view := get_node_or_null("PrewarmView") as SubViewport
	var view_cam := get_node_or_null("PrewarmView/Camera") as Camera3D
	var view_light := get_node_or_null("PrewarmLight") as OmniLight3D
	if view != null and view_cam != null:
		view_cam.global_transform = Transform3D(Basis(), spot + Vector3(0, 1.2, 3.6)).looking_at(spot + Vector3(0, 1.0, 0), Vector3.UP)
		view_cam.current = true
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if view_light != null:
		view_light.global_position = spot + Vector3(0, 2.2, 1.5)
		view_light.visible = true
	var temp: Array[Node] = []
	# A small floor and back wall so blood decal rays land (decals are their own material set).
	for slab in [[Vector3(0, -0.1, 0), Vector3(8, 0.2, 8)], [Vector3(0, 1.5, -2.5), Vector3(8, 3, 0.2)]]:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = slab[1]
		shape.shape = box
		body.add_child(shape)
		parent.add_child(body)
		body.global_position = spot + (slab[0] as Vector3)
		temp.append(body)
	if prewarm_xeno != null:
		var xeno := prewarm_xeno.instantiate() as Node3D
		xeno.process_mode = Node.PROCESS_MODE_DISABLED
		parent.add_child(xeno)
		xeno.global_position = spot + Vector3(0.8, 0, 0)
		# Hit-flash overlay (HitFlash material_overlay, set by enemy.flash() from the bus listener
		# PlaceholderHitFx on a live hit): prewarm_event never reaches that listener, so the
		# overlay shader compiled on the first gun hit on a live xeno (V2-SPIKE: ~108 ms frame at
		# the perf bot's first shot). Processing is disabled, so the flash holds until freed.
		if xeno.has_method(&"flash"):
			xeno.call(&"flash", 60.0)
		# D-40 defence glows (blue/red telegraph light and the yellow vulnerable glow) compile on
		# their first show; show both on the frozen prewarm xeno, plus one parry spark.
		if xeno.has_method(&"telegraph"):
			xeno.call(&"telegraph", &"parry", 0.5)
		if xeno.has_method(&"make_vulnerable"):
			xeno.call(&"make_vulnerable", 0.5)
		if ResourceLoader.exists("res://game/v2/combat/DefenceSpark.tscn"):
			var spark := (load("res://game/v2/combat/DefenceSpark.tscn") as PackedScene).instantiate() as Node3D
			spark.process_mode = Node.PROCESS_MODE_DISABLED
			parent.add_child(spark)
			spark.global_position = spot + Vector3(0.4, 1.2, 0)
			temp.append(spark)
		# D40-FX: parry burst, telegraph flare, blood mist and acid splash compile on first use
		# (first parry 208 -> 77 ms after the spark swap); draw them once at the offscreen spot.
		var defence_fx: Node = tree.get_first_node_in_group(&"v2_defence_fx")
		if defence_fx != null and defence_fx.has_method(&"prewarm_at"):
			defence_fx.call(&"prewarm_at", Transform3D(Basis(), spot + Vector3(0, 1.2, 0.6)), 3)
		temp.append(xeno)
		prewarmed.append(&"xeno")
	# D-42: heavy xeno first use. The elite enters 15 s into the defence; loading its model,
	# warning ring and ragdoll inside the spawn frame stalled that physics frame by 314 ms
	# (D42-PERF, same magnitude as D41's 323.75 ms max). Draw them once here, offscreen.
	var elite_scene: PackedScene = _elite_scene
	if elite_scene == null and prewarm_elite != null:
		elite_scene = prewarm_elite
	if elite_scene == null and ResourceLoader.exists("res://game/v2/enemies/XenoBrute.tscn"):
		elite_scene = load("res://game/v2/enemies/XenoBrute.tscn") as PackedScene
	if elite_scene != null:
		_elite_scene = elite_scene
		var brute := elite_scene.instantiate() as Node3D
		brute.process_mode = Node.PROCESS_MODE_DISABLED
		parent.add_child(brute)
		brute.global_position = spot + Vector3(-2.2, 0, 0)
		if brute.has_method(&"flash"):
			brute.call(&"flash", 60.0)
		if brute.has_method(&"telegraph"):
			brute.call(&"telegraph", &"parry", 0.5)
		if brute.has_method(&"make_vulnerable"):
			brute.call(&"make_vulnerable", 0.5)
		temp.append(brute)
		prewarmed.append(&"elite")
		var corpse_scene: PackedScene = _elite_corpse_scene
		if corpse_scene == null and prewarm_elite_corpse != null:
			corpse_scene = prewarm_elite_corpse
		if corpse_scene == null and ResourceLoader.exists("res://game/v2/enemies/XenoBruteCorpse.tscn"):
			corpse_scene = load("res://game/v2/enemies/XenoBruteCorpse.tscn") as PackedScene
		if corpse_scene != null:
			_elite_corpse_scene = corpse_scene
			var elite_corpse := corpse_scene.instantiate() as Node3D
			elite_corpse.process_mode = Node.PROCESS_MODE_DISABLED
			if elite_corpse is RigidBody3D:
				(elite_corpse as RigidBody3D).freeze = true
			parent.add_child(elite_corpse)
			elite_corpse.global_position = spot + Vector3(-3.4, 0, 0)
			temp.append(elite_corpse)
			prewarmed.append(&"elite_corpse")
		var warning_scene: PackedScene = _elite_warning_scene
		if warning_scene == null and prewarm_elite_warning != null:
			warning_scene = prewarm_elite_warning
		if warning_scene == null and ResourceLoader.exists("res://game/v2/enemies/XenoBruteWarning.tscn"):
			warning_scene = load("res://game/v2/enemies/XenoBruteWarning.tscn") as PackedScene
		if warning_scene != null:
			_elite_warning_scene = warning_scene
			var warning := warning_scene.instantiate() as Node3D
			warning.process_mode = Node.PROCESS_MODE_DISABLED
			parent.add_child(warning)
			warning.global_position = spot + Vector3(-2.2, 1.6, 0.8)
			temp.append(warning)
			prewarmed.append(&"elite_warning")
	if prewarm_corpse != null:
		var corpse := prewarm_corpse.instantiate() as Node3D
		corpse.process_mode = Node.PROCESS_MODE_DISABLED
		if corpse is RigidBody3D:
			(corpse as RigidBody3D).freeze = true
		parent.add_child(corpse)
		corpse.global_position = spot + Vector3(-0.8, 0, 0)
		temp.append(corpse)
		prewarmed.append(&"corpse")
	if director != null and director.has_method(&"prewarm_event"):
		var muzzle := Transform3D(Basis(), spot + Vector3(0, 1.3, 1.2))
		for weapon_id in prewarm_weapon_ids:
			director.call(&"prewarm_event", &"weapon_fired", [weapon_id, muzzle])
		# Bullet holes are one MultiMesh whose instanced shader compiles on its first drawn hole
		# (V2-SPIKE: ~110 ms on the first real shot). WeaponFX only leaves a hole on a static
		# collider, so the hit lands on the back wall slab with that body as the collider.
		var wall: Node = temp[1] if temp.size() > 1 else null
		director.call(&"prewarm_event", &"surface_hit", [spot + Vector3(0, 1.0, -2.4), Vector3.BACK, &"bolter", wall])
		var hit_script: Script = load("res://game/core/hit_info.gd") as Script
		var target: Node3D = self
		for node in temp:
			if node.has_method(&"is_alive"):
				target = node as Node3D
				break
		if target.has_method(&"is_alive"):
			target.add_to_group(&"enemy")
		for melee in [false, true]:
			var info: Object = hit_script.new()
			info.set(&"target", target)
			info.set(&"position", spot + Vector3(0.8, 1.2, 0))
			info.set(&"direction", Vector3.FORWARD)
			info.set(&"normal", Vector3.BACK)
			info.set(&"weapon_id", &"chainsword" if melee else &"bolter")
			info.set(&"is_melee", melee)
			info.set(&"tier", 2 if melee else 1)
			director.call(&"prewarm_event", &"hit_landed", [info])
		var kill: Object = hit_script.new()
		kill.set(&"target", target)
		kill.set(&"position", spot + Vector3(0.8, 1.2, 0))
		kill.set(&"direction", Vector3.FORWARD)
		# Chainsword kill (the usual first kill): blood arc + kill gore. Distance -1 skips the
		# on-screen close-kill splash (its material is warmed by _prewarm_overlays instead).
		kill.set(&"weapon_id", &"chainsword")
		kill.set(&"is_melee", true)
		kill.set(&"killed", true)
		kill.set(&"tier", 3)
		kill.set(&"distance", -1.0)
		director.call(&"prewarm_event", &"enemy_killed", [target, kill])
		# Blood splats and pools are one MultiMesh (GoreDecals) whose instanced shader compiles on
		# its first drawn splat (V2-SPIKE: ~105 ms 0.2 s after the first kill). The splat rays of
		# the events above leave nothing here (decal count stays 0 through both passes), so place
		# one splat on the floor and one on the wall directly; they draw at once, no delay.
		director.call(&"call_provider", &"blood_splat", [spot + Vector3(-0.4, 0.0, 0.6), Vector3.UP, 0.6])
		director.call(&"call_provider", &"blood_splat", [spot + Vector3(0.4, 1.2, -2.4), Vector3.BACK, 0.6])
		director.call(&"prewarm_event", &"explosion", [spot + Vector3(0, 0.5, -2.0), 2.0])
		prewarmed.append_array([&"weapon_fired", &"surface_hit", &"hit_landed", &"enemy_killed", &"explosion"])
	var arsenal_queue: Array = []
	if prewarm_arsenal and not _arsenal_warmed:
		arsenal_queue = _prewarm_arsenal_setup(tree, director, parent, spot, temp)
	# Drawn frames covering first-use compilation, including delayed decals (~0.25 s) and pools.
	for i in 50:
		# Arsenal muzzle flashes: WeaponFX pools three flashes, so fire at most three weapons per
		# drawn frame (every other frame) or later profiles overwrite earlier ones before a draw.
		if i % 2 == 0 and not arsenal_queue.is_empty() and director != null:
			for k in 3:
				if arsenal_queue.is_empty():
					break
				var entry: Array = arsenal_queue.pop_front()
				director.call(&"prewarm_event", entry[0], entry[1])
		await tree.process_frame
		if not is_inside_tree():
			return
	if prewarmed.has(&"arsenal"):
		_arsenal_warmed = true
	for node in temp:
		if is_instance_valid(node):
			node.queue_free()
	await tree.process_frame
	if not is_inside_tree():
		return
	if director != null and director.has_method(&"clear"):
		director.call(&"clear")
	if offscreen_only:
		if view != null:
			view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if view_light != null:
			view_light.visible = false
		return
	# First-person view-model pass: the chainsword and bolter hands (their z-clip / armour-tint
	# material copies are new shader variants), seen from the real eye with every layer.
	await _prewarm_view_model(view_cam)
	# Screen-space overlays (canvas shaders): close-kill blood splash, shot punch, damage edge.
	await _prewarm_overlays()
	if view != null:
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if view_light != null:
		view_light.visible = false


func _prewarm_view_model(view_cam: Camera3D) -> void:
	# Skipped intros hand the hands back to the player at once; never swap weapons under them.
	if not active or _player == null or _fp_camera == null or view_cam == null:
		return
	var vm: Node = _player.get(&"view_model")
	var weapons: Node = _player.get(&"weapons")
	if vm == null or weapons == null:
		return
	var held: Resource = weapons.get(&"current")
	var melee: Resource = weapons.call(&"weapon_in_slot", 1) as Resource
	view_cam.cull_mask = 0xFFFFF
	view_cam.global_transform = _fp_camera.global_transform
	view_cam.fov = _fp_camera.fov
	var shown: Array = [melee, held]
	# D-39: every pickup weapon in the real first-person setup too (hands, view-model lights,
	# z-clip copies); stops as soon as the intro is skipped so the hands are handed back at once.
	if prewarm_arsenal:
		for list_name in [&"loadout", &"catalog"]:
			for data in weapons.get(list_name):
				if data != null and not shown.has(data):
					shown.append(data)
	for data in shown:
		if data == null or not is_inside_tree() or not active:
			continue
		vm.call(&"show_weapon", data)
		prewarmed.append(StringName("view_%s" % String(data.get(&"id"))))
		for i in (4 if data == melee or data == held else 2):
			view_cam.global_transform = _fp_camera.global_transform
			await get_tree().process_frame
	# The weapon actually held now (a skipped intro may already have handed control back).
	var now_held: Resource = weapons.get(&"current")
	if now_held != null and is_inside_tree():
		vm.call(&"show_weapon", now_held)
	view_cam.cull_mask = 0xFFFFF


## D-39 offscreen arsenal pass (both prewarm runs; nodes join `temp` and are freed with it).
## Returns the queued muzzle / impact events, fired a few per frame by the caller.
func _prewarm_arsenal_setup(tree: SceneTree, director: Node, parent: Node, spot: Vector3, temp: Array[Node]) -> Array:
	var queue: Array = []
	var player: Node = _player if _player != null else tree.get_first_node_in_group(&"player")
	var weapons: Node = player.get(&"weapons") if player != null else null
	var vm: Node = player.get(&"view_model") if player != null else null
	if weapons == null:
		return queue
	var all: Array = []
	for list_name in [&"loadout", &"catalog"]:
		for data in weapons.get(list_name):
			if data != null and not all.has(data):
				all.append(data)
	# View-model weapons with the same z-clip material copies the hands use (shared static cache),
	# in a row in front of the prewarm camera; world-scale pickup pads (pad, glow, world materials)
	# in a second row behind them.
	var index := 0
	for data in all:
		var scene: PackedScene = data.get(&"model_scene")
		if scene == null:
			continue
		var model := scene.instantiate() as Node3D
		model.process_mode = Node.PROCESS_MODE_DISABLED
		parent.add_child(model)
		model.global_position = spot + Vector3(-2.4 + float(index % 7) * 0.8, 0.9 + float(index / 7) * 0.5, 0.6)
		if vm != null and vm.has_method(&"_apply_view_materials"):
			vm.call(&"_apply_view_materials", model)
		temp.append(model)
		index += 1
	var pads: Node = parent.get_node_or_null("Arsenal")
	if pads != null:
		var seen: Array[String] = []
		index = 0
		for pad in pads.get_children():
			var path := String(pad.scene_file_path)
			if path.is_empty() or seen.has(path):
				continue
			seen.append(path)
			var copy := (load(path) as PackedScene).instantiate() as Node3D
			copy.process_mode = Node.PROCESS_MODE_DISABLED
			parent.add_child(copy)
			copy.global_position = spot + Vector3(-3.0 + float(index % 6) * 1.2, 0.0, -1.2 - float(index / 6) * 0.9)
			temp.append(copy)
			index += 1
	# Projectiles in flight (plasma bolt, rocket, grenade): drawn in place, never simulated.
	index = 0
	for data in all:
		var proj: PackedScene = data.get(&"projectile_scene")
		if proj == null:
			continue
		var bolt := proj.instantiate() as Node3D
		bolt.process_mode = Node.PROCESS_MODE_DISABLED
		parent.add_child(bolt)
		bolt.global_position = spot + Vector3(-1.0 + float(index) * 1.0, 1.6, 0.2)
		temp.append(bolt)
		index += 1
	if director == null:
		return queue
	# Tracers and the rail beam (ArsenalFX listens to WeaponSystem signals, not the bus).
	var arsenal_fx: Node = director.get_node_or_null("ArsenalFX")
	if arsenal_fx != null and arsenal_fx.has_method(&"play_beam"):
		var styles: Dictionary = arsenal_fx.get(&"beam_styles")
		var row := 0
		for weapon_id in styles:
			arsenal_fx.call(&"play_beam", weapon_id, spot + Vector3(-2.0, 1.1 + 0.15 * row, 0.8), spot + Vector3(2.0, 1.1 + 0.15 * row, -1.5))
			row += 1
		arsenal_fx.call(&"play_sparks", spot + Vector3(0.5, 0.8, 0.0), Vector3.UP, Color(1.0, 0.35, 0.1), 1.0)
	# Overkill kill: gib burst, mist and chunks (rocket, double barrel and rail kills burst bodies).
	var hit_script: Script = load("res://game/core/hit_info.gd") as Script
	var target: Node3D = null
	for node in temp:
		if node.has_method(&"is_alive"):
			target = node as Node3D
			break
	if target != null:
		var burst: Object = hit_script.new()
		burst.set(&"target", target)
		burst.set(&"position", spot + Vector3(0.8, 1.2, 0))
		burst.set(&"direction", Vector3.FORWARD)
		burst.set(&"weapon_id", &"explosion")
		burst.set(&"killed", true)
		burst.set(&"overkill", true)
		burst.set(&"tier", 4)
		burst.set(&"distance", -1.0)
		director.call(&"prewarm_event", &"enemy_killed", [target, burst])
		# Weak-point (head) stars and a plain gun kill: the first revolver / rail head shot drew the
		# weak-point star variant and the tier-3 gun kill spray (D39-ARSENAL probe: 59-78 ms).
		for tier in [1, 2]:
			var weak: Object = hit_script.new()
			weak.set(&"target", target)
			weak.set(&"position", spot + Vector3(0.8, 1.6, 0))
			weak.set(&"direction", Vector3.FORWARD)
			weak.set(&"normal", Vector3.BACK)
			weak.set(&"weapon_id", &"revolver")
			weak.set(&"is_weakpoint", true)
			weak.set(&"tier", tier)
			director.call(&"prewarm_event", &"hit_landed", [weak])
		var gun_kill: Object = hit_script.new()
		gun_kill.set(&"target", target)
		gun_kill.set(&"position", spot + Vector3(0.8, 1.6, 0))
		gun_kill.set(&"direction", Vector3.FORWARD)
		gun_kill.set(&"weapon_id", &"revolver")
		gun_kill.set(&"is_weakpoint", true)
		gun_kill.set(&"killed", true)
		gun_kill.set(&"tier", 3)
		gun_kill.set(&"distance", -1.0)
		director.call(&"prewarm_event", &"enemy_killed", [target, gun_kill])
	# Muzzle flash / shell / smoke per weapon profile, then pellet and melee surface impacts.
	var muzzle := Transform3D(Basis(), spot + Vector3(0, 1.3, 1.2))
	var wall: Node = temp[1] if temp.size() > 1 else null
	for data in all:
		var weapon_id: StringName = data.get(&"id")
		if not prewarm_weapon_ids.has(weapon_id):
			queue.append([&"weapon_fired", [weapon_id, muzzle]])
	for weapon_id in [&"mp133", &"axe", &"plasma"]:
		queue.append([&"surface_hit", [spot + Vector3(0.6, 1.4, -2.4), Vector3.BACK, weapon_id, wall]])
	prewarmed.append(&"arsenal")
	return queue


## Draw each full-screen / screen-edge overlay material once at near-zero alpha while the intro
## owns the screen, then restore it. These canvas shaders otherwise compile on the first close kill
## (V2-BASE re-run: ~105 ms frame 0.3 s after the first kill).
func _prewarm_overlays() -> void:
	var rects: Array[CanvasItem] = []
	for path in [^"EffectsDirector/Gore/ScreenSplash", ^"EffectsDirector/ShotPunch", ^"EffectsDirector/DamageScreen"]:
		var holder: Node = null
		for root_child in get_tree().get_nodes_in_group(&"effects_director"):
			holder = (root_child as Node).get_node_or_null(String(path).trim_prefix("EffectsDirector/"))
			if holder != null:
				break
		if holder == null:
			continue
		for child in holder.get_children():
			if child is CanvasItem and (child as CanvasItem).material != null:
				rects.append(child as CanvasItem)
	var restore: Array = []
	# DamageScreen / ShotPunch hide their rect in _process when idle (before it is drawn); pause
	# their processing for the warm frames. Their shader parameters are idle (no visible effect).
	var paused_nodes: Array = []
	var seen: Array[Node] = []
	for item in rects:
		var owner_node: Node = item.get_parent()
		if owner_node != null and not seen.has(owner_node):
			seen.append(owner_node)
			paused_nodes.append([owner_node, owner_node.process_mode])
	for item in rects:
		restore.append([item, item.visible, item.self_modulate])
		item.self_modulate = Color(1, 1, 1, 0.004)
		item.visible = true
	for entry in paused_nodes:
		(entry[0] as Node).process_mode = Node.PROCESS_MODE_DISABLED
	if not rects.is_empty():
		prewarmed.append(&"overlays")
	for i in 3:
		await get_tree().process_frame
	for entry in paused_nodes:
		if is_instance_valid(entry[0]):
			(entry[0] as Node).process_mode = entry[1]
	for entry in restore:
		var item: CanvasItem = entry[0]
		if is_instance_valid(item):
			item.visible = bool(entry[1])
			item.self_modulate = entry[2]


## D-43: start the fullscreen CG over the running 3D shot. Missing clip -> the 3D shot remains
## the visible intro (the authored fallback); the game root still waits for `finished` as before.
func _start_cutscene() -> void:
	if intro_cg_path.is_empty():
		return
	if _cg == null or not is_instance_valid(_cg):
		_cg = get_node_or_null(^"CutscenePlayer")
	if _cg == null or not bool(_cg.call(&"has_video", intro_cg_path)):
		return
	if not _cg.is_connected(&"finished", _on_cutscene_finished):
		_cg.connect(&"finished", _on_cutscene_finished)
	_cg_active = true
	if not bool(_cg.call(&"play", intro_cg_path, cutscene_skip_enabled)):
		_cg_active = false


func _on_cutscene_finished(cg_skipped: bool) -> void:
	_cg_active = false
	_finish(cg_skipped)


## True when the intro CG exists in this build (checks and the fallback decision).
func cg_available() -> bool:
	if _cg == null or not is_instance_valid(_cg):
		_cg = get_node_or_null(^"CutscenePlayer")
	return _cg != null and bool(_cg.call(&"has_video", intro_cg_path))


## The child CutscenePlayer while the intro owns it (checks).
func cutscene_player() -> Node:
	return _cg


func skip() -> void:
	if not active:
		return
	if _cg_active and _cg != null and is_instance_valid(_cg) and cutscene_skip_enabled:
		_cg.call(&"skip")
	else:
		_finish(true)


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	var pressed: bool = (event is InputEventKey and event.pressed and not event.echo) \
			or (event is InputEventMouseButton and event.pressed) \
			or (event is InputEventScreenTouch and event.pressed)
	if pressed:
		get_viewport().set_input_as_handled()
		_finish(true)


func _process(delta: float) -> void:
	if not active:
		return
	_t += delta
	# The marine is not under player control during the shot (any input source).
	if _player != null:
		var intent: Object = _player.get(&"intent")
		if intent != null:
			intent.call(&"clear")
	var walk_end := maxf(duration - push_time, 0.1)
	if _marine != null:
		var end := global_position
		_marine.global_position = _marine_start.lerp(end, clampf(_t / walk_end, 0.0, 1.0))
	if _t >= walk_end and _fp_camera != null:
		if not _pushing:
			# Cut behind the helmet, then push into the eye.
			_pushing = true
			_start_cam = push_from.global_transform
		var k := clampf((_t - walk_end) / maxf(push_time, 0.01), 0.0, 1.0)
		k = k * k * (3.0 - 2.0 * k)
		camera.global_transform = _start_cam.interpolate_with(_fp_camera.global_transform, k)
		camera.fov = lerpf(55.0, _fp_camera.fov, k)
		if _marine != null and k > 0.55:
			_marine.visible = false
	if _t >= duration:
		if _cg_active:
			# The CG is the visible shot: hold the authored camera/pose until it ends or is skipped.
			_t = duration
		else:
			_finish(false)


func _finish(skipped: bool) -> void:
	if _cg_active and _cg != null and is_instance_valid(_cg):
		_cg.call(&"stop")
	_cg_active = false
	active = false
	set_process(false)
	set_process_unhandled_input(false)
	camera.current = false
	if _front_cam != Transform3D():
		camera.global_transform = _front_cam
	camera.fov = 55.0
	if _fp_camera != null:
		_fp_camera.current = true
	if _marine != null:
		_marine.visible = false
	finished.emit(skipped)
