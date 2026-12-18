extends Node
## Spreads the first-frame cost of entering M5 (performance.md 加载实测), like the M3 stager: the
## mission calls begin() from start_mission; listed nodes are hidden before the first rendered
## frame and shown back one per rendered frame. The boss and later-monster scenes are not part of
## the level file (they would add ~0.8 s to the synchronous scene load): begin() requests them on a
## loader thread, and once each is loaded an instance is drawn for `prewarm_frames` at the
## `prewarm` marker (inside the tower core, in view from the spawn but behind its wall) and freed,
## so the first-use shader compilation happens during the plaza fight instead of at a later spawn.
## The loaded scenes stay referenced for the level's lifetime, so later load() calls hit the cache.

@export var stages: Array[NodePath] = []
@export var prewarm: NodePath
@export var preload_paths: PackedStringArray
@export var prewarm_frames: int = 3
@export var first_delay_frames: int = 1
## Rendered frames after the last reveal before the background loads start (the loaded textures
## and meshes are uploaded on the main thread, so they must not land in the first frames).
@export var preload_delay_frames: int = 20

var _pending: Array[Node3D] = []
var _wait: int = 0
var _requested: Array[String] = []
var _loaded: Array[Resource] = []
var _warm: Array[Dictionary] = []
var _preload_started: bool = false
var _preload_wait: int = 0


func _ready() -> void:
	set_process(false)


func begin() -> void:
	_pending.clear()
	var level := get_parent()
	for path in stages:
		var node := level.get_node_or_null(path) as Node3D
		if node != null and node.visible:
			node.visible = false
			_pending.append(node)
	_requested.clear()
	_preload_started = preload_paths.is_empty()
	_preload_wait = preload_delay_frames
	_wait = first_delay_frames
	set_process(true)


func is_done() -> bool:
	return _pending.is_empty() and _preload_started and _requested.is_empty() and _warm.is_empty()


## Scenes loaded by the background request (checks).
func loaded_count() -> int:
	return _loaded.size()


func _process(_delta: float) -> void:
	_update_warm()
	if _wait > 0:
		_wait -= 1
		return
	if not _pending.is_empty():
		var node: Node3D = _pending.pop_front()
		if is_instance_valid(node):
			node.visible = true
		return
	if not _preload_started:
		_preload_wait -= 1
		if _preload_wait <= 0:
			_preload_started = true
			for path in preload_paths:
				if ResourceLoader.exists(path) and ResourceLoader.load_threaded_request(path) == OK:
					_requested.append(path)
		return
	# One finished background load per frame becomes a short-lived warm-up instance.
	for i in _requested.size():
		var path := _requested[i]
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		_requested.remove_at(i)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var res := ResourceLoader.load_threaded_get(path)
			_loaded.append(res)
			_spawn_warm(res as PackedScene)
		break
	if _requested.is_empty() and _warm.is_empty():
		set_process(false)


func _spawn_warm(scene: PackedScene) -> void:
	var spot := get_parent().get_node_or_null(prewarm) as Node3D if not prewarm.is_empty() else null
	if scene == null or spot == null:
		return
	var inst := scene.instantiate() as Node3D
	if inst == null:
		return
	# Presentation only: no scripts run game logic on these copies.
	inst.process_mode = Node.PROCESS_MODE_DISABLED
	spot.add_child(inst)
	inst.position = Vector3(float(_warm.size() + _loaded.size()) * 1.5 - 4.0, 0.0, 0.0)
	_warm.append({ "node": inst, "left": prewarm_frames })


func _update_warm() -> void:
	var i := 0
	while i < _warm.size():
		var entry: Dictionary = _warm[i]
		entry["left"] = int(entry["left"]) - 1
		if int(entry["left"]) <= 0:
			var node: Node = entry["node"]
			if is_instance_valid(node):
				node.queue_free()
			_warm.remove_at(i)
			continue
		i += 1
