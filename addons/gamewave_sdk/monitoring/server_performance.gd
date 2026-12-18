## Opt-in, bounded, process-local diagnostic windows. No wire or lifecycle ownership.
class_name GameWaveServerPerformance
extends Node

const SETTING := "gamewave_sdk/server_performance_stdout"
const LIMIT := 4096
const INTERVAL_US := 10000000
static var current: GameWaveServerPerformance

class SampleWindow extends RefCounted:
	var samples: Array[float] = []
	var count := 0
	var total := 0.0
	var maximum := 0.0
	var over_50 := 0
	func add(value: float) -> void:
		if samples.size() < LIMIT: samples.append(value)
		else: samples[count % LIMIT] = value
		count += 1; total += value; maximum = maxf(maximum, value)
		if value > 50.0: over_50 += 1
	func summary() -> Dictionary:
		if samples.is_empty(): return {}
		var ordered := samples.duplicate(); ordered.sort()
		return {"count":count,"retained":ordered.size(),"mean":total/maxi(count,1),"max":maximum,"over_50":over_50,
			"p50":ordered[clampi(ceili(ordered.size()*.50)-1,0,ordered.size()-1)],
			"p95":ordered[clampi(ceili(ordered.size()*.95)-1,0,ordered.size()-1)],
			"p99":ordered[clampi(ceili(ordered.size()*.99)-1,0,ordered.size()-1)]}

var windows: Dictionary[StringName, SampleWindow] = {}
var started_us := 0
var previous_frame_us := 0
var tick_started_us := 0
var loop_started_us := 0
var loop_ticks := 0
var clock: Node
var clock_sink: Callable

static func begin() -> int:
	return Time.get_ticks_usec() if is_instance_valid(current) else 0

static func elapsed(name: StringName, since: int) -> void:
	if since > 0: sample(name, float(Time.get_ticks_usec()-since)/1000.0)

static func sample(name: StringName, value: float) -> void:
	if not is_instance_valid(current) or not is_finite(value) or value < 0: return
	if not current.windows.has(name):
		if current.windows.size() >= 48: return
		current.windows[name] = SampleWindow.new()
	current.windows[name].add(value)

func _ready() -> void:
	if not bool(ProjectSettings.get_setting(SETTING, false)) or is_instance_valid(current):
		set_process(false); return
	current = self; started_us = Time.get_ticks_usec()
	clock = get_node_or_null("/root/NetworkTime")
	if clock != null:
		clock_sink = _clock_sample
		if clock.has_method(&"_set_performance_sink"):
			clock.call(&"_set_performance_sink", clock_sink)
		clock.before_tick_loop.connect(_before_loop)
		clock.before_tick.connect(_before_tick)
		clock.after_tick.connect(_after_tick)
		clock.after_tick_loop.connect(_after_loop)

func _clock_sample(name: StringName, value: float) -> void:
	sample(name, value)

func _before_loop() -> void:
	loop_started_us = Time.get_ticks_usec(); loop_ticks = 0

func _before_tick(_delta: float, _tick: int) -> void:
	tick_started_us = Time.get_ticks_usec(); loop_ticks += 1

func _after_tick(_delta: float, _tick: int) -> void:
	elapsed(&"network_tick_ms", tick_started_us)

func _after_loop() -> void:
	# This observer is installed before gameplay starts. Later after-loop handlers
	# (including latest Snapshot publication) are intentionally outside this span.
	elapsed(&"simulation_loop_ms", loop_started_us)
	sample(&"ticks_per_loop", loop_ticks)

func _process(_delta: float) -> void:
	if current != self: return
	var now := Time.get_ticks_usec()
	if previous_frame_us > 0: sample(&"frame_interval_ms", float(now-previous_frame_us)/1000.0)
	previous_frame_us = now
	sample(&"engine_process_ms", Performance.get_monitor(Performance.TIME_PROCESS)*1000.0)
	sample(&"engine_physics_ms", Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0)
	if now-started_us >= INTERVAL_US: report()

func report() -> Dictionary:
	var now := Time.get_ticks_usec()
	var metrics := {}
	for key: StringName in windows: metrics[str(key)] = windows[key].summary()
	var peers := multiplayer.get_peers().size() if multiplayer.has_multiplayer_peer() else 0
	var value := {"event":"gamewave.server_performance","version":1,
		"timestamp_ms":int(Time.get_unix_time_from_system()*1000.0),"monotonic_us":now,
		"window_ms":float(now-started_us)/1000.0,"peers":peers,
		"build":str(ProjectSettings.get_setting("application/config/version", "")),"metrics":metrics}
	windows.clear(); started_us = now
	print("GW_SERVER_PERF ", JSON.stringify(value))
	return value

func _exit_tree() -> void:
	if current != self: return
	if is_instance_valid(clock) and clock_sink.is_valid() and clock.has_method(&"_clear_performance_sink"):
		clock.call(&"_clear_performance_sink", clock_sink)
	clock_sink = Callable()
	current = null
