extends Node3D

const CHUNK_PATH := "res://addons/gamewave_sdk/assets/docs/examples/loading/chunk.tscn"
const CHUNK_COUNT := 8
const CHUNKS_PER_BATCH := 4

@onready var _queue: GameWaveLoadQueue = $LoadQueue
@onready var _startup: GameWaveStartup = $Startup


func _ready() -> void:
	var attempt := _startup.begin([&"visuals"])
	_queue.enqueue(self, 0, _prepare.bind(attempt))


func _prepare(context: GameWaveLoadQueue.TaskContext, attempt: int) -> void:
	# These are small local chunks. Large resources should be prepared before
	# this step or loaded asynchronously where the target platform supports it.
	var began := Time.get_ticks_usec()
	var chunk := load(CHUNK_PATH) as PackedScene
	_record_step(&"load", began, attempt)
	if chunk == null:
		_startup.fail("CHUNK_LOAD_FAILED", attempt)
		return

	for index in CHUNK_COUNT:
		if index > 0 and index % CHUNKS_PER_BATCH == 0:
			await get_tree().process_frame
			if not context.is_current():
				return
		while _queue.exhausted():
			await get_tree().process_frame
			if not context.is_current():
				return
		began = Time.get_ticks_usec()
		var instance := chunk.instantiate()
		var visual := instance as Node3D
		_record_step(&"instantiate", began, attempt)
		if visual == null:
			if instance != null:
				instance.free()
			_startup.fail("CHUNK_INSTANCE_INVALID", attempt)
			return
		visual.position = Vector3(float(index % 4) * 2.0 - 3.0, 0.0, floorf(index / 4.0) * 2.0 - 1.0)
		if not context.is_current():
			visual.free()
			return
		began = Time.get_ticks_usec()
		add_child(visual)
		_record_step(&"attach", began, attempt)

	var attached := Time.get_ticks_usec()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		if not context.is_current():
			return
		_startup.record_stage(&"draw_after_attach", (Time.get_ticks_usec() - attached) / 1000.0, attempt)
	_startup.set_gate(&"visuals", true, attempt)
	_queue.loading = false
	print("CHUNK_PREPARATION_COMPLETE chunks=%d drawn=%s longest_step_us=%d over_budget_steps=%d" % [
		CHUNK_COUNT, DisplayServer.get_name() != "headless", _queue.longest_step_usec, _queue.over_budget_steps])


func _record_step(stage: StringName, began: int, attempt: int) -> void:
	var elapsed := Time.get_ticks_usec() - began
	_queue.observe_step(elapsed)
	_startup.record_stage(stage, elapsed / 1000.0, attempt)
