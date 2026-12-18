extends "res://game/d54/m2_foundry/foundry_cut_mission.gd"
## The Grey Line shares the foundry's valve rules, encounter triggers and save points.
## Only this inherited scene stages the radio exchanges and tracks local wayfinding.

signal staging(active: bool)

enum Step {
	ARRIVAL = 20,
	STEAM,
	LIFT,
	COOLING,
	TERMINUS,
}

const FIELD = preload("res://game/induction/field_mission.gd")
const MOLTEN: ShaderMaterial = preload("res://assets/v2_foundry/materials/v2f_molten.tres")
const QUENCHED: ShaderMaterial = preload(COLD_CORE)

var step: int = -1
var _film_time: float = 0.0
var _cooling: ShaderMaterial
var _exiting: bool = false
var gate_held: bool = false
var return_wheel: StringName = &""
var _checking: bool = false

@onready var orders: Node3D = $"../Orders"
@onready var _route: Node3D = $"../Waypoints"
@onready var _turn: Control = $"../Orders/HudLayer/Turn"


func _physics_process(delta: float) -> void:
	if orders.active:
		_advance_machines(orders.elapsed)
		return
	if player == null or not player.alive or get_tree().paused:
		return
	super._physics_process(delta)
	if not player.alive or player.locked:
		return
	if _exiting:
		_begin(Step.TERMINUS)
	elif shut_order.size() == 1 and step == Step.ARRIVAL:
		_begin(Step.STEAM if shut_order[0] == &"high" else Step.LIFT)
	elif shut_order.size() == 2 and step < Step.COOLING and not gate_held:
		_start_core()


func start_mission(new_player: FpsPlayer) -> void:
	super.start_mission(new_player)
	stats["mission_id"] = &"field_foundry"
	# The old campaign's shared popups teach different controls and track first use.
	_debuts = { &"spitter": true, &"bloater": true, &"elite": true }
	_melee_hint_shown = true
	orders.finished.connect(_resume)
	orders.rotation_pause.connect(staging.emit)
	_turn.visibility_changed.connect(_sync_motion)
	orders.dialogue_hold_changed.connect(_sync_motion)
	i18n.language_changed.connect(_localize_valves)
	_localize_valves()
	if return_wheel in [&"low", &"high"]:
		_return_to_wheels()
		return
	_begin(Step.ARRIVAL)
	if orders.preparing:
		# The original campaign starts this after the first encounter. Here
		# the paused title is long enough for all fifteen offscreen draws.
		_prewarm_started = true
		$"../MonsterPrewarm".begin()


## Restore a position, never a ticket. A new game process has no previous
## actors or inventory to reinstate. Match the normal checkpoint geometry
## and ask the Host at the same boundary before starting any cooling.
func _return_to_wheels() -> void:
	var last: StringName = &"high" if return_wheel == &"low" else &"low"
	shut_order.assign([return_wheel, last])
	for id: StringName in shut_order:
		(valves[id] as FoundryValve).mark_open()
	stats["valves_shut"] = 2
	stats["valve_order"] = "%s,%s" % [return_wheel, last]
	step = Step.STEAM if return_wheel == &"high" else Step.LIFT
	_start_spawned = true
	_low_first_deck_seen = return_wheel == &"low"
	fired[&"tunnel"] = true
	_save_checkpoint(StringName("m2_valve_%s" % last), "Checkpoints/CP_%s" % last)
	super.restore_checkpoint(player)
	return_wheel = &""
	_start_core()


func _localize_valves() -> void:
	(valves[&"high"] as FoundryValve).display_name = i18n.text("rail.high", "high valve", {})
	(valves[&"low"] as FoundryValve).display_name = i18n.text("rail.low", "low valve", {})


func _scene_for(kind: StringName) -> PackedScene:
	if FIELD.CREATURES.has(kind):
		return FIELD.CREATURES[kind]
	return super._scene_for(kind)


func _spawn_start() -> void:
	# Stagger scavengers below the fork. The inherited queue only releases
	# one opening actor per frame and supplies the original feeding behaviour.
	var delay: float = 0.08
	for anchor: Node3D in $"../Forecourt".get_children():
		_queue_spawn(anchor.global_position, &"xeno", &"start", delay)
		_queue.back()["wake"] = 6.0
		delay += 0.15
	super._spawn_start()


func _wave(
		room: StringName,
		wave: Dictionary,
		point_ids: Array,
		segment: StringName = &""
) -> void:
	# Extend the finite, checkpoint-owned groups. No changes to valve turns,
	# the elite count, trigger ownership or the route-specific cues.
	super._wave(room, wave, point_ids, segment)
	if not wave.has(&"xeno") or point_ids.is_empty():
		return
	var points: Array[Vector3] = _points(room)
	if points.is_empty():
		return
	var count: int = 0
	for amount: int in wave.values():
		count += amount
	var tag: StringName = segment if segment != &"" else room
	var extra: int = 1 if room in [&"pump", &"tunnel"] else 2
	# The rear pair trails the original group, keeping the narrow pump
	# entrance passable and preserving the lead guard's attack tell.
	var at: float = cue_lead + spawn_stagger * float(count - 1) + 0.85
	for index in extra:
		var door: int = int(point_ids[index % point_ids.size()]) % points.size()
		_queue_spawn(points[door], &"xeno", tag, at + 0.52 * index)


func _begin(next: int) -> void:
	_exiting = false
	step = next
	_film_time = 0.0
	staging.emit(true)
	# Keep enemy logic, contacts, timers and the mission clock frozen. Only the
	# machine shown in the film may move in the otherwise paused scene.
	process_mode = Node.PROCESS_MODE_ALWAYS
	for part: AnimatableBody3D in [deck, core_door]:
		part.sync_to_physics = false
	orders.play_order(step, player)
	_sync_motion()


func _sync_motion() -> void:
	# Let the world resume its ordinary pause rules when a call is on hold.
	var mode: ProcessMode = (
			Node.PROCESS_MODE_ALWAYS if orders.active and not _turn.visible and not orders.dialogue_held()
			else Node.PROCESS_MODE_INHERIT
	)
	steam_wall.process_mode = mode
	core_plume.process_mode = mode
	event_sound.process_mode = mode


func _resume() -> void:
	for part: AnimatableBody3D in [deck, core_door]:
		part.sync_to_physics = true
	_sync_motion()
	process_mode = Node.PROCESS_MODE_INHERIT
	if step == Step.TERMINUS:
		super._on_exit_reached()
		return
	staging.emit(false)


## Consume the same clock as the picture. The simulation is paused, including the
## movers' own physics callbacks. A skip leaves the real movers at their current
## pose and the base mission completes the remaining travel in gameplay time.
func _advance_machines(time: float) -> void:
	var dt: float = time - _film_time
	if dt <= 0.0:
		return
	_film_time = time
	if deck.is_moving():
		deck.call(&"_physics_process", dt)
	if core_state != &"cooling":
		return
	_core_t += dt
	_update_core_colour(clampf(_core_t / maxf(core_cool_seconds, 0.01), 0.0, 1.0))
	if core_door.is_moving():
		core_door.call(&"_physics_process", dt)
	elif _core_t >= core_cool_seconds and not core_door.is_open():
		core_door.move_to_open(door_seconds)
		_play_event("res://audio/sfx/world/door_open_02.wav", core_door.global_position)


func _update_valve(delta: float) -> void:
	# Do not advance the physical machine past its first camera mark during a
	# finisher. The player still has to finish the turn when control comes back.
	if player.locked:
		return
	# Reinforcements follow actual wheel travel. A dash out preserves the
	# remaining interval and leaves guards already in the room active.
	var wheel: FoundryValve = valves[active_valve]
	if not wheel.in_hold_range(player):
		if not wheel.paused:
			wheel.set_state(wheel.progress, true)
		return
	super._update_valve(delta)


## The second wheel already saved both routes. Stop before the first tick
## of cooling, the door mover, the final wave and the radio cut. A declined
## request leaves this same scene paused behind the main menu.
func _start_core() -> void:
	if gate_held or core_state != &"hot":
		return
	gate_held = true
	staging.emit(true)
	if shut_order.size() == 2:
		player.get_parent().settings.mark_furnace(shut_order[0])
	resume_gate.call_deferred()


func resume_gate() -> void:
	if _checking or not gate_held or not is_inside_tree():
		return
	_checking = true
	var game: Node = player.get_parent()
	game.get_node("AudioDirector").stop_combat_cues()
	game.get_node("RelayCast/ImpactSound").stop_combat_cues()
	var allowed: bool = await game.ticket.request(2)
	if not is_inside_tree() or game.level != level:
		return
	_checking = false
	if not allowed:
		game.open_main_menu()
		return
	gate_held = false
	_admit_core()
	_begin(Step.COOLING)


func _admit_core() -> void:
	super._start_core()
	_cooling = MOLTEN.duplicate()
	for mesh: MeshInstance3D in core_glow.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = _cooling


func _update_core_colour(t: float) -> void:
	super._update_core_colour(t)
	if _cooling == null:
		return
	if t >= 1.0:
		for mesh: MeshInstance3D in core_glow.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = QUENCHED
		_cooling = null
		return
	var ratio: float = smoothstep(0.04, 0.94, t)
	for key: StringName in [&"hot_color", &"core_color", &"crust_tint"]:
		var hot: Color = MOLTEN.get_shader_parameter(key)
		var cold: Color = QUENCHED.get_shader_parameter(key)
		_cooling.set_shader_parameter(key, hot.lerp(cold, ratio))
	for key: StringName in [&"flow_speed", &"glow_energy"]:
		var hot: float = MOLTEN.get_shader_parameter(key)
		var cold: float = QUENCHED.get_shader_parameter(key)
		_cooling.set_shader_parameter(key, lerpf(hot, cold, ratio))


func _on_exit_reached() -> void:
	if core_state == &"open" and player.alive and not orders.active and step == Step.COOLING:
		_exiting = true
		if not player.locked:
			_begin(Step.TERMINUS)


func restore_checkpoint(new_player: FpsPlayer) -> void:
	if not has_checkpoint() or gate_held:
		return
	_exiting = false
	super.restore_checkpoint(new_player)
	# A checkpoint after both valves must never replay the cooling film or award.
	step = Step.STEAM if shut_order[0] == &"high" else Step.LIFT
	if shut_order.size() == 2:
		step = Step.COOLING
	orders.restore(step)


## Point to the next turn on the player's floor. A direct arrow to the nearest
## valve would send the player through a hot steam wall or a railing.
func objective_info() -> Dictionary:
	var id: StringName = current_step()
	if player == null:
		return _fork(id)
	var p: Vector3 = player.global_position
	match id:
		&"d54_m2_valves":
			return _first_leg(id, p)
		&"d54_m2_second":
			return _cross_floor(id, p) if shut_order[0] == &"high" else _take_deck(id, p)
		&"d54_m2_core":
			if core_door.is_moving():
				return _info(id, i18n.text("rail.door", "Central door opening", {}), core_door)
		&"d54_m2_exit":
			return _to_core(id, p)
	return super.objective_info()


func _first_leg(id: StringName, p: Vector3) -> Dictionary:
	if p.y >= 3.6 or (p.x > 25.5 and p.z > 42.6 and p.y >= 1.95):
		return _upstairs(id, p)
	if p.y >= 1.8 and p.z > 43.0:
		return _fork(id)
	if p.z > 10.5 and p.x < -0.5:
		return _info(
				id,
				i18n.text("rail.tunnel", "Follow the pipes. Turn right for the pumps.", {}),
				_route.get_node("TunnelNorth")
		)
	if p.z > 25.0:
		var message: String = i18n.text("rail.left", "Take the west tunnel to the pumps", {})
		if p.z < 33.0:
			message = i18n.text("rail.steam", "Avoid the steam. Take the west tunnel.", {})
		return _info(id, message, _route.get_node("TunnelSouth"))
	return _pump(id, p)


func _cross_floor(id: StringName, p: Vector3) -> Dictionary:
	if p.y > 2.1 or (p.z > 43.75 and p.x > 23.5 and p.y >= 1.85):
		var mark: Node3D = _route.get_node("GalleryRamp")
		if p.z < 15.4 and p.x < 32.5:
			mark = _route.get_node("GalleryTurn")
		elif p.z > 43.75:
			mark = _route.get_node("LowerRamp")
		return _info(id, i18n.text("rail.back", "Double back to the entry ramp", {}), mark)
	if p.z > 25.5:
		return _info(id, i18n.text("rail.cross", "Steam off. Cross the lower floor.", {}), _route.get_node("SteamPass"))
	return _pump(id, p)


func _take_deck(id: StringName, p: Vector3) -> Dictionary:
	if p.y > 4.5 and second_route_reached():
		return _upstairs(id, p)
	if p.x < 9.6 and p.z < 14.6:
		return _info(id, i18n.text("rail.leave", "Side door to service deck", {}), _route.get_node("PumpMouth"))
	if p.z < 18.6 and p.x < 14.5:
		return _info(id, i18n.text("rail.face", "Go round to the front of the core", {}), _route.get_node("WestBend"))
	if not deck.is_open():
		return _info(id, i18n.text("rail.lift", "Service deck rising", {}), _route.get_node("DeckFoot"))
	if p.x < 20.0 and p.y < 1.0:
		return _info(id, i18n.text("rail.foot", "Reach the foot of the service deck", {}), _route.get_node("DeckFoot"))
	var mark: Node3D = _route.get_node("DeckHead") if p.y < 4.5 else _route.get_node("DeckFoot")
	return _info(id, i18n.text("rail.deck", "Climb the service deck to the gallery", {}), mark)


func _to_core(id: StringName, p: Vector3) -> Dictionary:
	if p.y > 0.45 and p.x > 22.0:
		var mark: Node3D = _route.get_node("DeckFoot")
		if p.y > 4.5 and absf(p.z - 22.0) > 1.5:
			mark = _route.get_node("DeckHead")
			if p.z < 15.4 and p.x < 32.5:
				mark = _route.get_node("GalleryTurn")
		return _info(id, i18n.text("rail.return", "Descend the service deck to the core", {}), mark)
	if p.x < 9.6 and p.z < 14.6:
		return _info(id, i18n.text("rail.walk", "Leave the pump room for the central door", {}), _route.get_node("PumpMouth"))
	if p.z < 18.6 and p.x < 14.5:
		return _info(id, i18n.text("rail.face", "Go round to the front of the core", {}), _route.get_node("WestBend"))
	if p.x < 15.0 or p.x > 21.5:
		return _info(id, i18n.text("rail.face", "Go round to the front of the core", {}), _route.get_node("CoreFace"))
	return _info(id, i18n.text("rail.home", "Pass through the door to the station", {}), exit_zone)


func _fork(id: StringName) -> Dictionary:
	return _info(id, i18n.text("rail.fork", "Valves · upper right, lower left", {}), null)


func _pump(id: StringName, p: Vector3) -> Dictionary:
	# The pump door cuts the east wall between z=5 and z=9. Keep the
	# direction clear of both jambs until the player has crossed the wall.
	# The same objective string survives combat knockback at the threshold.
	if p.x >= 8.25 or p.z >= 14.6:
		var side: String = "PumpInside"
		if p.z >= 14.6 or (p.x > 9.55 and absf(p.z - 7.0) > 1.15):
			side = "PumpMouth"
		return _info(id, i18n.text("rail.pump", "Find the pump room side door", {}), _route.get_node(side))
	return _info(id, i18n.text("rail.shut_low", "Shut the low valve by the pumps", {}), valves[&"low"])


func _upstairs(id: StringName, p: Vector3) -> Dictionary:
	if p.z > 42.6 and p.x < 32.5:
		return _info(id, i18n.text("rail.turn", "Follow the gallery. Turn left onto the gantry.", {}), _route.get_node("GalleryRamp"))
	if p.z > 15.0:
		return _info(id, i18n.text("rail.turn", "Follow the gallery. Turn left onto the gantry.", {}), _route.get_node("GalleryTurn"))
	return _info(id, i18n.text("rail.shut_high", "Shut the high valve on the gantry", {}), valves[&"high"])
