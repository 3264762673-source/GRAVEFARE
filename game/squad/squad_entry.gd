extends RefCounted
## Main-menu entry into hero-squad mode. Replaces the classic GameRoot (which owns the menu) with
## SquadRoot under the same parent, so classic-mode code stays untouched.
## SquadRoot and its dependencies (hero scenes, run systems, audio) take about a second to load,
## so `enter_async` loads them one dependency per frame (deepest first) while the menu keeps
## drawing, then swaps. Threaded loading is not used: with sub-threads it crashed the engine and
## without them it leaked objects at exit (SQ-INT-2 probe).

const SQUAD_ROOT_PATH := "res://game/squad/SquadRoot.tscn"
const CLASSIC_ROOT_PATH := "res://game/GameRoot.tscn"
## How many dependency levels below SquadRoot are loaded in separate frames.
const STAGE_DEPTH := 3

static var _loading: bool = false


## Menu entry: load SquadRoot in per-frame steps, then swap it in. Returns the new root (null when
## a load is already running).
static func enter_async(from: Node) -> Node:
	if _loading:
		return null
	_loading = true
	var tree: SceneTree = from.get_tree()
	# Let the button's loading label draw before the first step.
	await tree.process_frame
	# Keep every step referenced until SquadRoot is in: an unreferenced resource leaves the cache.
	var held: Array[Resource] = []
	for path in load_steps():
		var cached: bool = ResourceLoader.has_cached(path)
		held.append(ResourceLoader.load(path))
		if not cached:
			await tree.process_frame
	_loading = false
	if not is_instance_valid(from) or not from.is_inside_tree():
		return null
	var squad: Node = enter(from)
	held.clear()
	return squad


## Scene/resource dependencies of SquadRoot, deepest first (each step loads one), then SquadRoot.
static func load_steps() -> PackedStringArray:
	var out: PackedStringArray = []
	_collect(SQUAD_ROOT_PATH, 0, out)
	return out


static func _collect(path: String, depth: int, out: PackedStringArray) -> void:
	if out.has(path):
		return
	if depth < STAGE_DEPTH:
		for dep in ResourceLoader.get_dependencies(path):
			var dep_path: String = dep.get_slice("::", dep.get_slice_count("::") - 1)
			if dep_path.begins_with("uid://"):
				dep_path = ResourceUID.uid_to_path(dep_path)
			if dep_path.begins_with("res://") and (dep_path.ends_with(".tscn") or dep_path.ends_with(".tres")):
				_collect(dep_path, depth + 1, out)
	out.append(path)


## Called by the menu button. `from` is any node inside the classic GameRoot.
static func enter(from: Node) -> Node:
	var classic: Node = from
	while classic != null and classic.scene_file_path != CLASSIC_ROOT_PATH:
		classic = classic.get_parent()
	var tree: SceneTree = from.get_tree()
	var parent: Node = classic.get_parent() if classic != null else tree.root
	tree.paused = false
	var squad: Node = (load(SQUAD_ROOT_PATH) as PackedScene).instantiate()
	if classic != null:
		# Leave the tree first so SquadRoot's _ready() never finds classic nodes by group
		# (both roots own an "effects_director" member).
		parent.remove_child(classic)
		classic.queue_free()
	parent.add_child(squad)
	# Spread the map's first-draw shader compilation over several frames (SquadMap.stage_reveal).
	var map: Node = squad.call(&"current_map") as Node if squad.has_method(&"current_map") else null
	if map != null and map.has_method(&"stage_reveal"):
		map.call(&"stage_reveal")
	return squad
