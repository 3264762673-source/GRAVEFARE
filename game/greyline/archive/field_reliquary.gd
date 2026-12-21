extends "res://game/d54/m4_reliquary/reliquary_take_mission.gd"
## The Registry. Keep the original movers, combat hooks, checkpoint snapshots,
## proximity interactions, boarding test and evac trigger on their physics clock.

signal staging(active: bool)

enum Beat { ENTRY = 40, GRATE, CYLINDER, PLATFORM }

const FIELD = preload("res://game/induction/field_mission.gd")

@export_range(5.0, 30.0, 0.5) var isolated_seconds: float = 15.0

var step: int = -1
var _express_seconds: float
var _departing: bool
var _cue_until: Array[float] = [-1.0, -1.0]
var _recall_open: bool
var _last_floor: Vector3 = Vector3.INF
var dock_recoveries: int = 0

@onready var _gate: StaticBody3D = $"../LandingGate"

@onready var _settings: Node = get_node_or_null("../../../GameSettings")
@onready var orders: Node3D = $"../Orders"
@onready var brake: Node3D = $"../Machines/ShutterBrake"
@onready var _marks: Node3D = $"../ArchiveMarks"


# The brass shutter has its own lane. It never replaces the cylinder on
# the sight, even when crossing the overhead gallery or leaving the brake.
func route_branch() -> Node3D:
	if player == null or brake.used or current_step() != &"d54_m4_core":
		return null
	var point := player.global_position
	if absf(point.y - brake.global_position.y) > 1.15 or point.x >= -5.0 or point.z >= -3.2:
		return null
	return brake


func start_mission(new_player: FpsPlayer) -> void:
	_express_seconds = lift_down_seconds
	super.start_mission(new_player)
	_last_floor = new_player.global_position
	_gate.set_docked(false, true)
	stats["mission_id"] = &"field_reliquary"
	_debuts = {&"spitter": true, &"bloater": true, &"elite": true}
	_melee_hint_shown = true
	orders.enter_field(new_player)
	orders.rotation_pause.connect(staging.emit)
	brake.pulled.connect(_isolate)
	_begin(Beat.ENTRY)
	staging.emit(false)
	if DisplayServer.get_name() != "headless":
		_prewarm_started = true
		$"../MonsterPrewarm".begin()


func _scene_for(kind: StringName) -> PackedScene:
	if FIELD.CREATURES.has(kind):
		return FIELD.CREATURES[kind]
	return super._scene_for(kind)


func _begin(next: int) -> void:
	if next <= step:
		return
	step = next
	if step == Beat.CYLINDER:
		_set_carry(true)
	orders.live_order(step)


func _leave_platform() -> void:
	_departing = false
	carried.hide()
	orders.finish_field(Beat.PLATFORM)
	super._on_evac_reached()


func _physics_process(delta: float) -> void:
	if get_tree().paused or phase == &"done":
		return
	if is_instance_valid(player) and player.alive:
		_secure_landing()
	super._physics_process(delta)
	_fade_calls()
	if player == null or not player.alive or player.locked:
		return
	if _departing:
		_leave_platform()
	elif stage == &"lift_up" and step == Beat.CYLINDER:
		_begin(Beat.PLATFORM)
	elif core_taken and step < Beat.CYLINDER:
		_begin(Beat.CYLINDER)
	elif grate_seen and step == Beat.ENTRY:
		_begin(Beat.GRATE)
	elif stage in [&"lever", &"open"] and not grate.is_moving() and player.global_position.y < -3.5:
		# If the rider dashes off early, the empty car comes back. The
		# original guard, boarding decision and top checkpoint stay settled.
		_recall_open = stage == &"open"
		stage = &"lift_down"
		lift.move_to_open(lift_up_seconds)
		lift_sound.play()


## The car and the bottom slab meet flush. Backpedalling under a descending
## car used to push the capsule through the slab. Block the mouth until the
## car docks, including on recall. Keep a grounded recovery for level seams
## without replaying a checkpoint, changing objectives or restoring armour.
func _secure_landing() -> void:
	var at: Vector3 = player.global_position
	var safe: Vector3 = _marks.get_node("LiftMouth").global_position
	var docked: bool = stage in [&"lift_ready", &"lift_up"]
	var below: bool = at.y < safe.y - 0.85
	var under: bool = (
			not docked and at.z > _gate.global_position.z and at.z < 12.9
			and absf(at.x - safe.x) < 2.45 and at.y < safe.y + 2.58
			and at.y < lift.global_position.y - 0.31
	)
	if below or under:
		var landing: Vector3 = safe if core_taken or under else _last_floor
		if not landing.is_finite():
			landing = safe
		player.global_position = landing + Vector3.UP * 0.062
		player.velocity = Vector3.ZERO
		player.reset_physics_interpolation()
		dock_recoveries += 1
	elif not core_taken and player.is_on_floor() and at.y >= safe.y - 0.06:
		_last_floor = at
	_gate.set_docked(docked)


func _on_lift_finished() -> void:
	# A fall after opening the grate must not require a second lever pull.
	if stage == &"lift_up" and _recall_open:
		stage = &"open"
		_recall_open = false
	else:
		super._on_lift_finished()
	_gate.set_docked(stage == &"lift_ready")


func _on_evac_reached() -> void:
	if stage == &"open" and player.alive and not orders.active:
		_departing = true
		if not player.locked:
			_leave_platform()


func _set_carry(on: bool) -> void:
	# The existing objective strip carries the text on both phone layouts.
	# Do not overlay the original campaign's fixed-position core badge.
	core_hud.hide()
	carried.visible = on
	if on:
		_follow_carry()


func _follow_carry() -> void:
	# A strapped canister follows the shoulder without accumulating per-tick spin.
	carried.global_transform = player.global_transform.translated_local(Vector3(0.19, 1.2, 0.53))


func _cue(at: Vector3) -> void:
	# Reuse the two inherited voice and lamp slots. A subsequent call steals a
	# slot without a stale tween switching off the new cue during a checkpoint.
	var slot: int = _cue_i
	_cue_i = (_cue_i + 1) % 2
	var lamp: OmniLight3D = get_node("../Machines/CueLight_%d" % slot)
	var sound: AudioStreamPlayer3D = get_node("../Machines/CueSound_%d" % slot)
	lamp.global_position = at + Vector3(0, 2.4, 0)
	sound.global_position = at + Vector3(0, 1.5, 0)
	sound.play()
	_cue_until[slot] = _clock + cue_lead + 0.6


func _fade_calls() -> void:
	for slot in 2:
		if _cue_until[slot] < 0.0:
			continue
		var lamp: OmniLight3D = get_node("../Machines/CueLight_%d" % slot)
		var left: float = (_cue_until[slot] - _clock) / (cue_lead + 0.6)
		var strength: float = _settings.flash_strength if _settings != null else 1.0
		lamp.visible = left > 0.0 and strength > 0.0
		lamp.light_energy = 1.76 * strength * maxf(0.0, left)
		if left <= 0.0:
			_cue_until[slot] = -1.0


func _isolate() -> void:
	lift_down_seconds = isolated_seconds
	GameState.notify(&"archive.braked", "Shutters locked. Lift on reserve power.", {})


func _on_core_engaged() -> void:
	if core_taken or extract_progress >= 0.0:
		return
	extract_progress = 0.0
	extract_paused = false
	route_index = _route.size() - 1
	brake.set_enabled(false)
	_play_event("res://audio/sfx/world/door_locked_02.wav", core.global_position)
	_fire(&"extract", func() -> void:
		_wave(&"pit", {&"xeno": 2}, [0, 1])
		_wave(&"feed", {&"spitter": 1}, [3], 1.7)
		_wave(&"feed", {&"xeno": 2}, [0, 1], 3.0)
	)


func _update_extract(delta: float) -> void:
	if not player.locked:
		super._update_extract(delta)


func _on_core_taken() -> void:
	if core_taken:
		return
	core_taken = true
	_set_carry(true)
	stage = &"powering"
	_stage_t = 0.0
	last_ramp.move_to_open(ramp_seconds)
	ramp_link.enabled = false
	_play_event("res://audio/sfx/world/door_close_02.wav", core.global_position)
	_save_checkpoint(&"core", "Checkpoints/CP_core")
	_power_wave()
	_set_phase(&"escape")


func _power_wave() -> void:
	_fire(&"power", func() -> void:
		if brake.used:
			side_door.snap_closed()
			_wave(&"feed", {&"xeno": 2}, [2, 3], 2.4)
			_wave(&"feed", {&"xeno": 2}, [1, 0], 8.0)
		else:
			side_door.move_to_open(door_seconds)
			_play_event("res://audio/sfx/world/door_open_02.wav", side_door.global_position)
			_wave(&"side", {&"xeno": 2, &"bloater": 1}, [0, 1, 2])
			_wave(&"feed", {&"xeno": 1, &"spitter": 1}, [2, 3], 3.4)
			_wave(&"feed", {&"xeno": 2}, [1, 0], 5.8)
	)


func restore_checkpoint(new_player: FpsPlayer) -> void:
	if not has_checkpoint():
		return
	_departing = false
	_recall_open = false
	lift_sound.stop()
	event_sound.stop()
	for slot in 2:
		_cue_until[slot] = -1.0
		get_node("../Machines/CueLight_%d" % slot).hide()
		get_node("../Machines/CueSound_%d" % slot).stop()
	# A death can interrupt a moving gate between two Jolt syncs. The
	# restored mover's progress is final, but re-enabling sync in that
	# frame can bring back the previous collision pose. Leave only the
	# irreversible, settled parts unsynced. The lift still carries riders.
	if checkpoint_id == &"top" and lever.used:
		grate.sync_to_physics = false
	if core_taken:
		last_ramp.sync_to_physics = false
		side_door.sync_to_physics = false
	for id: StringName in seals:
		if _seal_open(id):
			seals[id].sync_to_physics = false
	super.restore_checkpoint(new_player)
	_last_floor = new_player.global_position
	if checkpoint_id == &"grate":
		# The base snapshot stores fired encounters, not the later ring index.
		route_index = 3
		extract_paused = false
		brake.reset_lever()
		brake.set_enabled(true)
		lift_down_seconds = _express_seconds
		step = Beat.GRATE
	else:
		if brake.used:
			side_door.snap_closed()
		if checkpoint_id == &"top":
			lift.snap_closed()
			if lever.used:
				grate.snap_open()
				stage = &"open"
				evac.set_state(&"hidden")
				evac.set_state(&"open")
				_set_phase(&"exit")
			else:
				stage = &"lever"
				lever.set_enabled(true)
		step = Beat.PLATFORM if checkpoint_id == &"top" else Beat.CYLINDER
	_gate.set_docked(stage in [&"lift_ready", &"lift_up"], true)
	orders.restore(step)


func _update_route() -> void:
	super._update_route()
	# A dash can clip the inside of the final corner without touching W6.
	if stage == &"descend" and route_index == 5 and _seal_open(&"r4"):
		var p: Vector3 = player.global_position
		if p.y < -4.6 and p.z > -7.0:
			route_index = 6


func _seal_waves(id: StringName) -> Array[StringName]:
	match id:
		&"r2":
			return [&"a1"]
		&"r3":
			return [&"a2", &"a3"]
		_:
			return [&"pit"]


func _check_triggers() -> void:
	# Each seal waits for every living or queued member on its own floor.
	# Keep the lower sleepers out of the seal total, and the lift guard separate.
	if stage == &"descend":
		if not _seal_open(&"r2"):
			_fire(&"feed_upper", _feed_upper)
			if route_index >= 1 or zone_of(player.global_position) == &"ring_high":
				_fire(&"a1", func() -> void: _wave(&"a1", {&"xeno": 3}, [0, 1, 2]))
		elif not _seal_open(&"r3") and (route_index >= 2 or player.global_position.x < 2.0):
			_fire(&"a2", func() -> void: _wave(&"a2", {&"xeno": 2, &"spitter": 1}, [0, 2, 1]))
			if grate_seen and _clock - _grate_seen_at > 0.7:
				_fire(&"a3", func() -> void: _wave(&"a3", {&"xeno": 2, &"bloater": 1}, [0, 1, 2]))
		elif _seal_open(&"r3") and not _seal_open(&"r4") and route_index >= 4:
			if route_index >= 5 or zone_of(player.global_position) == &"ring_low":
				_fire(&"pit", func() -> void: _wave(&"a4", {&"xeno": 2, &"spitter": 1}, [0, 1, 2]))
		if route_index >= 4:
			_fire(&"feed_low", _feed_low)
	elif stage == &"lift_up":
		_fire(&"ride", func() -> void: _wave(&"a2", {&"spitter": 1}, [1]))
		# The rim is stationary and has its own cue. Keep the moving deck
		# and the boarding gate clear until the car approaches this floor.
		if lift.progress() < 0.62:
			_fire(&"rim", func() -> void: _wave(&"rim", {&"xeno": 2}, [0, 1]))
	elif stage == &"open" or (stage == &"lever" and lever.used):
		_fire(&"hall", func() -> void: _wave(&"door", {&"xeno": 2}, [0, 1]))


func _feed_upper() -> void:
	_queue_spawn(_points(&"feed_up")[0], &"xeno", &"start", 0.15, 7.0)
	_queue_spawn(_points(&"feed_up")[1], &"xeno", &"start", 0.58, 7.0)
	_queue_spawn(_points(&"p1")[0], &"spitter", &"start", 0.4, 7.0)


func _feed_low() -> void:
	for i in 2:
		_queue_spawn(_points(&"feed")[i], &"xeno", &"feed", 0.2, 6.0)


func _sealed_target(id: StringName) -> Dictionary:
	var seal_id: StringName = sealed_ahead()
	var mark: Node3D = seals[seal_id]
	for segment: StringName in _seal_segments(seal_id):
		var enemy: Node3D = _first_alive(segment)
		if enemy != null:
			mark = enemy
			break
	var remaining: int = _seal_left(seal_id)
	return _info(id, GameText.text("archive.clear", "Clear the lock · {count} left", {"count": remaining}), mark)


func _descent(id: StringName) -> Dictionary:
	var p: Vector3 = player.global_position
	var text: String = GameText.text("archive.down", "Follow the brass rail down", {})
	var turn: Node3D = _next_waypoint()
	if route_index < 0:
		var below_ramp: bool = (24.5 - p.z) * 5.0 / 9.0 > p.y + 0.65
		if p.y < 1.2 and (p.x < 4.75 or p.z > 25.55 or below_ramp):
			text = GameText.text("archive.cross", "Cross the hall to the brass ramp", {})
			if p.x < 2.7 and p.z < 22.0:
				turn = _marks.get_node("HallCross")
			elif p.x < 4.15 and p.z < 24.55:
				turn = _marks.get_node("HallTurn")
			else:
				turn = _marks.get_node("RampFoot")
		elif p.z > 14.9 or p.y < 4.8:
			text = GameText.text("archive.up", "Climb to the registry", {})
			turn = _marks.get_node("RampHead")
	elif route_index == 0 and p.z > 7.25 and p.x < 7.7:
		turn = _marks.get_node("EastTurn")
	elif route_index == 2 and p.z < 7.6:
		text = GameText.text("archive.bars", "Follow the gallery to the grate", {})
		turn = _marks.get_node("WestTurn")
	return _info(id, text, turn)


func objective_info() -> Dictionary:
	if player == null:
		return super.objective_info()
	var id: StringName = current_step()
	match id:
		&"d54_m4_descend":
			return _descent(id)
		&"d54_m4_clear":
			return _sealed_target(id)
		&"d54_m4_core":
			if brake.used:
				return _info(id, GameText.text("archive.quiet", "Flank sealed · Extract clearance", {}), core)
			return _info(id, GameText.text("archive.direct", "Extract clearance · Fast lift", {}), core)
		&"d54_m4_extract":
			var data: Dictionary = {"percent": floori(extract_progress * 100.0)}
			var text: String = GameText.text("archive.record", "Hold the brass ring · {percent}%", data)
			if extract_paused:
				text = GameText.text("archive.return", "Return to the brass ring · {percent}%", data)
			return {"id": id, "text": text, "target": core, "progress": extract_progress}
		&"d54_m4_power":
			var count: Dictionary = {"percent": floori(lift.progress() * 100.0)}
			var text: String = GameText.text("archive.fast", "Freight lift descending · {percent}%", count)
			if brake.used:
				text = GameText.text("archive.slow", "Reserve power · lift at {percent}%", count)
			return {"id": id, "text": text, "target": _marks.get_node("LiftMouth"), "progress": lift.progress()}
		&"d54_m4_brute":
			var guard: Node3D = _lift_brute()
			return _info(id, GameText.text("archive.guard", "Defeat the lift keeper", {}), guard if guard != null else lift)
		&"d54_m4_lift":
			return _info(id, GameText.text("archive.board", "Step onto the freight lift", {}), lift)
		&"d54_m4_ride":
			var ride: Dictionary = _info(id, GameText.text("archive.ride", "Stay on the lift", {}), null)
			ride["progress"] = 1.0 - lift.progress()
			return ride
		&"d54_m4_lever":
			if lever.used:
				return _info(id, GameText.text("archive.rising", "Grate rising", {}), grate)
			return _info(id, GameText.text("archive.lever", "Pull the lever beside the grate", {}), lever)
		&"d54_m4_evac":
			return _info(id, GameText.text("archive.evac", "Return to the platform with the cylinder", {}), evac)
	return super.objective_info()
