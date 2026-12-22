class_name D55SiegeLiftMission
extends Node
## D55-M8: release the anchor brakes, board the physical siege lift, free both upper clamps,
## unfold the bridge, and enter the real exit trigger.

signal phase_changed(phase: StringName)
signal completed(stats: Dictionary)
signal checkpoint_reached(id: StringName)

const XENO_SCENE: PackedScene = preload("res://game/v2/enemies/Xeno.tscn")
const SPITTER_SCENE: PackedScene = preload("res://game/v2/enemies/XenoSpitter.tscn")
const ASCENT_BEATS: Array[float] = [2.2, 5.4, 8.6]

@export var lift_top_y: float = 13.25
@export var lift_speed: float = 1.25
@export var bridge_unfold_speed: float = 1.0
@export_group("Encounters")
@export var cue_seconds: float = 0.95
@export var spawn_stagger_seconds: float = 0.2

var phase: StringName = &"idle"
var stats: Dictionary = {}
var _player: FpsPlayer
var _level: GameLevel
var _anchor_left: D54LeverSwitch
var _anchor_right: D54LeverSwitch
var _clamp_left: D54LeverSwitch
var _clamp_right: D54LeverSwitch
var _bridge: AnimatableBody3D
var _lift: AnimatableBody3D
var _boarding_area: Area3D
var _exit: ExitElevator
var _clamp_left_visual: Node3D
var _clamp_right_visual: Node3D
var _encounters: Node3D
var _yard_west_spawn: Node3D
var _yard_east_spawn: Node3D
var _yard_spitter_spawn: Node3D
var _west_gallery_spawn: Node3D
var _east_gallery_spawn: Node3D
var _lift_port_west_spawn: Node3D
var _lift_port_east_spawn: Node3D
var _yard_west_cue: Node3D
var _yard_east_cue: Node3D
var _ascent_cues: Array[Node3D] = []
var _clock: float = 0.0
var _started: bool = false
var _finished: bool = false
var _board_pending: bool = false
var _return_phase: StringName = &""
var _dock_contested: bool = false
var _anchors_released: bool = false
var _clamp_left_released: bool = false
var _clamp_right_released: bool = false
var _bridge_open: bool = false
var _checkpoint: Dictionary = {}
var _lift_bottom_y: float = 0.0
var _bridge_stowed_angle: float = PI * 0.5
var _yard_cue_timer: float = -1.0
var _yard_spawned: bool = false
var _yard_cleared: bool = false
var _ascent_stage: int = 0
var _ascent_cue_stage: int = -1
var _ascent_cue_timer: float = -1.0
var _spawn_queue: Array[Dictionary] = []
var _spawn_queue_timer: float = 0.0


func _ready() -> void:
	_anchor_left = get_node("../Switches/AnchorLeft") as D54LeverSwitch
	_anchor_right = get_node("../Switches/AnchorRight") as D54LeverSwitch
	_clamp_left = get_node("../Switches/ClampLeft") as D54LeverSwitch
	_clamp_right = get_node("../Switches/ClampRight") as D54LeverSwitch
	_lift = get_node("../SetPieces/SiegeLift") as AnimatableBody3D
	_bridge = get_node("../SetPieces/Bridge") as AnimatableBody3D
	_boarding_area = get_node("../SetPieces/SiegeLift/BoardingArea") as Area3D
	_exit = get_node("../SetPieces/ExitElevator") as ExitElevator
	_encounters = get_node("../Encounters") as Node3D
	_clamp_left_visual = get_node("../SetPieces/ClampFrames/ClampLeft") as Node3D
	_clamp_right_visual = get_node("../SetPieces/ClampFrames/ClampRight") as Node3D
	_yard_west_spawn = get_node("../Markers/YardWestSpawn") as Node3D
	_yard_east_spawn = get_node("../Markers/YardEastSpawn") as Node3D
	_yard_spitter_spawn = get_node("../Markers/YardSpitterSpawn") as Node3D
	_west_gallery_spawn = get_node("../Markers/WestGallerySpawn") as Node3D
	_east_gallery_spawn = get_node("../Markers/EastGallerySpawn") as Node3D
	_lift_port_west_spawn = get_node("../SetPieces/SiegeLift/PortWestSpawn") as Node3D
	_lift_port_east_spawn = get_node("../SetPieces/SiegeLift/PortEastSpawn") as Node3D
	_yard_west_cue = get_node("../Cues/YardWestCue") as Node3D
	_yard_east_cue = get_node("../Cues/YardEastCue") as Node3D
	_ascent_cues = [
		get_node("../Cues/AscentWestCue") as Node3D,
		get_node("../SetPieces/SiegeLift/LiftEastCue") as Node3D,
		get_node("../Cues/AscentEastCue") as Node3D,
	]
	_anchor_left.pulled.connect(_on_anchor_left)
	_anchor_right.pulled.connect(_on_anchor_right)
	_clamp_left.pulled.connect(_on_clamp_left)
	_clamp_right.pulled.connect(_on_clamp_right)
	_boarding_area.body_entered.connect(_on_boarding_body_entered)
	_exit.reached.connect(_on_exit_reached)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	CombatEvents.player_damaged.connect(_on_player_damaged)


func start_mission(new_player: FpsPlayer) -> void:
	if _started:
		return
	_started = true
	var stager := get_node_or_null("../LoadStager")
	if stager != null:
		stager.call(&"begin")
	_player = new_player
	_level = get_parent() as GameLevel
	_clock = 0.0
	_lift_bottom_y = _lift.position.y
	_bridge_stowed_angle = _bridge.rotation.x
	_anchor_left.reset_lever()
	_anchor_right.reset_lever()
	_clamp_left.reset_lever()
	_clamp_right.reset_lever()
	_anchor_left.set_enabled(false)
	_anchor_right.set_enabled(false)
	_clamp_left.set_enabled(false)
	_clamp_right.set_enabled(false)
	_clamp_left_visual.visible = true
	_clamp_right_visual.visible = true
	_yard_cue_timer = cue_seconds
	_yard_spawned = false
	_yard_cleared = false
	_ascent_stage = 0
	_ascent_cue_stage = -1
	_ascent_cue_timer = -1.0
	_spawn_queue.clear()
	_spawn_queue_timer = 0.0
	_set_cue(_yard_west_cue, true)
	_set_cue(_yard_east_cue, true)
	_set_phase(&"yard")
	stats = {
		"mission_id": &"d55_siege_lift",
		"time": 0.0,
		"kills": 0,
		"melee_kills": 0,
		"damage_taken": 0.0,
		"armor_gained": 0.0,
		"peak_alive": 0,
		"seed": 5508,
		"enemies_spawned": 0,
		"encounters_cleared": 0,
		"ascent_waves_spawned": 0,
		"anchors_released": 0,
		"clamps_released": 0,
		"lift_distance": 0.0,
	}
	GameState.notify(&"d55.m8.yard_cue", "Movement on both sides. Clear the yard first.", {})


func _physics_process(delta: float) -> void:
	if not _started or _finished:
		return
	_clock += delta
	stats["time"] = _clock
	_process_spawn_queue(delta)
	_update_yard_encounter(delta)
	# A player walking off is never teleported, and cannot strand the platform upstairs.
	if phase in [&"ascent", &"clamps", &"exit"] and _player.is_on_floor():
		if _player.global_position.y < _lift.global_position.y - 0.65:
			if _return_phase == &"":
				_return_phase = phase
			_board_pending = false
			_set_phase(&"recall")
	if phase == &"recall":
		# Do not lower the deck onto someone standing beneath it.
		var local_foot: Vector3 = _lift.to_local(_player.global_position)
		if absf(local_foot.x) > 3.5 or absf(local_foot.z) > 4.5 or local_foot.y >= 0.0:
			_lift.position.y = move_toward(_lift.position.y, _lift_bottom_y, lift_speed * delta)
		if is_equal_approx(_lift.position.y, _lift_bottom_y):
			_board_pending = _boarding_area.overlaps_body(_player)
			_set_phase(&"board")
		return
	if _board_pending and phase == &"board":
		if (
				_player != null
				and is_instance_valid(_player)
				and _player.is_on_floor()
				and _is_over_lift_deck()
		):
			_board_pending = false
			_begin_ascent()
	if phase == &"ascent":
		if _return_phase in [&"", &"ascent"]:
			_update_ascent_encounters(delta)
		# Final winch catch: an idle rider cannot unlock the rampart by waiting out the ride.
		# At this height both galleries and the boarding party are within weapon reach.
		_dock_contested = _lift.position.y >= lift_top_y - 1.0 and (
				_alive_total() > 0 or not _spawn_queue.is_empty()
		)
		if _dock_contested:
			return
		_lift.position.y = move_toward(_lift.position.y, lift_top_y, lift_speed * delta)
		stats["lift_distance"] = absf(_lift.position.y - _lift_bottom_y)
		if is_equal_approx(_lift.position.y, lift_top_y):
			_lift.position.y = lift_top_y
			_clamp_left.set_enabled(true)
			_clamp_right.set_enabled(true)
			_set_phase(&"exit" if _return_phase == &"exit" else &"clamps")
			_return_phase = &""
			if phase == &"clamps":
				GameState.notify(&"d55.m8.lift_arrived", "Top of the outer wall. Release both clamps.", {})
	if phase == &"bridge":
		_bridge.rotation.x = move_toward(_bridge.rotation.x, 0.0, bridge_unfold_speed * delta)
		if absf(_bridge.rotation.x) <= 0.001:
			_bridge.rotation.x = 0.0
			_bridge_open = true
			_set_phase(&"exit")
			_save_checkpoint(&"m8_c")
			GameState.notify(&"d55.m8.bridge_open", "Clamps released. The bridge to the inner city is open.", {})


func _set_phase(next_phase: StringName) -> void:
	phase = next_phase
	phase_changed.emit(phase)


func objective_info() -> Dictionary:
	var target: Node3D = null
	var key: String = "d55.m8.obj.yard"
	var fallback: String = "Clear the yard to unlock both anchors"
	var progress: float = -1.0
	if phase == &"ascent" and _dock_contested:
		return {
			"id": phase,
			"text": GameText.text("d55.m8.obj.contested", "Clear the platforms and deck to unlock the upper winch"),
			"target": _nearest_live_enemy() if _nearest_live_enemy() != null else _lift,
			"progress": progress,
		}
	match phase:
		&"yard":
			target = _nearest_live_enemy()
			if target == null:
				target = _yard_west_spawn
			progress = 1.0 - float(_alive_in(&"yard")) / 3.0
		&"anchors":
			key = "d55.m8.obj.anchors"
			fallback = "Release both anchor brakes in the yard"
			target = _anchor_left if not _anchor_left.used else _anchor_right
			progress = float(int(_anchor_left.used) + int(_anchor_right.used)) / 2.0
		&"recall":
			key = "d55.m8.obj.recall"
			fallback = "Step off the ramp and wait for the lift to return"
			target = _boarding_area
		&"board":
			key = "d55.m8.obj.board"
			fallback = "Take the ramp onto the siege lift"
			target = _boarding_area
		&"ascent":
			key = "d55.m8.obj.ascent"
			fallback = "Stay on the lift and fend off the guards"
			target = _lift
			progress = inverse_lerp(_lift_bottom_y, lift_top_y, _lift.position.y)
		&"clamps":
			key = "d55.m8.obj.clamps"
			fallback = "Remove both upper clamps"
			target = _clamp_left if not _clamp_left_released else _clamp_right
			progress = float(int(_clamp_left_released) + int(_clamp_right_released)) / 2.0
		&"bridge":
			key = "d55.m8.obj.bridge"
			fallback = "Stand clear of the unfolding bridge"
			target = _bridge
			progress = 1.0 - clampf(_bridge.rotation.x / _bridge_stowed_angle, 0.0, 1.0)
		&"exit":
			key = "d55.m8.obj.exit"
			fallback = "Cross the bridge to the inner city lift"
			target = _exit
			progress = 1.0
		&"done":
			key = "d55.m8.obj.done"
			fallback = "Siege lift connected"
			target = _exit
			progress = 1.0
	return {
		"id": phase,
		"text": GameText.text(key, fallback, {}),
		"target": target,
		"progress": progress,
	}


func current_step() -> StringName:
	return phase


func player_on_lift() -> bool:
	return (
			_player != null
			and is_instance_valid(_player)
			and _player.is_on_floor()
			and _player.get_platform_velocity().y > 0.05
			and _is_over_lift_deck()
	)


func lift_position() -> Vector3:
	return _lift.global_position


func bridge_is_open() -> bool:
	return _bridge_open


func has_checkpoint() -> bool:
	return not _checkpoint.is_empty()


func restore_checkpoint(new_player: FpsPlayer) -> void:
	if _checkpoint.is_empty():
		return
	_clear_encounters()
	_player = new_player
	var saved_position: Vector3 = _checkpoint.get("position", Vector3.ZERO)
	var saved_yaw: float = float(_checkpoint.get("yaw", 0.0))
	_player.global_transform = Transform3D(Basis(Vector3.UP, saved_yaw), saved_position)
	_player.velocity = Vector3.ZERO
	_player.intent.clear()
	_anchors_released = bool(_checkpoint.get("anchors_released", false))
	_clamp_left_released = bool(_checkpoint.get("clamp_left_released", false))
	_clamp_right_released = bool(_checkpoint.get("clamp_right_released", false))
	_bridge_open = bool(_checkpoint.get("bridge_open", false))
	_lift.position.y = float(_checkpoint.get("lift_y", _lift_bottom_y))
	_bridge.rotation.x = float(_checkpoint.get("bridge_angle", _bridge_stowed_angle))
	_yard_cleared = bool(_checkpoint.get("yard_cleared", false))
	_yard_spawned = _yard_cleared
	_yard_cue_timer = -1.0
	_ascent_stage = int(_checkpoint.get("ascent_stage", 0))
	_ascent_cue_stage = -1
	_ascent_cue_timer = -1.0
	_spawn_queue.clear()
	_spawn_queue_timer = 0.0
	_set_cue(_yard_west_cue, false)
	_set_cue(_yard_east_cue, false)
	for cue in _ascent_cues:
		_set_cue(cue, false)
	if _anchors_released:
		_anchor_left.mark_used()
		_anchor_right.mark_used()
	else:
		_anchor_left.reset_lever()
		_anchor_right.reset_lever()
	if _clamp_left_released:
		_clamp_left.mark_used()
	else:
		_clamp_left.reset_lever()
	if _clamp_right_released:
		_clamp_right.mark_used()
	else:
		_clamp_right.reset_lever()
	_anchor_left.set_enabled(_anchors_released)
	_anchor_right.set_enabled(_anchors_released)
	_clamp_left.set_enabled(_lift.position.y >= lift_top_y - 0.01)
	_clamp_right.set_enabled(_lift.position.y >= lift_top_y - 0.01)
	_clamp_left_visual.visible = not _clamp_left_released
	_clamp_right_visual.visible = not _clamp_right_released
	_set_clamp_collision(_clamp_left_visual, _clamp_left_released)
	_set_clamp_collision(_clamp_right_visual, _clamp_right_released)
	stats["clamps_released"] = int(_clamp_left_released) + int(_clamp_right_released)
	_board_pending = false
	_return_phase = &""
	_dock_contested = false
	_finished = false
	_set_phase(StringName(_checkpoint.get("phase", &"board")))
	if phase == &"board" and StringName(_checkpoint.get("id", &"")) == &"m8_b":
		_board_pending = true


func _update_yard_encounter(delta: float) -> void:
	if phase != &"yard":
		return
	if not _yard_spawned:
		_yard_cue_timer -= delta
		if _yard_cue_timer <= 0.0:
			_spawn_yard_wave()
		return
	if _alive_in(&"yard") == 0:
		_finish_yard_encounter()


func _spawn_yard_wave() -> void:
	if _yard_spawned:
		return
	_yard_spawned = true
	_set_cue(_yard_west_cue, false)
	_set_cue(_yard_east_cue, false)
	_queue_enemy(&"xeno", _yard_west_spawn, &"yard")
	_queue_enemy(&"xeno", _yard_east_spawn, &"yard")
	_queue_enemy(&"spitter", _yard_spitter_spawn, &"yard")
	GameState.notify(&"d55.m8.yard_attack", "Spitter to the west. Watch both flanks!", {})


func _finish_yard_encounter() -> void:
	if _yard_cleared:
		return
	_yard_cleared = true
	_anchor_left.set_enabled(true)
	_anchor_right.set_enabled(true)
	stats["encounters_cleared"] = int(stats["encounters_cleared"]) + 1
	_set_phase(&"anchors")
	GameState.notify(&"d55.m8.yard_clear", "Yard clear. Release the brakes on both sides.", {})


func _update_ascent_encounters(delta: float) -> void:
	if _ascent_cue_stage >= 0:
		_ascent_cue_timer -= delta
		if _ascent_cue_timer <= 0.0:
			var stage: int = _ascent_cue_stage
			_spawn_ascent_wave(stage)
			_set_cue(_ascent_cues[stage], false)
			_ascent_stage = stage + 1
			_ascent_cue_stage = -1
			_ascent_cue_timer = -1.0
		return
	if _ascent_stage >= ASCENT_BEATS.size():
		return
	if _lift.position.y < ASCENT_BEATS[_ascent_stage]:
		return
	_ascent_cue_stage = _ascent_stage
	_ascent_cue_timer = cue_seconds
	_set_cue(_ascent_cues[_ascent_cue_stage], true)
	var cue_text: String = [
		"Acid splashing on the left platform",
		"The east hatch on the lift is opening",
		"Enemies on the right wall platform",
	][_ascent_cue_stage]
	var cue_key: StringName = StringName("d55.m8.ascent_cue_%d" % _ascent_cue_stage)
	GameState.notify(cue_key, cue_text, {})


func _spawn_ascent_wave(stage: int) -> void:
	match stage:
		0:
			_queue_enemy(&"spitter", _west_gallery_spawn, &"ascent_west")
		1:
			_queue_enemy(&"xeno", _lift_port_east_spawn, &"ascent_east")
		2:
			_queue_enemy(&"spitter", _east_gallery_spawn, &"ascent_east")
			_queue_enemy(&"xeno", _lift_port_west_spawn, &"ascent_east")
	stats["ascent_waves_spawned"] = int(stats["ascent_waves_spawned"]) + 1


func _queue_enemy(kind: StringName, marker: Node3D, segment: StringName) -> void:
	_spawn_queue.append({ "kind": kind, "marker": marker, "segment": segment })


func _process_spawn_queue(delta: float) -> void:
	if _spawn_queue.is_empty():
		return
	_spawn_queue_timer -= delta
	if _spawn_queue_timer > 0.0:
		return
	var item: Dictionary = _spawn_queue.pop_front()
	var marker: Node3D = item["marker"] as Node3D
	var kind: StringName = StringName(item["kind"])
	var segment: StringName = StringName(item["segment"])
	_spawn_enemy(kind, marker, segment)
	_spawn_queue_timer = spawn_stagger_seconds


func _spawn_enemy(kind: StringName, marker: Node3D, segment: StringName) -> Node3D:
	var packed: PackedScene = SPITTER_SCENE if kind == &"spitter" else XENO_SCENE
	var enemy: Node3D = packed.instantiate() as Node3D
	enemy.name = "M8_%s_%d" % [String(kind), int(stats["enemies_spawned"])]
	enemy.set_meta(&"m8_segment", segment)
	enemy.set_meta(&"kind", kind)
	_encounters.add_child(enemy)
	enemy.global_position = marker.global_position
	var to_player: Vector3 = _player.global_position - marker.global_position
	enemy.rotation.y = atan2(-to_player.x, -to_player.z)
	GameState.register_enemies(1)
	if enemy.has_method(&"setup_swarm"):
		enemy.call(&"setup_swarm", _player, false, Vector3.INF)
	elif enemy.has_method(&"_notice"):
		enemy.call(&"_notice", _player)
	stats["enemies_spawned"] = int(stats["enemies_spawned"]) + 1
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), _alive_total())
	return enemy


func _alive_total() -> int:
	var count: int = 0
	for node in _encounters.get_children():
		if node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			count += 1
	return count


func _alive_in(segment: StringName) -> int:
	var count: int = 0
	for item in _spawn_queue:
		if StringName(item["segment"]) == segment:
			count += 1
	for node in _encounters.get_children():
		if (
				node.get_meta(&"m8_segment", &"") == segment
				and node.has_method(&"is_alive")
				and bool(node.call(&"is_alive"))
		):
			count += 1
	return count


func _nearest_live_enemy() -> Node3D:
	var nearest: Node3D = null
	var nearest_distance: float = INF
	if _player == null:
		return null
	for node in _encounters.get_children():
		if not node.has_method(&"is_alive") or not bool(node.call(&"is_alive")):
			continue
		var enemy: Node3D = node as Node3D
		var distance: float = _player.global_position.distance_squared_to(enemy.global_position)
		if distance < nearest_distance:
			nearest = enemy
			nearest_distance = distance
	return nearest


func _clear_encounters() -> void:
	if _encounters == null:
		return
	_spawn_queue.clear()
	for node in _encounters.get_children():
		node.queue_free()


func _set_cue(cue: Node3D, active: bool) -> void:
	cue.visible = active
	var light: OmniLight3D = cue.get_node_or_null("Light") as OmniLight3D
	if light != null:
		light.light_energy = 1.2 if active else 0.0


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	if enemy == null or not _encounters.is_ancestor_of(enemy):
		return
	stats["kills"] = int(stats["kills"]) + 1
	if info != null and info.is_melee and info.weapon_id != &"parry":
		stats["melee_kills"] = int(stats["melee_kills"]) + 1
	if enemy.get_meta(&"m8_segment", &"") == &"yard" and _alive_in(&"yard") == 0:
		_finish_yard_encounter()


func _on_player_damaged(amount: float, _from: Vector3, _source: StringName) -> void:
	if _player != null and phase != &"done":
		stats["damage_taken"] = float(stats["damage_taken"]) + amount


func _on_anchor_left() -> void:
	_on_anchor_released()


func _on_anchor_right() -> void:
	_on_anchor_released()


func _on_anchor_released() -> void:
	if phase != &"anchors" or _anchors_released:
		return
	if not _anchor_left.used or not _anchor_right.used:
		return
	_anchors_released = true
	stats["anchors_released"] = 2
	_set_phase(&"board")
	_save_checkpoint(&"m8_a")
	GameState.notify(&"d55.m8.anchors_released", "Brakes released. Take the ramp to the lift.", {})


func _on_boarding_body_entered(body: Node3D) -> void:
	if phase == &"board" and body == _player:
		_board_pending = true


func _begin_ascent() -> void:
	if phase != &"board" or not _anchors_released:
		return
	if _return_phase == &"":
		_save_checkpoint(&"m8_b", &"board")
	_set_phase(&"ascent")
	GameState.notify(&"d55.m8.ascent", "Lift rising. Stay aboard and hold off the attackers.", {})


func _on_clamp_left() -> void:
	if phase != &"clamps" or _clamp_left_released:
		return
	_clamp_left_released = true
	_clamp_left_visual.visible = false
	_set_clamp_collision(_clamp_left_visual, true)
	stats["clamps_released"] = int(stats["clamps_released"]) + 1
	_try_unfold_bridge()


func _on_clamp_right() -> void:
	if phase != &"clamps" or _clamp_right_released:
		return
	_clamp_right_released = true
	_clamp_right_visual.visible = false
	_set_clamp_collision(_clamp_right_visual, true)
	stats["clamps_released"] = int(stats["clamps_released"]) + 1
	_try_unfold_bridge()


func _set_clamp_collision(node: Node, disabled: bool) -> void:
	for child in node.find_children("*", "CollisionShape3D", true, false):
		(child as CollisionShape3D).set_deferred(&"disabled", disabled)


func _try_unfold_bridge() -> void:
	if phase != &"clamps" or not _clamp_left_released or not _clamp_right_released:
		return
	_set_phase(&"bridge")
	_bridge_open = false
	GameState.notify(&"d55.m8.clamps_released", "Both clamps released. Bridge unfolding.", {})


func _on_exit_reached() -> void:
	if phase != &"exit" or _finished:
		return
	_finished = true
	_set_phase(&"done")
	stats["time"] = _clock
	completed.emit(stats.duplicate(true))


func _save_checkpoint(id: StringName, saved_phase: StringName = &"") -> void:
	if _player == null or not is_instance_valid(_player):
		return
	_checkpoint = {
		"id": id,
		"phase": phase if saved_phase == &"" else saved_phase,
		"position": _player.global_position,
		"yaw": _player.rotation.y,
		"anchors_released": _anchors_released,
		"clamp_left_released": _clamp_left_released,
		"clamp_right_released": _clamp_right_released,
		"bridge_open": _bridge_open,
		"lift_y": _lift.position.y,
		"bridge_angle": _bridge.rotation.x,
		"yard_cleared": _yard_cleared,
		"ascent_stage": _ascent_stage,
	}
	checkpoint_reached.emit(id)


func _is_over_lift_deck() -> bool:
	if _player == null:
		return false
	var deck_collision := _lift.get_node_or_null("DeckCollision") as CollisionShape3D
	if deck_collision == null or not deck_collision.shape is BoxShape3D:
		return false
	var deck_shape := deck_collision.shape as BoxShape3D
	var half_size: Vector3 = deck_shape.size * 0.5
	var local: Vector3 = _lift.to_local(_player.global_position)
	var deck_top: float = deck_collision.position.y + half_size.y
	return (
			absf(local.x) <= half_size.x - 0.2
			and absf(local.z) <= half_size.z - 0.2
			and absf(local.y - deck_top) <= 0.4
	)
