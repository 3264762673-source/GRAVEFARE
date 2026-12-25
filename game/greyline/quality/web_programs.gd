extends Node
## The Web-only template owns the GL objects. This node never starts a
## second renderer. It schedules work on the live context during quiet frames.

const CATALOG := "res://game/greyline/quality/compile_catalog.gd"
enum Phase { IDLE, MENU, COVER, FILM }
const LIMITS := [0, 3, 6, 2]
const MAX_CALLS := [0, 1, 3, 1]
const BUDGET_US := [0, 1700, 4400, 1400]
const GRACE_US := 15000000

var _api: Variant
var _sources: Array
var _jobs: Array
var _medium: Array
var _low: Array
var _phase := Phase.IDLE
var _chapter := 0
var _low_tier := false
var _proof: CanvasLayer
var _orders: Node
var _queue: Array[int] = []
var _targets: Dictionary = {}
var _done: Dictionary = {}
var _pending: Dictionary = {}
var _resources: Dictionary = {}
var _tokens: Dictionary = {}
var _position := 0
var _completed := 0
var _blocked_frames := 0
var _previous := 0
var _started := 0
var _last_completion := 0
var _max_gap := 0
var _peak_cpu := 0
var _issued := 0
var _initial := 0
var _disabled := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)


func _connect_renderer() -> bool:
	if _disabled or not OS.has_feature("web"):
		return false
	if _api != null:
		return true
	if not ResourceLoader.exists(CATALOG):
		return false
	# The template omits the interface when parallel linking is unavailable.
	# Looking up a missing global directly is an engine error on Godot 4.8.
	var browser := JavaScriptBridge.get_interface("window")
	_api = browser.G2Programs if browser != null else null
	if _api == null:
		return false
	var recipe: Script = load(CATALOG)
	var table := recipe.get_script_constant_map()
	_sources = table.SOURCES
	_jobs = table.JOBS
	_medium = table.MEDIUM
	_low = table.LOW
	return true


func menu(chapter: int = 1) -> void:
	if _connect_renderer():
		_begin(Phase.MENU, chapter)


func cover(chapter: int, plate: CanvasLayer) -> void:
	if _connect_renderer():
		_proof = plate
		_begin(Phase.COVER, chapter)
		plate.set_shader_counts(_completed, _targets.size())


func covering() -> bool:
	return _phase == Phase.COVER and _completed < _targets.size() and is_instance_valid(_proof)


func reveal(channel: Node = null) -> void:
	_proof = null
	if _api == null or _disabled:
		return
	if is_instance_valid(channel) and channel.active:
		_orders = channel
		_begin(Phase.FILM, 2)
	else:
		_stop()


func _stop() -> void:
	if _phase != Phase.IDLE:
		_report()
	_phase = Phase.IDLE
	set_process(false)


func _report() -> void:
	print("FIELD_COMPILE ", JSON.stringify({"chapter": _chapter, "phase": Phase.keys()[_phase],
		"elapsed_ms": (Time.get_ticks_usec() - _started) / 1000.0, "initial": _initial, "issued": _issued,
		"completed": _completed, "total": _targets.size(), "max_gap_ms": _max_gap / 1000.0,
		"peak_call_ms": _peak_cpu / 1000.0}))


# Mix the four cost bands after removing resident programs. This keeps a
# short job next to each expensive job, even after the menu has done work.
func _spread(remaining: Array[int]) -> Array[int]:
	remaining.sort_custom(func(a: int, b: int) -> bool: return _jobs[a][3] > _jobs[b][3])
	var order: Array[int] = []
	var stride := ceili(remaining.size() / 4.0)
	for i in stride:
		for band: int in [0, 3, 1, 2]:
			var index := band * stride + i
			if index < remaining.size():
				order.append(remaining[index])
	return order


func _begin(phase: Phase, chapter: int) -> void:
	var low: bool = get_parent().graphics.tier == &"low"
	if _phase == phase and _chapter == chapter and low == _low_tier:
		return
	_stop()
	_phase = phase
	_chapter = chapter
	_low_tier = low
	_started = Time.get_ticks_usec()
	_previous = _started
	_last_completion = _started
	_position = 0
	_completed = 0
	_peak_cpu = 0
	_issued = 0
	_blocked_frames = 0
	_max_gap = 0
	_targets.clear()
	var remaining: Array[int] = []
	for id: int in (_low if low else _medium)[chapter - 1]:
		_targets[id] = true
		if _done.has(id):
			_completed += 1
		elif not _pending.has(id):
			remaining.append(id)
	_initial = _completed
	_queue = _spread(remaining)
	set_process(true)


func _material(row: Array) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	for prop: String in row[1]:
		mat.set(prop, row[1][prop])
	var features: int = row[2]
	var flags: int = row[3]
	for feature in BaseMaterial3D.FEATURE_MAX:
		if features & (1 << feature):
			mat.set_feature(feature, true)
	for flag in BaseMaterial3D.FLAG_MAX:
		var value := bool(flags & (1 << flag))
		if mat.get_flag(flag) != value:
			mat.set_flag(flag, value)
	return mat


func _prepare(source: int) -> int:
	if _tokens.has(source):
		return _tokens[source]
	var row: Array = _sources[source]
	var key: String = row[0]
	var resource: Resource = _material(row) if row.size() > 1 else load(key)
	if resource == null:
		return 0
	# Keep the shader itself or its standard material key, never a level.
	_resources[source] = resource
	resource.get_rid()
	var token := int(_api.slot(key))
	if token != 0:
		_tokens[source] = token
	return token


func _finish(id: int) -> void:
	_pending.erase(id)
	_done[id] = true
	if _targets.has(id):
		_completed += 1
		var now := Time.get_ticks_usec()
		_max_gap = maxi(_max_gap, now - _last_completion)
		_last_completion = now


func _abort(reason: String) -> void:
	push_warning("Using covered shader draws: " + reason)
	_disabled = true
	if is_instance_valid(_proof):
		_proof.cancel_shader_counts()
	_stop()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var interval := now - _previous
	_previous = now
	if _phase == Phase.FILM:
		if not is_instance_valid(_orders) or not _orders.active or _orders.index != 0:
			_stop()
			return
		if _orders.preparing or _orders.elapsed < 0.85 or _orders.dialogue_held():
			return
	elif _phase == Phase.MENU:
		if not get_parent().menus.v2_menu_visible():
			_stop()
			return
	elif _phase == Phase.COVER:
		if not is_instance_valid(_proof):
			_stop()
			return
		if now - _last_completion > GRACE_US:
			_abort("device did not return a link")
			return
	else:
		return
	if _phase != Phase.COVER and interval > 48000:
		_blocked_frames = 3
	var previous := _completed
	for id: int in _pending.keys():
		var job: Array = _jobs[id]
		var state := int(_api.request(_pending[id], job[1], job[2], 0))
		if state == 2:
			_finish(id)
		elif state < 1:
			_abort("link failure " + str(job))
			return
	var limit: int = LIMITS[_phase]
	if _low_tier:
		limit = maxi(limit - 1, 1)
	if _blocked_frames > 0:
		_blocked_frames -= 1
	else:
		for step in MAX_CALLS[_phase]:
			if _pending.size() >= limit or _position >= _queue.size() or Time.get_ticks_usec() - now >= BUDGET_US[_phase]:
				break
			var id: int = _queue[_position]
			var job: Array = _jobs[id]
			var token := _prepare(job[0])
			if token == 0:
				_abort("unmapped " + str(_sources[job[0]]))
				return
			if Time.get_ticks_usec() - now >= BUDGET_US[_phase]:
				break
			var state := int(_api.request(token, job[1], job[2], 1))
			if state == 2:
				_finish(id)
			elif state == 1:
				_pending[id] = token
				_issued += 1
			else:
				_abort("unavailable " + str(job))
				return
			_position += 1
			if _phase == Phase.FILM:
				_blocked_frames = 2
			if Time.get_ticks_usec() - now >= BUDGET_US[_phase]:
				break
	_peak_cpu = maxi(_peak_cpu, Time.get_ticks_usec() - now)
	if _completed != previous and _phase == Phase.COVER:
		_proof.set_shader_counts(_completed, _targets.size())
	if _completed == _targets.size():
		if _phase == Phase.FILM and _chapter < 5:
			_begin(Phase.FILM, _chapter + 1)
		else:
			_stop()
