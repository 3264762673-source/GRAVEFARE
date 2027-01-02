extends Node3D
## First-use prewarm for the M4 monsters (performance.md 加载实测; same idea as intro_shot.gd's
## offscreen prewarm): after the load stager has revealed the level, one monster scene per frame is
## instanced (processing disabled) at an offscreen spot below the level and drawn by this node's
## SubViewport camera, with its hit-flash overlay on, so the first real spawn in a furnace room does
## not compile materials mid-fight. Everything is freed once all kinds have been drawn.

## Scene paths (loaded one per frame, so entering the level does not load them synchronously).
@export var scene_paths: PackedStringArray
## Offscreen spot relative to this node (below the level, outside every player view).
@export var spot_offset: Vector3 = Vector3(0, -40, 0)
@export var hold_frames: int = 3

## D40-CHAIN: shared presentation scenes first drawn mid-fight (104-171 ms frames in the M4 hold):
## the enemy defence glow (lazily instanced by Enemy._glow() on the first telegraph / finisher
## marker) and the D40-FX one-shot effects. Held for the level and drawn once here.
const GLOW_PATH := "res://game/v2/combat/TelegraphGlow.tscn"
const FX_PATHS: Array[String] = [
	"res://effects/v2_defence/ParryBurst.tscn",
	"res://effects/v2_defence/TelegraphFlare.tscn",
	"res://effects/v2_defence/GloryMist.tscn",
	"res://effects/v2_defence/AcidSplash.tscn",
	"res://effects/v2_defence/BloaterCoreGlow.tscn",
	"res://effects/v2_defence/WingedStreak.tscn",
]

var done: bool = false
var drawn: Array[StringName] = []
## D40-CHAIN: the loaded PackedScenes stay referenced for this node's lifetime (the level). Before,
## the drawn instances were freed and nothing held the scene, so the resource unloaded and the first
## real spawn re-parsed the monster scene and its GLB (146 / 189 ms frames in the M4 hold).
var held: Array[PackedScene] = []
var _queue: Array[String] = []
var _spawned: Array[Node3D] = []
var _hold: int = 0
var _delay_left: float = -1.0

@onready var _view: SubViewport = $View
@onready var _camera: Camera3D = $View/Camera
@onready var _light: OmniLight3D = $Light


func _ready() -> void:
	set_process(false)
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_light.visible = false


func begin() -> void:
	_queue.clear()
	for path in scene_paths:
		if ResourceLoader.exists(path):
			_queue.append(path)
	for path in FX_PATHS:
		if ResourceLoader.exists(path):
			_queue.append(path)
	if ResourceLoader.exists(GLOW_PATH):
		held.append(load(GLOW_PATH) as PackedScene)
	drawn.clear()
	done = _queue.is_empty()
	if done:
		return
	var spot := global_position + spot_offset
	(
			_camera.global_transform
	) = Transform3D(
			Basis(),
			spot + Vector3(0, 1.4, 4.0)
	).looking_at(spot + Vector3(0, 1.0, 0), Vector3.UP)
	_camera.current = true
	_light.global_position = spot + Vector3(0, 2.5, 2.0)
	_light.visible = true
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_hold = hold_frames
	set_process(true)


func _process(delta: float) -> void:
	if _delay_left > 0.0:
		_delay_left -= delta
		if _delay_left <= 0.0:
			_delay_left = -1.0
			begin()
		return
	if not _queue.is_empty():
		var film := get_tree().get_first_node_in_group(&"transit_load_budget")
		if film != null and not film.take_load_slice():
			return
		var path: String = _queue.pop_front()
		var scene := load(path) as PackedScene
		held.append(scene)
		var node := scene.instantiate() as Node3D
		var is_fx := FX_PATHS.has(path)
		# Effects run (particles must simulate to be drawn) and free themselves; monsters stay frozen.
		node.process_mode = Node.PROCESS_MODE_INHERIT if is_fx else Node.PROCESS_MODE_DISABLED
		add_child(node)
		if node is RigidBody3D:
			(node as RigidBody3D).freeze = true
		(
				node.global_position
		) = global_position + spot_offset + Vector3(float(_spawned.size() % 3 - 1) * 1.2, 0, 0)
		if node.has_method(&"flash"):
			node.call(&"flash", 60.0)
		if node.has_method(&"_glow"):
			# Defence glow ring + light + finisher marker, shown directly (no enemy_cue: no hints,
			# voices or HUD reactions to a prewarm stand-in).
			var glow: Node = node.call(&"_glow")
			glow.call(&"show_telegraph", &"parry")
			glow.call(&"set_vulnerable", true)
			glow.call(&"set_marker", true)
		if is_fx:
			if path.ends_with("BloaterCoreGlow.tscn"):
				node.call(&"play", 0.5)
			elif path.ends_with("WingedStreak.tscn"):
				node.call(&"play", self)
			else:
				node.call(&"play", &"parried")
		else:
			_spawned.append(node)
		drawn.append(StringName(path.get_file().get_basename()))
		return
	_hold -= 1
	if _hold > 0:
		return
	for node in _spawned:
		if is_instance_valid(node):
			node.queue_free()
	_spawned.clear()
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_light.visible = false
	done = true


## D40-CHAIN: offscreen first-use prewarm for a level that has no MonsterPrewarm node in its scene:
## instances FoundryPrewarm.tscn under `level`, starts it after `delay` seconds (after the level's
## own load staging) and keeps it (and so the loaded scenes) until the level is freed.
static func run_for(level: Node, paths: PackedStringArray, delay: float) -> Node:
	if level == null or not level.is_inside_tree():
		return null
	var node := (load("res://game/v2/foundry/FoundryPrewarm.tscn") as PackedScene).instantiate()
	node.name = "RuntimeMonsterPrewarm"
	node.set(&"scene_paths", paths)
	level.add_child(node)
	node.call(&"begin_after", delay)
	return node


## Start after `delay` seconds of unpaused play (frame countdown: no pending timer or coroutine is
## left behind if the level is freed or the tree pauses first).
func begin_after(delay: float) -> void:
	_delay_left = maxf(delay, 0.001)
	set_process(true)
	set_process(false)
