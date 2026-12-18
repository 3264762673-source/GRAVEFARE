extends Node
## D40-FX: presentation for the V2 defence, finishers, elites and D-40b monsters
## (docs/design_v2.md §16.2, §16.5, §17, §18.4). Subscribes only: EffectsDirector handlers for
## enemy_cue / execution_started / execution_finished / explosion / enemy_attack, plus the
## marine's zeal_active_changed signal. Never writes gameplay state; slow motion stays owned by
## FpsPlayer / FeedbackDirector (this module only draws over it).
##
## Layers (each a scene under effects/v2_defence/, spawned through EffectsDirector.spawn_world):
## - ParryBurst: white-blue metal spark fan + bright core flash + expanding shock ring;
## - BlockSpark: smaller warm sparks + dull flash; GuardBreak: red-orange sparks;
## - DodgeEdge (screen): cyan edge afterimage while slow motion runs after a perfect dodge;
## - ZealEdge (screen): faint red edge while zeal is active;
## - TelegraphFlare: a short star flare at the claw / weapon on telegraph_parry / unblockable;
## - GloryMist: dark-red mist puff and droplets on the glory-kill contact (gore keeps the gibs);
## - AcidSplash, BloaterGlow (Core attachment), WingedStreak (dive trail).
## The V2 HUD is hidden while a FinisherStage cinematic plays and the stage is brightened.

const PARRY_SCENE := preload("res://effects/v2_defence/ParryBurst.tscn")
const FLARE_SCENE := preload("res://effects/v2_defence/TelegraphFlare.tscn")
const MIST_SCENE := preload("res://effects/v2_defence/GloryMist.tscn")
const ACID_SCENE := preload("res://effects/v2_defence/AcidSplash.tscn")
const CORE_SCENE := preload("res://effects/v2_defence/BloaterCoreGlow.tscn")
const STREAK_SCENE := preload("res://effects/v2_defence/WingedStreak.tscn")
const BOSS_GLOW_SCENE := preload("res://effects/v2_defence/BossBackGlow.tscn")
## Existing red ground warning (D40-ELITE presentation scene; instanced, not modified).
const WARNING_PATH := "res://game/v2/enemies/XenoBruteWarning.tscn"
const ACID_PATH := "res://game/v2/enemies/XenoAcid.tscn"
## D40-DEFENCE basic spark (spawned by FpsPlayer and FinisherStage): replaced by ParryBurst.
const BASIC_SPARK_PATH := "res://game/v2/combat/DefenceSpark.tscn"

## Audio cue ids played through AudioDirector.play_cue (existing library entries).
@export var parry_cue: StringName = &"axe_hit"
@export var block_cue: StringName = &"kick_hit"
@export var break_cue: StringName = &"melee_crack"
@export var glory_cue: StringName = &"saw_bite"
@export var telegraph_parry_cue: StringName = &"calibrate_laser_step"
@export var telegraph_red_cue: StringName = &"overclock_end"
@export var acid_cue: StringName = &"plasma_hit"
@export var swell_cue: StringName = &"overclock_start"
@export var dive_cue: StringName = &"laseraxe_swing"
@export var zeal_cue: StringName = &"overclock_start"
## Finisher stage: extra light energy added to the stage camera environment during the cinematic.
@export var finisher_fill_energy: float = 3.0
@export var finisher_fill_range: float = 9.0
## M3 gun full-screen flash: drawn below the HUD (CanvasLayer layer) at this opacity. Same values
## as build_v2_bastion.gd writes after a rebuild; applied at runtime so unrebuilt scenes match.
@export var gun_flash_layer: int = 0
@export var gun_flash_opacity: float = 0.5
## Telegraph flares are skipped when this many are already alive (30-xeno swarms).
@export var max_flares: int = 6

## Presentation records for checks: event name -> count handled.
var handled: Dictionary = {}
## Live nodes spawned by this module (checks verify cleanup).
var live: Array = []

var _director: Node
var _player: Node
var _hud_layer: CanvasLayer
var _stage_light: OmniLight3D
## D54-VFX: live bloater rings waiting for their blast: [{"warning": Node3D, "enemy": Node3D}].
var _bloater_rings: Array[Dictionary] = []

@onready var dodge_edge: CanvasItem = $ScreenLayer/DodgeEdge
@onready var zeal_edge: CanvasItem = $ScreenLayer/ZealEdge


func _ready() -> void:
	add_to_group(&"v2_defence_fx")
	_director = get_tree().get_first_node_in_group(&"effects_director")
	if _director == null:
		_director = get_parent()
	if _director != null and _director.has_method(&"register_handler"):
		_director.call(&"register_handler", &"enemy_cue", _on_enemy_cue)
		_director.call(&"register_handler", &"execution_started", _on_execution_started)
		_director.call(&"register_handler", &"execution_finished", _on_execution_finished)
		_director.call(&"register_handler", &"enemy_attack", _on_enemy_attack)
		_director.call(&"register_handler", &"enemy_state_changed", _on_enemy_state_changed)
		_director.call(&"register_handler", &"level_started", _on_level_started)
		_director.call(&"register_handler", &"explosion", _on_explosion)
		if _director.has_signal(&"cleared"):
			_director.connect(&"cleared", _clear_live)
	get_tree().node_added.connect(_on_node_added)
	dodge_edge.visible = false
	zeal_edge.visible = false


func _exit_tree() -> void:
	if (
			_director != null
			and is_instance_valid(_director)
			and _director.has_method(&"unregister_owner")
	):
		_director.call(&"unregister_owner", self)
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
	_restore_hud()


func _count(event: StringName) -> void:
	handled[event] = int(handled.get(event, 0)) + 1


# ---------- event handlers ----------


func _on_enemy_cue(enemy: Node3D, cue: StringName) -> void:
	if enemy == null or not is_instance_valid(enemy) or not enemy.is_inside_tree():
		return
	_count(cue)
	match cue:
		&"parried":
			_play(parry_cue, enemy.global_position, 2.0, 0.85)
		&"blocked":
			_play(block_cue, enemy.global_position, 0.0, 0.8)
		&"dodged":
			pass
		&"perfect_dodge":
			_start_dodge_edge()
		&"telegraph_parry", &"telegraph_unblockable":
			_flare(enemy, cue == &"telegraph_parry")
			_play(
					telegraph_parry_cue if cue == &"telegraph_parry" else telegraph_red_cue,
					enemy.global_position,
					-2.0,
					1.4 if cue == &"telegraph_parry" else 0.6
			)
		&"bloater_swell":
			_bloater_glow(enemy)
			_bloater_ring(enemy)
			_play(swell_cue, enemy.global_position, -3.0, 1.6)
		&"winged_grounded", &"winged_parried":
			pass


func _on_enemy_attack(enemy: Node3D, attack_id: StringName) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	match attack_id:
		&"winged_dive":
			_count(&"winged_grab")


## The winged xeno's dive starts when it enters `lunge` (no dedicated cue).
func _on_enemy_state_changed(enemy: Node3D, state: StringName) -> void:
	if state == &"lunge" and enemy != null and is_instance_valid(enemy) and &"flight" in enemy:
		dive_streak(enemy)


## Acid globs and boss brutes have no presentation event: watch them enter the tree.
func _on_node_added(node: Node) -> void:
	if node.scene_file_path == BASIC_SPARK_PATH:
		# Position and kind are set right after add_child: replace it at the end of the frame.
		_replace_spark.call_deferred(node)
	elif node is CanvasLayer and node.name == &"FlashLayer":
		_tame_gun_flash.call_deferred(node)
	elif node is Area3D:
		# The opening prewarm adds disabled stand-ins. Disposing one must
		# never spawn a splash or play an impact over the first line.
		if node.scene_file_path == ACID_PATH and node.process_mode != Node.PROCESS_MODE_DISABLED:
			node.tree_exiting.connect(_on_acid_exiting.bind(node), CONNECT_ONE_SHOT)
	elif node is CharacterBody3D and &"boss" in node:
		_attach_boss_glow.call_deferred(node)


func _on_acid_exiting(acid: Node) -> void:
	# Teardown can remove this module (or its world root) before the acid's own exit signal
	# arrives; spawning/looking up audio then would touch a null tree. Skip the splash.
	if not is_inside_tree() or get_tree() == null:
		return
	# Expired in flight (lifetime) leaves no splash; a hit frees it early.
	if not is_instance_valid(acid) or not (acid is Node3D):
		return
	if float(acid.get(&"_age")) >= float(acid.get(&"lifetime")) - 0.02:
		return
	# Snapshot before the acid leaves the tree; the splash itself must not re-read it.
	if not (acid as Node3D).is_inside_tree():
		return
	var at: Vector3 = (acid as Node3D).global_position
	var dir: Vector3 = acid.get(&"direction")
	acid_splash(at, -dir)


func _attach_boss_glow(node: Node) -> void:
	if (
			not is_instance_valid(node)
			or not bool(node.get(&"boss"))
			or node.has_node(^"D40BossBackGlow")
	):
		return
	var glow := BOSS_GLOW_SCENE.instantiate() as Node3D
	glow.name = "D40BossBackGlow"
	node.add_child(glow)
	var k: float = float(node.get(&"model_scale")) if &"model_scale" in node else 1.0
	glow.scale = Vector3.ONE * k
	_count(&"boss_glow")


func _tame_gun_flash(layer: Node) -> void:
	if not is_instance_valid(layer):
		return
	var flash := layer.get_node_or_null(^"Flash") as CanvasItem
	if flash == null:
		return
	(layer as CanvasLayer).layer = gun_flash_layer
	flash.modulate = Color(1, 1, 1, gun_flash_opacity)
	_count(&"gun_flash_tamed")


func _on_execution_started(enemy: Node3D) -> void:
	_count(&"execution_started")
	var player := _find_player()
	if player == null or enemy == null or not is_instance_valid(enemy):
		return
	var kind: StringName = player.get(&"execution_kind")
	if kind == &"glory":
		_glory_contact.call_deferred(enemy, float(player.get(&"_execution_total")) * 0.55)
	elif kind == &"cinematic":
		_begin_cinematic.call_deferred()


func _on_execution_finished(_enemy: Node3D) -> void:
	_count(&"execution_finished")
	_restore_hud()
	if _stage_light != null and is_instance_valid(_stage_light):
		_stage_light.queue_free()
	_stage_light = null


func _on_level_started(_level_id: StringName, _chapter: int) -> void:
	_bloater_rings.clear()
	_stop_dodge_edge()
	_set_zeal(false)
	_restore_hud()
	_connect_player()


# ---------- layers ----------

## Swap the basic DefenceSpark for the full ParryBurst (same spot and kind); on a FinisherStage
## contact also add the blood mist and the guard-break / block / parry sounds stay with the cue.
func _replace_spark(spark: Node) -> void:
	if not is_instance_valid(spark) or not (spark is Node3D) or not spark.is_inside_tree():
		return
	var kind: StringName = spark.get(&"kind") if &"kind" in spark else &"parried"
	var at := (spark as Node3D).global_position
	var stage := spark.get_parent()
	var in_stage := stage != null and &"contacts" in stage
	spark.queue_free()
	burst_at(at, kind)
	if kind == &"guard_break":
		_play(break_cue, at, 0.0, 0.7)
	if in_stage:
		_count(&"cinematic_contact")
		var mist := _spawn(MIST_SCENE, Transform3D(Basis.IDENTITY, at))
		if mist != null:
			mist.call(&"play")
		_play(glory_cue, at, 3.0, 0.75)


## One ParryBurst at `at` facing the current camera; kind = parried / blocked / guard_break.
func burst_at(at: Vector3, kind: StringName) -> Node3D:
	_count(StringName("burst_" + String(kind)))
	var cam := get_viewport().get_camera_3d()
	var facing := (cam.global_position - at).normalized() if cam != null else Vector3.BACK
	if absf(facing.dot(Vector3.UP)) > 0.98:
		facing = Vector3.BACK
	var node := _spawn(PARRY_SCENE, Transform3D(Basis.looking_at(-facing, Vector3.UP), at))
	if node != null:
		node.call(&"play", kind)
	return node


func _flare(enemy: Node3D, blue: bool) -> void:
	if _alive_of(FLARE_SCENE) >= max_flares:
		return
	var height: float = float(enemy.get(&"glow_height")) if &"glow_height" in enemy else 1.0
	var at := enemy.global_position + Vector3(0, height + 0.3, 0) - enemy.global_basis.z * 0.45
	var node := _spawn(FLARE_SCENE, Transform3D(Basis.IDENTITY, at))
	if node != null:
		node.call(&"play", &"blue" if blue else &"red", enemy)
		_count(&"flare_blue" if blue else &"flare_red")


func _glory_contact(enemy: Node3D, delay: float) -> void:
	await get_tree().create_timer(maxf(delay, 0.05), false, false, true).timeout
	if enemy == null or not is_instance_valid(enemy):
		return
	var at: Vector3 = (
			enemy.call(&"aim_point") if enemy.has_method(&"aim_point")
			else enemy.global_position + Vector3.UP
	)
	var node := _spawn(MIST_SCENE, Transform3D(Basis.IDENTITY, at))
	if node != null:
		node.call(&"play")
	_count(&"glory_contact")
	_play(glory_cue, at, 2.0, 0.9)


func _bloater_glow(enemy: Node3D) -> void:
	var core := enemy.find_child("Core", true, false) as Node3D
	var parent: Node3D = core if core != null else enemy
	var glow := CORE_SCENE.instantiate() as Node3D
	parent.add_child(glow)
	live.append(glow)
	glow.call(&"play", float(enemy.get(&"swell_time")) if &"swell_time" in enemy else 0.8)


## Red ground circle of the real blast radius for the swell (reuses the elite warning scene).
func _bloater_ring(enemy: Node3D) -> void:
	if not ResourceLoader.exists(WARNING_PATH):
		return
	var seconds: float = float(enemy.get(&"swell_time")) if &"swell_time" in enemy else 0.8
	var radius: float = float(enemy.get(&"blast_radius")) if &"blast_radius" in enemy else 3.5
	var warning := (load(WARNING_PATH) as PackedScene).instantiate() as Node3D
	var parent: Node = enemy.get_parent()
	parent.add_child(warning)
	live.append(warning)
	warning.call(&"show_circle", enemy, radius, seconds)
	# D54-VFX: the circle ends with the blast itself (explosion event within the radius), not on a
	# fixed timer, so the warning and the damage resolve on the same frame.
	_bloater_rings.append({"warning": warning, "enemy": enemy})
	# D40-LEAK: bound to the warning itself, not a lambda capturing it. A warning freed early
	# (room cleared, level unloaded) drops this connection with it, so the timer never calls into
	# a freed capture ("Lambda capture at index 0 was freed").
	get_tree().create_timer(seconds + 1.2, false).timeout.connect(warning.queue_free)


## D54-VFX: hides the bloater ring whose owner just burst (CombatEvents.explosion).
func _on_explosion(position: Vector3, _radius: float) -> void:
	var kept: Array[Dictionary] = []
	for entry: Dictionary in _bloater_rings:
		var warning: Variant = entry["warning"]
		if warning == null or not is_instance_valid(warning):
			continue
		var enemy: Variant = entry["enemy"]
		var at: Vector3 = (warning as Node3D).global_position
		if enemy != null and is_instance_valid(enemy):
			at = (enemy as Node3D).global_position
		if at.distance_to(position) <= 1.5:
			(warning as Node).call(&"hide_warning")
		else:
			kept.append(entry)
	_bloater_rings = kept


## Acid glob splash (called by AcidWatcher; the glob itself has no event).
func acid_splash(at: Vector3, normal: Vector3) -> void:
	# Level teardown can call this from a tree_exiting callback after this module left the tree.
	if not is_inside_tree() or get_tree() == null:
		return
	_count(&"acid_splash")
	var up := normal.normalized() if normal.length() > 0.01 else Vector3.UP
	var side := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD).normalized()
	var node := _spawn(ACID_SCENE, Transform3D(Basis(side, up, side.cross(up)), at))
	if node != null:
		if node.is_inside_tree():
			node.call(&"play")
		else:
			node.queue_free()
	_play(acid_cue, at, -4.0, 0.7)


## Winged dive streak (called by DiveWatcher when a winged xeno enters its dive).
func dive_streak(enemy: Node3D) -> void:
	_count(&"winged_dive")
	var node := STREAK_SCENE.instantiate() as Node3D
	enemy.add_child(node)
	live.append(node)
	node.call(&"play", enemy)
	_play(dive_cue, enemy.global_position, 0.0, 0.7)


# ---------- screen edges ----------


func _start_dodge_edge() -> void:
	dodge_edge.visible = true
	dodge_edge.set(&"modulate", Color(1, 1, 1, 1))
	set_process(true)


func _stop_dodge_edge() -> void:
	dodge_edge.visible = false


func _set_zeal(active: bool) -> void:
	zeal_edge.visible = active
	if active:
		_count(&"zeal_start")
		var player := _find_player()
		_play(zeal_cue, player.global_position if player != null else Vector3.ZERO, -2.0, 0.7)


func _process(_delta: float) -> void:
	if dodge_edge.visible:
		var player := _find_player()
		var slow := player != null and bool(player.get(&"defence_slowmo_active"))
		if not slow:
			var a: float = (dodge_edge.get(&"modulate") as Color).a - _real_delta() * 4.0
			dodge_edge.set(&"modulate", Color(1, 1, 1, maxf(a, 0.0)))
			if a <= 0.0:
				_stop_dodge_edge()
	if zeal_edge.visible:
		var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.006)
		zeal_edge.set(&"modulate", Color(1, 1, 1, pulse))
	if not dodge_edge.visible and not zeal_edge.visible:
		set_process(false)


func _real_delta() -> float:
	return get_process_delta_time() / maxf(Engine.time_scale, 0.05)


# ---------- finisher stage ----------


func _begin_cinematic() -> void:
	var player := _find_player()
	if player == null:
		return
	var stage: Node = player.get(&"_execution_stage")
	if stage == null or not is_instance_valid(stage):
		return
	_count(&"cinematic")
	_hide_hud()
	if stage.has_signal(&"steel_passed"):
		stage.connect(&"steel_passed", _steel_passed)
	var target: Node3D = player.get(&"execution_target")
	_stage_light = OmniLight3D.new()
	_stage_light.name = "D40FxFinisherFill"
	_stage_light.light_color = Color(1.0, 0.9, 0.78)
	_stage_light.light_energy = finisher_fill_energy
	_stage_light.omni_range = finisher_fill_range
	_stage_light.shadow_enabled = false
	stage.add_child(_stage_light)
	var center: Vector3 = (
			target.global_position if target != null and is_instance_valid(target)
			else player.global_position
	)
	_stage_light.global_position = center.lerp(player.global_position, 0.5) + Vector3(0, 2.6, 0)


## An outstretched swing can clear the rising armour. Keep its audio beat
## without creating a hit flash or blood spray in empty space.
func _steel_passed(at: Vector3) -> void:
	_play(glory_cue, at, -2.0, 0.9)


func _hide_hud() -> void:
	var player := _find_player()
	var host: Node = player.get_parent() if player != null else null
	var layer := host.get_node_or_null(^"HudLayer") as CanvasLayer if host != null else null
	if layer == null or not layer.visible:
		return
	layer.visible = false
	_hud_layer = layer


func _restore_hud() -> void:
	if _hud_layer != null and is_instance_valid(_hud_layer):
		_hud_layer.visible = true
	_hud_layer = null


func hud_hidden() -> bool:
	return _hud_layer != null


## Draw every effect scene once at `xform` (in front of the camera, during a loading cover) so
## their materials compile before the first parry / kill. Frees them after `frames` frames.
func prewarm_at(xform: Transform3D, frames: int = 3) -> void:
	var nodes: Array[Node3D] = []
	for scene: PackedScene in [PARRY_SCENE, FLARE_SCENE, MIST_SCENE, ACID_SCENE]:
		var node := _spawn(scene, xform)
		if node != null:
			node.call(&"play", &"parried")
			nodes.append(node)
	for scene: PackedScene in [CORE_SCENE, STREAK_SCENE, BOSS_GLOW_SCENE]:
		var node := scene.instantiate() as Node3D
		add_child(node)
		node.global_transform = xform
		nodes.append(node)
	# D54-VFX: the finisher outline overlay compiles on first use; draw it once on a small mesh.
	var outline_probe := MeshInstance3D.new()
	outline_probe.mesh = SphereMesh.new()
	outline_probe.material_overlay = load("res://effects/d54/materials/finisher_outline.tres") as Material
	add_child(outline_probe)
	outline_probe.global_transform = xform
	nodes.append(outline_probe)
	dodge_edge.visible = true
	zeal_edge.visible = true
	for i in frames:
		await get_tree().process_frame
	for node in nodes:
		if is_instance_valid(node):
			node.queue_free()
	dodge_edge.visible = false
	zeal_edge.visible = false
	_count(&"prewarm")


# ---------- helpers ----------


func _spawn(scene: PackedScene, xform: Transform3D) -> Node3D:
	# A removed module has no tree to add children into; the node would sit outside the tree
	# and `play()` (CPUParticles3D.restart) would error.
	if not is_inside_tree() or get_tree() == null:
		return null
	var node: Node3D = null
	if _director != null and _director.has_method(&"spawn_world"):
		node = _director.call(&"spawn_world", scene, xform, true) as Node3D
	else:
		node = scene.instantiate() as Node3D
		add_child(node)
		node.global_transform = xform
	if node != null:
		live.append(node)
	return node


func _alive_of(scene: PackedScene) -> int:
	_purge()
	var n: int = 0
	for node: Variant in live:
		if (node as Node).scene_file_path == scene.resource_path:
			n += 1
	return n


func _purge() -> void:
	var kept: Array = []
	for node: Variant in live:
		if is_instance_valid(node):
			kept.append(node)
	live = kept


## Spawned nodes still alive (checks).
func live_count() -> int:
	_purge()
	return live.size()


func _clear_live() -> void:
	for node: Variant in live:
		if is_instance_valid(node):
			(node as Node).queue_free()
	live.clear()
	_stop_dodge_edge()
	_set_zeal(false)


func _play(cue: StringName, at: Vector3, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	# A tree_exiting callback can fire after this module left the tree (level teardown).
	if not is_inside_tree():
		return
	var tree := get_tree()
	if tree == null:
		return
	var audio := tree.get_first_node_in_group(&"audio_director")
	if audio != null and audio.has_method(&"has_cue") and bool(audio.call(&"has_cue", cue)):
		audio.call(&"play_cue", cue, at, volume_db, pitch)


func _find_player() -> Node3D:
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group(&"player")
		_connect_player()
	return _player as Node3D


func _connect_player() -> void:
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group(&"player")
	if (
			_player != null
			and _player.has_signal(&"zeal_active_changed")
			and not _player.is_connected(&"zeal_active_changed", _set_zeal)
	):
		_player.connect(&"zeal_active_changed", _set_zeal)
