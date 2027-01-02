extends RefCounted
## Shared campaign entry for native, Web and client-only builds. Desktop probes can
## exercise the same content path without changing OS feature tags.

# Reserve the rest of a 30 Hz frame for drawing and input while covered.
const STEP_USEC := 18000
const FILM_STEP_USEC := 2000
const DEPTH := 3
const STREAM_ROOT := "res://game/greyline/quality/StreamRoot.tscn"
const STATION_DISPLAY := "res://game/v2/menu/StationDisplay.tscn"

# These scene-owned animation libraries contain only Animation subresources.
# Reading them in parallel keeps large text parsing out of the scripted scene
# load. Never thread a PackedScene or a script, or read a locked chapter here.
const BOOT_ANIMATIONS: Array[String] = [
	"res://assets/models/V2-MARINE-HD/v2_marine_anims.tres",
	"res://assets/models/ENM-SCROLLER-C1/enm_scroller_c1_anims.tres",
]
const BELFRY_ANIMATIONS: Array[String] = [
	"res://assets/models/V2-BRUTE/v2_brute_anims.tres",
	"res://assets/models/V2-BLOATER/v2_bloater_anims.tres",
	"res://assets/models/V2-XENO/v2_xeno_anims.tres",
	"res://assets/models/V2-SPITTER/v2_spitter_anims.tres",
]


# Each read holds this bag until its requests have been joined. Retiring the
# campaign or selecting another chapter drops only the consumer's reference.
class BelfryData:
	var reading: bool = false
	var held: Array[Resource] = []


static func _queue_animations(paths: Array[String]) -> Array[String]:
	var pending: Array[String] = []
	if serial() or OS.get_processor_count() < 4:
		return pending
	for path: String in paths:
		if ResourceLoader.has_cached(path) or not ResourceLoader.exists(path):
			continue
		if ResourceLoader.load_threaded_request(path, "AnimationLibrary", false) == OK:
			pending.append(path)
	return pending


static func _join_animations(tree: SceneTree, pending: Array[String], held: Array[Resource]) -> void:
	for path: String in pending:
		while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await tree.process_frame
		var resource := ResourceLoader.load_threaded_get(path)
		if resource != null:
			held.append(resource)


static func enabled() -> bool:
	return OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web_android") \
			or OS.has_feature("web_ios") or (OS.has_feature("web") and "--field-touch" in OS.get_cmdline_user_args()) \
			or (OS.is_debug_build() and "android_loading_test" in OS.get_cmdline_user_args())


static func serial() -> bool:
	return OS.has_feature("web") or (OS.is_debug_build() and "serial_loading_test" in OS.get_cmdline_user_args())


## Enter through one visible cover on both editions. Keep dedicated entry and
## the session HUD independent of all campaign resources. No session or access
## request is started here.
static func mount(parent: Node, path: String) -> Node:
	var cover: CanvasLayer
	var tree := parent.get_tree()
	var held: Array[Resource] = []
	var delivery: Node = load("res://game/greyline/quality/field_delivery.gd").install(parent)
	if DisplayServer.get_name() != "headless":
		if enabled():
			Engine.max_fps = 30
		var pending: Array[String] = []
		if enabled() and delivery == null:
			pending = _queue_animations(BOOT_ANIMATIONS)
		cover = load("res://game/v2/menu/BootVeil.tscn").instantiate()
		parent.add_child(cover)
		await RenderingServer.frame_post_draw
		await _join_animations(tree, pending, held)
		if not is_instance_valid(parent) or not parent.is_inside_tree():
			return null
	if delivery != null:
		if path == "res://game/GameRoot.tscn":
			path = STREAM_ROOT
		if not await delivery.require_groups(["station"], cover, true):
			return null
		if not is_instance_valid(parent) or not parent.is_inside_tree():
			return null
	var scene: PackedScene
	if is_instance_valid(cover) and enabled():
		scene = await _stage(tree, path, func(value: float) -> void:
			if is_instance_valid(cover):
				cover.set_progress(value * 0.45)) as PackedScene
		if not is_instance_valid(parent) or not parent.is_inside_tree():
			return null
	else:
		scene = load(path) as PackedScene
	if is_instance_valid(cover):
		cover.queue_free()
	if scene == null or not scene.can_instantiate():
		push_error("Cannot load single-player scene " + path)
		tree.quit(1)
		return null
	var campaign := scene.instantiate()
	if campaign.has_method(&"prepare_station_entry"):
		campaign.call(&"prepare_station_entry")
	parent.add_child(campaign)
	return campaign


## Do not call threaded_get while the worker is still loading. A caller owns
## its own request, including the matching get when a resource was cached.
static func read(tree: SceneTree, path: String, progress: Callable = Callable()) -> Resource:
	if ResourceLoader.has_cached(path):
		return load(path)
	if enabled() and path.ends_with(".tscn"):
		return await _stage(tree, path, progress)
	if serial():
		await tree.process_frame
		return load(path)
	if ResourceLoader.load_threaded_request(path, "", false) != OK:
		return load(path)
	var fraction: Array = []
	while ResourceLoader.load_threaded_get_status(path, fraction) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		if progress.is_valid() and not fraction.is_empty():
			progress.call(float(fraction[0]))
		await tree.process_frame
	var result := ResourceLoader.load_threaded_get(path)
	return result if result != null else load(path)


## Scripted scenes can retain RefCounted objects on the threaded loader
## in Godot 4.8. Stage those dependencies on the main thread like SquadEntry.
## Hold each result until the scene has taken its own reference.
static func _collect(path: String, depth: int, seen: Dictionary, steps: Array[String], leaves: Array[String]) -> void:
	if seen.has(path) or ResourceLoader.has_cached(path):
		return
	seen[path] = true
	# A nested cart, freight bay or hall can hit the depth limit at the
	# mesh itself. Still classify those leaves before the parent is read.
	var mesh_candidate := path.ends_with(".tres") and path.contains("/greyline/")
	if (depth < DEPTH or mesh_candidate) and not path.ends_with(".gd"):
		var dependencies := ResourceLoader.get_dependencies(path)
		if dependencies.is_empty() and mesh_candidate:
			leaves.append(path)
			return
		if depth >= DEPTH:
			steps.append(path)
			return
		for dep in dependencies:
			var child := dep.get_slice("::", dep.get_slice_count("::") - 1)
			if child.begins_with("uid://"):
				child = ResourceUID.uid_to_path(child)
			if child.begins_with("res://") and child.get_extension() in ["tscn", "tres", "res", "gd"]:
				_collect(child, depth + 1, seen, steps, leaves)
	steps.append(path)


# These are dependency-free data resources only. Each task owns one slot
# in a fixed array. Keep the references alive through scene construction.
static func _load_leaf(index: int, paths: Array[String], data: Array[Resource]) -> void:
	data[index] = load(paths[index])


## The starting station can read the free Belfry's static meshes and animation
## data during its camera reveal. Never thread a script, material graph or scene.
## A caller selecting another chapter can drop the array without waiting for it.
static func prepare_belfry_data(tree: SceneTree, path: String, data: BelfryData) -> void:
	if serial() or OS.get_processor_count() < 4 or path != "res://game/induction/FieldBelfry.tscn":
		return
	data.reading = true
	var pending := _queue_animations(BELFRY_ANIMATIONS)
	var steps: Array[String] = []
	var leaves: Array[String] = []
	_collect(path, 0, {}, steps, leaves)
	if not leaves.is_empty():
		var loaded: Array[Resource] = []
		loaded.resize(leaves.size())
		var group := WorkerThreadPool.add_group_task(_load_leaf.bind(leaves, loaded), leaves.size(), 2)
		while not WorkerThreadPool.is_group_task_completed(group):
			await tree.process_frame
		WorkerThreadPool.wait_for_group_task_completion(group)
		data.held.append_array(loaded)
	await _join_animations(tree, pending, data.held)
	data.reading = false


static func _stage(tree: SceneTree, path: String, progress: Callable, current: Callable = Callable(),
		extra: Array[String] = [], keep: Array[Resource] = []) -> Resource:
	await tree.process_frame
	if not current.is_null() and (not current.is_valid() or not current.call()):
		return null
	var film := tree.get_first_node_in_group(&"transit_load_budget")
	var steps: Array[String] = []
	var held: Array[Resource] = []
	var since := Time.get_ticks_usec()
	var leaves: Array[String] = []
	var pending: Array[String] = []
	if path == "res://game/induction/FieldBelfry.tscn":
		pending = _queue_animations(BELFRY_ANIMATIONS)
	elif path == STATION_DISPLAY:
		pending = _queue_animations([BOOT_ANIMATIONS[0]])
	var seen := {}
	# A cold chapter can reach all four shared creatures through a single
	# mission script preload. Stage their data before loading that script.
	if not current.is_null() and (film != null or not extra.is_empty()):
		var animations := BELFRY_ANIMATIONS.duplicate()
		if not extra.is_empty():
			animations.append(BOOT_ANIMATIONS[0])
		pending = _queue_animations(animations)
		for actor in ["FieldXeno", "FieldSpitter", "FieldBloater", "FieldElite"]:
			_collect("res://game/induction/creatures/" + actor + ".tscn", 0, seen, steps, leaves)
	_collect(path, 0, seen, steps, leaves)
	for dynamic_path in extra:
		_collect(dynamic_path, 0, seen, steps, leaves)
	var total := steps.size() + leaves.size()
	if serial():
		# The LAN template has no worker pool. Yield between reads, including
		# the texture/mesh leaves that native clients process in parallel.
		steps = leaves + steps
		leaves.clear()
	elif not leaves.is_empty():
		held.resize(leaves.size())
		var workers := 1 if is_instance_valid(film) and film.running else clampi(OS.get_processor_count() - 2, 1, 3)
		var group := WorkerThreadPool.add_group_task(_load_leaf.bind(leaves, held), leaves.size(), workers)
		while not WorkerThreadPool.is_group_task_completed(group):
			# Join this group's leaves even when its consumer has retired.
			if progress.is_valid() and (current.is_null() or (current.is_valid() and current.call())):
				progress.call(float(WorkerThreadPool.get_group_processed_element_count(group)) / total)
			await tree.process_frame
		WorkerThreadPool.wait_for_group_task_completion(group)
		since = Time.get_ticks_usec()
	if not pending.is_empty():
		await _join_animations(tree, pending, held)
		since = Time.get_ticks_usec()
	if not current.is_null() and (not current.is_valid() or not current.call()):
		return null
	var budget := 8000 if serial() else STEP_USEC
	for i in steps.size():
		var item := steps[i]
		var playing: bool = is_instance_valid(film) and film.running
		if Time.get_ticks_usec() - since >= (FILM_STEP_USEC if playing else budget):
			if progress.is_valid():
				progress.call(float(i + leaves.size()) / total)
			await tree.process_frame
			while is_instance_valid(film) and not film.take_load_slice():
				await tree.process_frame
			if not current.is_null() and (not current.is_valid() or not current.call()):
				return null
			since = Time.get_ticks_usec()
		if not ResourceLoader.has_cached(item):
			held.append(load(item))
	# Keep only the dynamic roots until their owners take over. All other
	# references belong to this staging pass, including on cancellation.
	for dynamic_path in extra:
		keep.append(load(dynamic_path))
	return load(path)
