extends RefCounted
## Native and browser phone entry. The debug switch allows desktop probes to
## exercise the same content path without changing OS feature tags.

# Reserve the rest of a 30 Hz frame for drawing and input while covered.
const STEP_USEC := 18000
const DEPTH := 3


static func enabled() -> bool:
	return OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web_android") \
			or OS.has_feature("web_ios") or (OS.has_feature("web") and "--field-touch" in OS.get_cmdline_user_args()) \
			or (OS.is_debug_build() and "android_loading_test" in OS.get_cmdline_user_args())


static func serial() -> bool:
	return OS.has_feature("web") or (OS.is_debug_build() and "serial_loading_test" in OS.get_cmdline_user_args())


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
	if depth < DEPTH and not path.ends_with(".gd"):
		var dependencies := ResourceLoader.get_dependencies(path)
		if dependencies.is_empty() and path.ends_with(".tres") and path.contains("/greyline/"):
			leaves.append(path)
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


static func _stage(tree: SceneTree, path: String, progress: Callable) -> Resource:
	await tree.process_frame
	var steps: Array[String] = []
	var held: Array[Resource] = []
	var since := Time.get_ticks_usec()
	var leaves: Array[String] = []
	_collect(path, 0, {}, steps, leaves)
	var total := steps.size() + leaves.size()
	if serial():
		# The LAN template has no worker pool. Yield between reads, including
		# the texture/mesh leaves that native clients process in parallel.
		steps = leaves + steps
		leaves.clear()
	elif not leaves.is_empty():
		held.resize(leaves.size())
		var workers := clampi(OS.get_processor_count() - 2, 1, 3)
		var group := WorkerThreadPool.add_group_task(_load_leaf.bind(leaves, held), leaves.size(), workers)
		while not WorkerThreadPool.is_group_task_completed(group):
			if progress.is_valid():
				progress.call(float(WorkerThreadPool.get_group_processed_element_count(group)) / total)
			await tree.process_frame
		WorkerThreadPool.wait_for_group_task_completion(group)
		since = Time.get_ticks_usec()
	var budget := 8000 if serial() else STEP_USEC
	for i in steps.size():
		var item := steps[i]
		if Time.get_ticks_usec() - since >= budget:
			if progress.is_valid():
				progress.call(float(i + leaves.size()) / total)
			await tree.process_frame
			since = Time.get_ticks_usec()
		if not ResourceLoader.has_cached(item):
			held.append(load(item))
	return load(path)
