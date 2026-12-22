class_name ObjectiveState
extends Node
## The one authority for the current objective (guidance-and-quests.md §2). HUD text, the world
## marker and the off-screen arrow all read `text` and `target_position()`. Steps are data; each
## step's completion reads real game state.
##
## Chain built from the level contents: open the first door -> clear the hall behind it -> for each
## token colour in the map (blue first when present, then red): find the token -> open that door
## -> reach the exit. After the exit is reached the objective reads "level complete".

signal changed(step_id: StringName, text: String)

var level: GameLevel
var player: Node3D
var step_id: StringName = &""
var text: String = ""
## Node the markers point at (door, enemy, token...). Null means "no marker".
var target: Node3D
## 0..1 progress of the current step for the HUD bar; -1 when the step has none (V2 relay).
var progress: float = -1.0
## D-40: optional second 0..1 bar (M3 terminal durability, objective_info "secondary_progress");
## -1 hides it.
var secondary_progress: float = -1.0
var _steps: Array[Dictionary] = []
var _index: int = -1
## Enemies that started in the room behind the first door; the "clear" step waits for them.
var _clear_set: Array[Node3D] = []
## V2 mission node (level child "Mission" with objective_info()); null in classic chapters.
var _mission: Node


func setup(new_level: GameLevel, new_player: Node3D) -> void:
	level = new_level
	player = new_player
	progress = -1.0
	_mission = level.get_node_or_null("Mission")
	if _mission != null and not _mission.has_method(&"objective_info"):
		_mission = null
	if _mission != null:
		_steps = [{"id": &"done", "key": "objective.done", "text": "This floor is clear"}]
		_index = 0
		step_id = &""
		text = ""
		target = null
		_refresh_mission()
		return
	_steps = [
		{"id": &"open_door", "key": "objective.open_door", "text": "Objective: open the login room door"},
		{"id": &"clear", "key": "objective.clear", "text": "Objective: purge the brainless posters ({count} left)"},
	]
	for color in _key_colors():
		_steps.append({"id": StringName("find_%s" % color), "color": color, "key": "objective.find_token", "text": "Objective: purge the brainless posters and find the {color} access token"})
		_steps.append({"id": StringName("open_%s" % color), "color": color, "key": "objective.open_locked", "text": "Objective: open the {color} security door"})
	_steps.append({"id": &"exit", "key": "objective.exit", "text": "Objective: head to the exit lift"})
	_steps.append({"id": &"done", "key": "objective.done", "text": "This floor is clear"})
	_clear_set = _enemies_behind_first_door()
	_index = -1
	_advance_to(0)


## Token colours present in the map, in the order the player meets them: blue (chapter 2 mid
## level) before red (the final door before the exit).
func _key_colors() -> Array[StringName]:
	var colors: Array[StringName] = []
	if not level.anchors("b").is_empty():
		colors.append(&"blue")
	if not level.anchors("r").is_empty():
		colors.append(&"red")
	return colors


## Ids of all steps, in order (checks iterate them).
func step_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for s in _steps:
		ids.append(s.id)
	return ids


## Mark the level finished (the exit was reached).
func complete() -> void:
	if _mission != null:
		_refresh_mission()
		return
	_advance_to(_steps.size() - 1)


func target_position() -> Vector3:
	if target == null or not is_instance_valid(target):
		return Vector3.INF
	if target.has_method(&"aim_point"):
		return target.call(&"aim_point")
	return target.global_position + Vector3(0, 1.6, 0)


func has_target() -> bool:
	return target != null and is_instance_valid(target)


## Alive enemies the "clear" step still waits for.
func clear_targets() -> Array[Node3D]:
	var alive: Array[Node3D] = []
	for e in _clear_set:
		if is_instance_valid(e) and bool(e.call(&"is_alive")):
			alive.append(e)
	return alive


func _advance_to(index: int) -> void:
	_index = index
	var step: Dictionary = _steps[clampi(index, 0, _steps.size() - 1)]
	step_id = step.id
	_refresh()


func _process(_delta: float) -> void:
	if level == null or _index < 0:
		return
	if _mission != null:
		if is_instance_valid(_mission):
			_refresh_mission()
		return
	if _refresh_rift():
		return
	if _step_done(_steps[_index]):
		_advance_to(mini(_index + 1, _steps.size() - 1))
		return
	_refresh()


## V2: the mission owns the phase chain; mirror its current objective.
func _refresh_mission() -> void:
	var info: Dictionary = _mission.call(&"objective_info")
	var new_id: StringName = info.get("id", &"")
	var new_text: String = String(info.get("text", ""))
	var new_target: Node3D = info.get("target", null) as Node3D
	progress = float(info.get("progress", -1.0))
	secondary_progress = float(info.get("secondary_progress", -1.0))
	if new_id != step_id or new_text != text or new_target != target:
		step_id = new_id
		text = new_text
		target = new_target
		changed.emit(step_id, text)


## Optional rifts temporarily override presentation only; the main step index stays intact.
func _refresh_rift() -> bool:
	var arena := level.get_node_or_null("ChallengeArena") as ChallengeArena
	if arena == null or not arena.inside:
		return false
	var new_step: StringName = &"rift_wave"
	var new_target: Node3D = null
	var new_text := ""
	if arena.finished:
		var treasure := arena.get_node_or_null("RewardTreasure") as Node3D
		if not arena.claimed:
			new_step = &"rift_cache"
			new_target = arena.get_node("RewardCache") as Node3D
			new_text = GameText.text("objective.rift_cache", "Objective: claim the rift cache", {})
		elif treasure != null and not treasure.is_queued_for_deletion():
			new_step = &"rift_treasure"
			new_target = treasure
			new_text = GameText.text("objective.rift_treasure", "Objective: collect the rift treasure", {})
		else:
			new_step = &"rift_return"
			new_target = arena.get_node("ReturnGate") as Node3D
			new_text = GameText.text("objective.rift_return", "Objective: return to the mission", {})
	else:
		var alive: Array[Node3D] = []
		for enemy in arena.live_enemies:
			if is_instance_valid(enemy) and enemy.is_alive():
				alive.append(enemy)
		new_target = _closest(alive)
		if new_target == null:
			new_target = arena.get_node("ReturnGate") as Node3D
		new_text = GameText.text("objective.rift_wave", "Objective: rift wave {wave}/3 ({count} left)", {"wave": mini(arena.wave_index + 1, 3), "count": alive.size()})
	if new_text != text or new_target != target or step_id != new_step:
		step_id = new_step
		text = new_text
		target = new_target
		changed.emit(step_id, text)
	return true


func _step_done(step: Dictionary) -> bool:
	var id: String = String(step.id)
	if id == "open_door":
		var door := _first_door()
		return door == null or bool(door.get(&"is_open"))
	if id == "clear":
		return clear_targets().is_empty()
	if id.begins_with("find_"):
		return GameState.has_key(step.color)
	if id.begins_with("open_"):
		var locked := _locked_door(step.color)
		return locked == null or bool(locked.get(&"is_open"))
	return false


func _refresh() -> void:
	var step: Dictionary = _steps[clampi(_index, 0, _steps.size() - 1)]
	var new_target: Node3D = null
	var params := {}
	if step.has("color"):
		params["color"] = KeyToken.color_label(step.color)
	match step_id:
		&"open_door":
			new_target = _first_door()
		&"clear":
			var alive := clear_targets()
			params["count"] = alive.size()
			new_target = _closest(alive)
		&"exit":
			var exits := level.members(&"exit")
			new_target = exits[0] if not exits.is_empty() else null
			if new_target == null:
				var anchors := level.anchors("E")
				new_target = anchors[0] if not anchors.is_empty() else null
		&"done":
			new_target = null
		_:
			var id := String(step_id)
			if id.begins_with("find_"):
				new_target = _token_node(step.color)
			elif id.begins_with("open_"):
				new_target = _locked_door(step.color)
	var direction_text := ""
	if step_id == &"clear" and new_target != null:
		direction_text = _clear_direction(new_target)
	var new_text := ""
	if not direction_text.is_empty():
		params["direction"] = direction_text
		new_text = GameText.text("objective.clear_direction",
			"Objective: purge the brainless posters ({count} left · {direction})", params)
	else:
		new_text = GameText.text(String(step.key), String(step.text), params)
	if new_text != text or new_target != target:
		text = new_text
		target = new_target
		changed.emit(step_id, text)


## Directional suffix for an off-screen or behind-the-player clear target. Empty while the target
## is actually in front and inside the camera frustum (the arrow already carries that case).
func _clear_direction(enemy: Node3D) -> String:
	if player == null or not is_instance_valid(enemy):
		return ""
	var camera := player.get(&"camera") as Camera3D
	var aim: Vector3 = enemy.call(&"aim_point")
	var eye: Vector3 = player.call(&"eye_position")
	var to := aim - eye
	var flat := Vector3(to.x, 0, to.z)
	var forward := -player.global_basis.z
	forward.y = 0.0
	var right := player.global_basis.x
	right.y = 0.0
	if flat.length_squared() < 0.01 or forward.length_squared() < 0.01:
		return ""
	var on_screen: bool = camera != null and camera.is_position_in_frustum(aim)
	var behind: bool = forward.normalized().dot(flat.normalized()) < 0.0
	if on_screen and not behind:
		return ""
	var angle := rad_to_deg(atan2(right.dot(flat), forward.dot(flat)))
	var key := "direction.front"
	var text := "ahead"
	if absf(angle) > 157.5:
		key = "direction.back"
		text = "behind"
	elif angle > 112.5:
		key = "direction.back_right"
		text = "behind right"
	elif angle > 67.5:
		key = "direction.right"
		text = "right"
	elif angle > 22.5:
		key = "direction.front_right"
		text = "ahead right"
	elif angle < -112.5:
		key = "direction.back_left"
		text = "behind left"
	elif angle < -67.5:
		key = "direction.left"
		text = "left"
	elif angle < -22.5:
		key = "direction.front_left"
		text = "ahead left"
	return GameText.text(key, text, {})


## The door closest to the player spawn: the first thing to open.
func _first_door() -> Node3D:
	return _closest_to(level.members(&"door"), level.spawn_transform().origin)


## The live token pickup of a colour, or its map anchor when the pickup is gone or missing.
func _token_node(color: StringName) -> Node3D:
	for token in level.members(&"key_token"):
		if token.get(&"color_id") == color and not token.is_queued_for_deletion():
			return token as Node3D
	var anchors := level.anchors("r" if color == &"red" else "b")
	return anchors[0] if not anchors.is_empty() else null


func _locked_door(color: StringName) -> Node3D:
	for door in level.members(&"door"):
		if door.get(&"required_key") == color:
			return door as Node3D
	return null


## Enemies whose start cell is in the room on the far side of the first door (not the spawn room).
func _enemies_behind_first_door() -> Array[Node3D]:
	var result: Array[Node3D] = []
	var door := _first_door()
	if door == null or level.map_rows.is_empty():
		return result
	var spawn_room := level.room_cells(level.cell_of(level.spawn_transform().origin))
	var door_cell := level.cell_of(door.global_position)
	var hall := {}
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n: Vector2i = door_cell + d
		if not spawn_room.has(n) and not "#=WDRBS".contains(level.map_char(n)):
			hall = level.room_cells(n)
			break
	for enemy in level.members(&"enemy"):
		if hall.has(level.cell_of((enemy as Node3D).global_position)):
			result.append(enemy as Node3D)
	return result


func _closest(nodes: Array) -> Node3D:
	if player == null:
		return nodes[0] if not nodes.is_empty() else null
	return _closest_to(nodes, player.global_position)


func _closest_to(nodes: Array, origin: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for n in nodes:
		var d := (n as Node3D).global_position.distance_to(origin)
		if d < best_d:
			best_d = d
			best = n
	return best
