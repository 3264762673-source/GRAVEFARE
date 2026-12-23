extends "res://tests/seven/cg_free_route.gd"
## Scripted QA, not a playthrough or proof of access. Real menu, input, crossings,
## encounters and HUD. Never submit an interaction with the second valve.
## -- --language=en --v2-seed=54 seed=5402 route=direct order=high_low quality=high
## Alternate order=low_high. Add shots=on for diagnostic stills.

const BRANCH := { "vent": "F04H", "above": "F04L" }

var _upper: bool
var _first: Node3D
var _second: Node3D
var _guard_card: String
var _reticle: Control
var _stop := "timeout"
var _events: Dictionary = {}
var _elite_hits: int
var _elite_kills: int
var _guard_entry := -1.0
var _arms_visible: bool = true
var _second_draws: int
var _guard_rounds: Array[Dictionary] = []
var _contacts: Array[Dictionary] = []
var _image_draws: Dictionary = {}
var _closed_at := -1.0
var _jets: MeshInstance3D


func _result_marker() -> String:
	return "CG_APPROACH_RESULT"


func _card_id(key: String) -> String:
	return BRANCH.get(key, super._card_id(key))


func _play() -> void:
	var branch: String = _arg("order", "")
	u.check(
			_route == "direct" and branch in ["high_low", "low_high"],
			"direct route and explicit order"
	)
	if not u.failures.is_empty():
		return
	_upper = branch == "high_low"
	order.assign([&"high", &"low"] if _upper else [&"low", &"high"])
	_guard_card = "F05L" if _upper else "F05H"
	_guide = true
	u.data.merge(
			{
				"mode": "scripted_qa",
				"order": branch,
				"events": _events,
				"guard_rounds": _guard_rounds,
				"elite_contacts": _contacts,
				"image_draws": _image_draws,
				"guidance": _turns,
				"legs": legs,
				"checkpoints": checkpoints,
				"valves": pilot_valve_records,
			}
	)
	await super._play()


func _fork() -> void:
	await super._fork()
	super._audit()
	if not u.failures.is_empty():
		return
	_first = mission.valves[order[0]]
	_second = mission.valves[order[1]]
	hud = game.get_node("HudLayer/Hud")
	_reticle = hud.get_node("Crosshair")
	_jets = level.get_node("SteamVeil/Vents")
	_note("fork")
	var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
	for tick: int in 7200:
		await physics_frame
		if paused or orders.active or not player.alive or mission.gate_held or _second.started:
			_stop = "play_interrupted"
			break
		if NavigationServer3D.map_get_iteration_id(player.get_world_3d().navigation_map) == 0:
			continue
		_game_t += dt
		_visit()
		_pilot(dt)
		if _first.started and not _first.opened and not player.locked:
			_frame_first(dt)
		if _upper and _closed_at > 0.0 and _game_t - _closed_at < 1.3 and not player.locked:
			_check_floor(dt)
		# Restrict even an inherited interaction to the still-unstarted first wheel.
		if intent.interact and (_first.started or player.interact_target() != _first):
			intent.interact = false
		_track_pilot_metrics(dt)
		if _stop == "second_in_reach":
			break
	intent.clear()
	if _stop == "second_in_reach":
		# Observe a completed render of the actual prompt with input released.
		if _rendered:
			await RenderingServer.frame_post_draw
		else:
			await process_frame
	_note(_stop)
	if _screens:
		_save_card(_guard_card, "in_reach")


func _detach(tag: String) -> void:
	super._detach("approach_stop" if tag == "fork_stop" else tag)


func _frame_first(dt: float) -> void:
	# The pump-room fight can push the operator behind the plinth. Step
	# back round it while still in reach, then glance up at the reader.
	if not _upper and player.global_position.z < _first.global_position.z + 1.8:
		super._walk_to_goal(_first.global_position + Vector3(-1, 0, 2.4), dt, false)
		intent.sprint = false
	if _first.progress >= 0.80:
		intent.look = Vector2.ZERO
		intent.fire = false
		intent.melee = false
		_aim_at(_first.aim_point(), dt, false)
		intent.look = intent.look.limit_length(deg_to_rad(220.0) * dt)


func _check_floor(dt: float) -> void:
	# Look down the steam line on the way out, yielding to close threats.
	if (
			is_instance_valid(_target)
			and player.global_position.distance_to(_target.global_position) < 4.0
	):
		return
	intent.look = Vector2.ZERO
	intent.fire = false
	intent.melee = false
	var pass_mark: Vector3 = level.get_node("Waypoints/SteamPass").global_position
	var floor_jet := Vector3(pass_mark.x + 10, 1.8, pass_mark.z + 2.9)
	var facing: bool = _aim_at(floor_jet, dt, false)
	intent.look = intent.look.limit_length(deg_to_rad(210.0) * dt)
	if facing and not _events.has("floor"):
		_note("floor")


func _maybe_interact(valve: Node3D) -> void:
	if valve == _first and not _first.started and mission.shut_order.is_empty():
		super._maybe_interact(valve)
		return
	if valve != _second or not _first.opened or player.locked:
		return
	var aim: Vector3 = valve.aim_point()
	if player.global_position.distance_to(valve.global_position) > 2.65:
		return
	intent.look = Vector2.ZERO
	intent.move = Vector2.ZERO
	intent.fire = false
	if (
			_aim_at(aim, 1.0 / float(Engine.physics_ticks_per_second), false)
			and player.interact_target() == valve
	):
		_stop = "second_in_reach"


func _walk_to_goal(goal: Vector3, dt: float, face_path: bool) -> void:
	super._walk_to_goal(goal, dt, face_path)
	if (
			_guard_entry > 0.0
			and _game_t - _guard_entry < 4.0
			and (not _upper or player.global_position.z < 15)
	):
		intent.sprint = false
		intent.move = intent.move.limit_length(0.52)


func _nearest_visible(enemies: Array[Node3D]) -> Node3D:
	if _guard_entry > 0.0:
		for actor: Node3D in enemies:
			if _is_elite(actor) and super._nearest_visible([actor]) == actor:
				return actor
	return super._nearest_visible(enemies)


func _visit() -> void:
	var leg: int = mission.shut_order.size()
	var zone: StringName = mission.zone_of(player.global_position)
	if zone != &"" and not legs[leg].has(zone):
		legs[leg].append(zone)
		_note("leg_%d_%s" % [leg, zone])
	if _first.started and not _first.opened:
		if not _events.has("turn"):
			_note("turn")
		if _first.progress >= 0.93 and not _events.has("last_notch"):
			_note("last_notch")
	elif _first.opened:
		if _guard_entry < 0.0 and zone == (&"low_pass" if _upper else &"deck"):
			_guard_entry = _game_t
		if not _events.has("first_shut"):
			_closed_at = _game_t
			_note("first_shut")
		if _upper and not _jets.visible and not _events.has("floor_clear"):
			_note("floor_clear")
		if not _upper and mission.deck.is_open() and not _events.has("deck_ready"):
			_note("deck_ready")
		if (
				is_instance_valid(_target)
				and _is_elite(_target)
				and not _events.has("elite_target")
				and player.forward_dir().dot(
						player.eye_position().direction_to(_target.aim_point())
				)
				> 0.97
		):
			_note("elite_target")


func _note(event: String) -> void:
	_mark(event)
	var row: Dictionary = _timeline.back()
	row.merge(
			{
				"zone": mission.zone_of(player.global_position),
				"hp": player.health,
				"steam": mission.steam_on,
				"deck": mission.deck.is_open(),
				"moving": mission.deck.is_moving(),
				"gate": mission.gate_held,
				"jets": _jets.visible,
				"steam_link": level.get_node("NavLinks/SteamLink_0").enabled,
				"deck_link": level.get_node("NavLinks/DeckLink").enabled,
				"high_flow": level.get_node("Pipes/High/Flow").is_visible_in_tree(),
				"low_flow": level.get_node("Pipes/Low/Flow").is_visible_in_tree(),
				"first_front_m": snappedf(
						player.global_position.z - _first.global_position.z,
						0.01
				),
				"first": snappedf(_first.progress, 0.001),
				"second": _second.progress,
				"reticle": _reticle.is_visible_in_tree(),
				"alive": mission.alive_count(),
			}
	)
	_events[event] = _timeline.size() - 1


func _is_elite(actor: Node3D) -> bool:
	return actor.get_meta(&"d54_m2_second_guard", false) and actor.get_meta(&"elite", false)


func _on_pilot_hit_landed(info: Object) -> void:
	super._on_pilot_hit_landed(info)
	if (
			is_instance_valid(info.target)
			and info.target is Node3D
			and _is_elite(info.target)
			and info.attacker == player
	):
		_elite_hits += 1
		_contacts.append(
				{
					"draw_before": _draw_index,
					"physics": Engine.get_physics_frames(),
					"weapon": info.weapon_id,
					"melee": info.is_melee,
					"at": info.position.snappedf(0.01),
					"actor": info.target.scene_file_path,
				}
		)
		if _elite_hits == 1:
			_note("elite_hit")


func _on_pilot_enemy_killed(enemy: Node3D, info: Object) -> void:
	super._on_pilot_enemy_killed(enemy, info)
	if is_instance_valid(enemy) and _is_elite(enemy):
		_elite_kills += 1
		_note("elite_down")


func _shot_fired(weapon: StringName, pose: Transform3D) -> void:
	super._shot_fired(weapon, pose)
	if is_instance_valid(_first) and _first.opened:
		_guard_rounds.append(
				{
					"weapon": weapon,
					"draw_before": _draw_index,
					"physics": Engine.get_physics_frames(),
					"clock": snappedf(mission.stats.time, 0.001),
					"elite_target": is_instance_valid(_target) and _is_elite(_target),
				}
		)


func _save_card(shot: String, label: String) -> void:
	_image_draws[label] = _draw_index
	super._save_card(shot, label)


func _observe() -> void:
	super._observe()
	if not _observing or not _live or not is_instance_valid(_first):
		return
	if _first.opened:
		_arms_visible = _arms_visible and _reticle.is_visible_in_tree()
		for arm: CanvasItem in _reticle.get_children():
			_arms_visible = _arms_visible and arm.is_visible_in_tree()
		if _in_draw:
			_second_draws += 1
	if not _screens or not _in_draw:
		return
	var card: String = "F04H" if _upper else "F04L"
	if _events.has("last_notch") and not _illustrated.has("last_notch"):
		_save_card(card, "last_notch")
	if _cue in BRANCH and _remaining <= 1.6 and not _illustrated.has("exit"):
		_save_card(card, "exit")
	if _events.has("floor") and not _illustrated.has("floor"):
		_save_card(card, "floor")
	if _events.has("deck_ready") and not _illustrated.has("deck_ready"):
		_save_card(card, "deck_ready")
	if _events.has("elite_target") and not _illustrated.has("guard"):
		_save_card(_guard_card, "guard")
	if _elite_hits > 0 and not _illustrated.has("hit"):
		_save_card(_guard_card, "hit")
	if _elite_hits >= 5 and not _illustrated.has("burst"):
		_save_card(_guard_card, "burst")


func _audit() -> void:
	if not is_instance_valid(_second):
		u.check(false, "approach started")
		return
	var actual: Array = mission.shut_order.duplicate()
	var next: String = "vent" if _upper else "above"
	var crossing: StringName = &"low_pass" if _upper else &"deck"
	u.data["approach"] = {
		"stop": _stop,
		"shut_order": actual,
		"active": mission.active_valve,
		"second_started": _second.started,
		"second_progress": _second.progress,
		"gate": mission.gate_held,
		"step": mission.step,
		"core": mission.core_state,
		"door_open": mission.core_door.is_open(),
		"ticket": game.ticket.visible,
		"steam_on": mission.steam_on,
		"deck_open": mission.deck.is_open(),
		"distance": player.global_position.distance_to(_second.global_position),
		"target": player.interact_target() == _second,
		"elapsed_from_crossing": _game_t - _guard_entry,
		"prompt": _second.interact_prompt(),
		"hud_prompt": hud.prompt_label.text,
		"prompt_visible": hud.prompt_label.is_visible_in_tree(),
		"reticle": _arms_visible,
		"second_draws": _second_draws,
		"stats": mission.stats.duplicate(),
		"guard_hits": pilot_guard_hits,
		"guard_kills": pilot_guard_kills,
		"elite_hits": _elite_hits,
		"elite_kills": _elite_kills,
		"alive": player.alive,
		"controls": not (paused or player.locked or game.desktop_input.blocked),
	}
	u.check(Engine.physics_ticks_per_second == 60, "60 Hz physics")
	if _events.has("last_notch"):
		u.check(_timeline[_events.last_notch].first_front_m > 0.25, "facing front side of wheel")
	var end: Dictionary = _timeline[_events[_stop]]
	u.check(
			end.high_flow == _upper
			and end.low_flow != _upper
			and end.steam_link == _upper
			and end.deck_link != _upper,
			"correct pipe and passage"
	)
	u.check(_events.has("floor_clear" if _upper else "deck_ready"), "real path change")
	u.check(_stop == "second_in_reach" and u.data.approach.target, "second valve in reach")
	u.check(
			_first.opened
			and actual == [order[0]]
			and not _second.started
			and _second.progress == 0,
			"first wheel only"
	)
	u.check(checkpoints == [StringName("m2_valve_%s" % order[0])], "one checkpoint")
	u.check(
			not mission.gate_held
			and mission.active_valve == &""
			and mission.core_state == &"hot"
			and not mission.core_door.is_open(),
			"gate untouched"
	)
	u.check(
			mission.step == (21 if _upper else 22) and mission.current_step() == &"d54_m2_second",
			"branch intact"
	)
	u.check(
			mission.steam_on == (not _upper)
			and mission.deck.is_open() == (not _upper)
			and legs[1].has(crossing),
			"actual crossing"
	)
	u.check(
			player.alive
			and _arms_visible
			and u.data.approach.controls
			and root.get_camera_3d() == player.camera,
			"first person remains active"
	)
	u.check(pilot_guard_visible and pilot_guard_hits > 0, "second guard contact")
	u.check(_elite_hits > 0 and _events.has("elite_target"), "faced the actual elite")
	u.check(
			hud.prompt_label.is_visible_in_tree()
			and hud.prompt_label.text.contains(_second.interact_prompt()),
			"second prompt"
	)
	u.check(_lines.size() == 4 and _lines.back().key == next, "one branch caption only")
	if _lines.size() == 4:
		var last: Dictionary = _lines.back()
		u.check(
				last.speaker == "ray" and last.has("visible") and last.voice.is_empty(),
				"unvoiced Ray caption"
		)
