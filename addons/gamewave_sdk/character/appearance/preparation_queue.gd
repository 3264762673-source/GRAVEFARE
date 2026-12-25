extends Node
## Internal. One avatar preparation scheduler per client scene tree.

const MAIN_BUDGET_US := 3000
const MAX_MAIN_STAGES := 12
const MAX_WORKERS := 2
const MAX_TRANSFERS := 4
const MAX_MODEL_BUILDS := 4
const _KEY := &"_gw_avatar_preparation"

class Job extends RefCounted:
	signal finished
	var work: Callable
	var wanted: Callable
	var priority: int
	var worker: int = -1
	var result: Variant

var _main: Array[Job] = []
var _next_main: Array[Job] = []
var _workers: Array[Job] = []
var _active_workers: Array[Job] = []
var _transfers: Array[Job] = []
var _active_transfers := 0
var _model_builds: Array[Job] = []
var _active_model_builds := 0
var _stopping := false
# Asset flights belong to the scheduler, so replacing a consumer cannot cancel
# an identical fetch still needed by another Character.
var flights: Dictionary = {}
var model_flights: Dictionary = {}
var motion_flights: Dictionary = {}

static func for_tree(tree: SceneTree) -> Node:
	var existing: Node = tree.get_meta(_KEY, null) if tree.has_meta(_KEY) else null
	if is_instance_valid(existing):
		return existing
	var queue: Node = load("res://addons/gamewave_sdk/character/appearance/preparation_queue.gd").new()
	tree.set_meta(_KEY, queue)
	queue.name = "CharacterPreparation"
	queue.process_mode = Node.PROCESS_MODE_ALWAYS
	tree.root.add_child.call_deferred(queue)
	return queue

func on_frame(work: Callable, wanted: Callable, priority: int, next_frame := false) -> Variant:
	if _stopping:
		return null
	var job := _submit(_next_main if next_frame else _main, work, wanted, priority)
	await job.finished
	return job.result

func in_background(work: Callable, wanted: Callable, priority: int) -> Variant:
	if _stopping:
		return null
	if not OS.has_feature("threads"):
		return await on_frame(work, wanted, priority)
	var job := _submit(_workers, work, wanted, priority)
	await job.finished
	return job.result

func transfer(work: Callable, wanted: Callable, priority: int) -> void:
	if _stopping:
		return
	_submit(_transfers, work, wanted, priority)

func build_model(work: Callable, wanted: Callable, priority: int) -> void:
	if _stopping:
		return
	_submit(_model_builds, work, wanted, priority)

func _submit(queue: Array[Job], work: Callable, wanted: Callable, priority: int) -> Job:
	var job := Job.new()
	job.work = work
	job.wanted = wanted
	job.priority = priority
	_insert(queue, job)
	return job

func _insert(queue: Array[Job], job: Job) -> void:
	var index := queue.size()
	while index > 0 and queue[index - 1].priority < job.priority:
		index -= 1
	queue.insert(index, job)

func _wanted(job: Job) -> bool:
	return job.wanted.is_valid() and job.wanted.call()

func _process(_delta: float) -> void:
	var deadline := Time.get_ticks_usec() + MAIN_BUDGET_US
	for job: Job in _next_main:
		_insert(_main, job)
	_next_main.clear()
	for job: Job in _active_workers.duplicate():
		if not WorkerThreadPool.is_task_completed(job.worker):
			continue
		WorkerThreadPool.wait_for_task_completion(job.worker)
		_active_workers.erase(job)
		if not _wanted(job):
			job.result = null
		job.finished.emit()
	while _active_workers.size() < MAX_WORKERS and not _workers.is_empty():
		var job: Job = _workers.pop_front()
		if _wanted(job):
			job.worker = WorkerThreadPool.add_task(_run_worker.bind(job), false, "Character asset preparation")
			_active_workers.append(job)
		else:
			job.finished.emit()
	while _active_transfers < MAX_TRANSFERS and not _transfers.is_empty():
		var job: Job = _transfers.pop_front()
		if _wanted(job):
			_run_transfer(job)
		else:
			job.finished.emit()
	while _active_model_builds < MAX_MODEL_BUILDS and not _model_builds.is_empty():
		var job: Job = _model_builds.pop_front()
		if _wanted(job):
			_run_model_build(job)
		else:
			job.finished.emit()
	for _stage_index in MAX_MAIN_STAGES:
		if _main.is_empty() or Time.get_ticks_usec() >= deadline:
			break
		var job: Job = _main.pop_front()
		if _wanted(job):
			job.result = job.work.call()
		job.finished.emit()

static func _run_worker(job: Job) -> void:
	job.result = job.work.call()

func _run_transfer(job: Job) -> void:
	_active_transfers += 1
	await job.work.call()
	_active_transfers -= 1
	job.finished.emit()

func _run_model_build(job: Job) -> void:
	_active_model_builds += 1
	await job.work.call()
	_active_model_builds -= 1
	job.finished.emit()

func _exit_tree() -> void:
	_stopping = true
	for job: Job in _active_workers:
		WorkerThreadPool.wait_for_task_completion(job.worker)
		job.result = null
		job.finished.emit()
	for job: Job in _workers + _main + _next_main + _transfers + _model_builds:
		job.finished.emit()
	for flight: Variant in flights.values():
		if flight is RefCounted:
			flight.done = true
			if flight.has_method("release_pin"):
				flight.call("release_pin")
	for flight: Variant in model_flights.values():
		if flight is RefCounted:
			flight.done = true
	for job: Variant in motion_flights.values():
		if job is RefCounted:
			job.done = true
	_active_workers.clear()
	_workers.clear()
	_main.clear()
	_next_main.clear()
	_transfers.clear()
	_model_builds.clear()
	flights.clear()
	model_flights.clear()
	motion_flights.clear()
