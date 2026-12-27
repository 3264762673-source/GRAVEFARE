## Cooperative main-thread loading work under a per-frame time budget. Add one
## Node per scene and [method enqueue] loading callbacks; they run one at a time,
## lowest priority first. A callback must check its context after awaits and before
## committing nodes. Synchronous engine calls cannot be preempted.
class_name GameWaveLoadQueue
extends Node

## Emitted when an observed synchronous step meets or exceeds [member stall_warning_usec].
signal step_stalled(elapsed_ms: float, budget_ms: float, loading_phase: bool)

## Default synchronous step stall warning threshold in microseconds (1000 ms).
const DEFAULT_STALL_WARNING_USEC := 1_000_000

## Passed to each callback. [method is_current] is false once the owner was
## invalidated, freed or left the tree, or the queue left the tree.
class TaskContext extends RefCounted:
	## Generation of the job's owner when it was queued; [method is_current] compares it with the current one.
	var generation: int
	var _queue: WeakRef
	var _owner: WeakRef
	var _id: int
	## Whether the job may still commit its work.
	func is_current() -> bool:
		var queue: Node = _queue.get_ref()
		var owner: Object = _owner.get_ref()
		return is_instance_valid(queue) and queue.is_inside_tree() and is_instance_valid(owner) and (not owner is Node or owner.is_inside_tree()) and queue._generations.get(_id, 0) == generation

class Job extends RefCounted:
	var context: TaskContext
	var priority: float
	var sequence: int
	var callback: Callable

## Selects the budget: [member loading_budget_usec] while true, else
## [member playable_budget_usec].
var loading := true
## Per-frame budget in microseconds while loading.
var loading_budget_usec := 8000
## Per-frame budget in microseconds once the game is playable.
var playable_budget_usec := 3000
## Jobs that finished while their context was still current.
var committed := 0
## Jobs dropped because they were invalidated, stale or cancelled.
var discarded := 0
## Longest observed synchronous step in microseconds.
var longest_step_usec := 0
## Steps that exceeded the active budget.
var over_budget_steps := 0
## Synchronous step duration threshold in microseconds above which [signal step_stalled]
## fires and a warning is logged. Set to 0 or less to disable stall warnings.
var stall_warning_usec := DEFAULT_STALL_WARNING_USEC
## Number of observed synchronous steps that met or exceeded [member stall_warning_usec].
var stall_warnings := 0
var _jobs: Array[Job] = []
var _generations: Dictionary[int, int] = {}
var _bound_owners: Dictionary[int, WeakRef] = {}
var _frame := -1
var _began := 0
var _sequence := 0
var _running := false
var _active_job: Job

## Observe an indivisible unit inside a callback that spans several frames.
## Cross-frame callback wall time is deliberately not treated as CPU time.
func observe_step(elapsed_usec: int) -> void:
	var clamped := maxi(0, elapsed_usec)
	longest_step_usec = maxi(longest_step_usec, clamped)
	var budget_usec := loading_budget_usec if loading else playable_budget_usec
	if clamped > budget_usec: over_budget_steps += 1
	if stall_warning_usec > 0 and clamped >= stall_warning_usec:
		stall_warnings += 1
		var elapsed_ms := float(clamped) / 1000.0
		var budget_ms := float(maxi(1, budget_usec)) / 1000.0
		var threshold_ms := float(stall_warning_usec) / 1000.0
		var phase := "loading" if loading else "playable"
		push_warning("GameWaveLoadQueue: main-thread step stalled for %.1f ms during %s phase (budget %.1f ms, threshold %.1f ms); split heavy synchronous work across frames using exhausted()" % [elapsed_ms, phase, budget_ms, threshold_ms])
		step_stalled.emit(elapsed_ms, budget_ms, loading)

## Whether this frame's budget is used up. A long callback can call it between
## units of work and yield (for example await the next frame) when it returns true.
func exhausted() -> bool:
	var frame := Engine.get_process_frames()
	if frame != _frame:
		_frame = frame
		_began = Time.get_ticks_usec()
	return Time.get_ticks_usec() - _began >= maxi(1, loading_budget_usec if loading else playable_budget_usec)

## Queues [param callback] for [param owner]; it is called with a [TaskContext].
## Lower [param priority] runs first, ties in submission order. One pending job per
## owner: a second enqueue for the same owner while one is pending is ignored. Invalid
## owners, callbacks or non-finite priorities are ignored. A Node owner's jobs are
## invalidated when it leaves the tree.
func enqueue(owner: Object, priority: float, callback: Callable) -> void:
	if not is_instance_valid(owner) or not callback.is_valid() or not is_finite(priority): return
	var id := owner.get_instance_id()
	if not _generations.has(id):
		_generations[id] = 0
	if owner is Node and not _bound_owners.has(id):
		_bound_owners[id] = weakref(owner)
		owner.tree_exiting.connect(_owner_exiting.bind(id, _bound_owners[id]))
	for job: Job in _jobs:
		if job.context._id == id: return
	var context := TaskContext.new()
	context._queue = weakref(self)
	context._owner = weakref(owner)
	context._id = id
	context.generation = _generations.get(id, 0)
	var job := Job.new()
	job.context = context
	job.priority = priority
	job.sequence = _sequence
	job.callback = callback
	_sequence += 1
	_jobs.append(job)

## Cancels the pending and running jobs of [param owner]; their contexts stop being
## current. Returns the owner's new generation.
func invalidate(owner: Object) -> int:
	return _invalidate_id(owner.get_instance_id())

func _owner_exiting(id: int, reference: WeakRef) -> void:
	_invalidate_id(id)
	_forget_freed.call_deferred(id, reference)

func _forget_freed(id: int, reference: WeakRef) -> void:
	if reference.get_ref() == null:
		_generations.erase(id)
		_bound_owners.erase(id)

func _invalidate_id(id: int) -> int:
	var generation: int = _generations.get(id, 0) + 1
	_generations[id] = generation
	for i in range(_jobs.size() - 1, -1, -1):
		if _jobs[i].context._id == id:
			_jobs.remove_at(i)
			discarded += 1
	if _active_job != null and _active_job.context._id == id:
		_finish_job(_active_job, false)
	return generation

func _process(_delta: float) -> void:
	# Non-Node owners have no tree_exiting signal. Their freed callback must
	# release the lane even when Godot can no longer resume its awaiting call.
	if _active_job != null and (not _active_job.context.is_current() or not _active_job.callback.is_valid()):
		_finish_job(_active_job, false)
	if not _running and not _jobs.is_empty() and not exhausted(): _drain()

func _drain() -> void:
	while is_inside_tree() and not _running and not _jobs.is_empty() and not exhausted():
		_jobs.sort_custom(func(a: Job, b: Job) -> bool: return a.priority < b.priority or (a.priority == b.priority and a.sequence < b.sequence))
		var job: Job = _jobs.pop_front()
		if not job.context.is_current() or not job.callback.is_valid():
			discarded += 1
			continue
		_active_job = job
		_running = true
		# Do not await here: freeing a callback's owner can prevent its coroutine
		# from ever resuming. Cancellation independently releases this slot.
		_execute_job(job)

func _execute_job(job: Job) -> void:
	var began := Time.get_ticks_usec()
	var frame := Engine.get_process_frames()
	await job.callback.call(job.context)
	if _active_job != job: return
	# Cross-frame wall time includes waits, so it is not a synchronous cost.
	if Engine.get_process_frames() == frame:
		observe_step(Time.get_ticks_usec() - began)
	_finish_job(job, true)

func _finish_job(job: Job, completed: bool) -> void:
	# A cancelled callback may finish after another job acquired the lane.
	if job == null or _active_job != job: return
	_active_job = null
	_running = false
	if completed and job.context.is_current(): committed += 1
	else: discarded += 1

## Frees [param node] gradually, one leaf per job, at the lowest priority; a
## [Node3D] is hidden first. Keep [param node] in the [SceneTree] until freed.
## Detached nodes fail the job's owner check. For detached cache entries, use
## [method enqueue] with a retained [RefCounted] cache owner and free one
## evicted root per callback.
func retire(node: Node) -> void:
	if not is_instance_valid(node): return
	if node is Node3D: node.hide()
	enqueue(node, 1000000.0, _retire_leaf)

func _retire_leaf(context: TaskContext) -> void:
	if not context.is_current(): return
	var node: Node = context._owner.get_ref()
	var leaf := node
	while leaf.get_child_count() > 0: leaf = leaf.get_child(leaf.get_child_count() - 1)
	if leaf == node:
		node.free()
		_generations.erase(context._id)
		_bound_owners.erase(context._id)
	else:
		leaf.free()
		retire(node)

func _exit_tree() -> void:
	_jobs.clear()
	_finish_job(_active_job, false)
	# Retain generation fences if this Node is removed and later re-added.
	for id: int in _generations: _generations[id] += 1
