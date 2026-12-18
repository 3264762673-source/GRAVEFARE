extends SceneTree
## D36-PUSH map shots (rendered): real map 1 through the main menu, desktop HUD shots of a landed
## 修复芯 / 超频芯, the blinking phase and the pickup moment, then one mobile-HUD shot.
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_push_shots.gd --label D36-PUSH-shots --timeout 600
## Prints SQ_PUSH_SHOTS_RESULT checks=N failures=M. Shots: push_map_landed, push_map_blink,
## push_map_pickup, push_map_mobile.
## Rules (as tests/squad/sq_m1_loop.gd): menu and hero select are entered through the real menu
## path; afterwards a test pilot writes only the player's HeroIntent (move, look, aim, primary,
## secondary). It never edits health, never spawns cores and never calls drop / pickup code.
## Cores come from real kills on Map01Neon; AI teammates run their normal BotBrain.

## ROOT fights in melee: it takes hits (so a core is worth taking) and earns the melee drop bonus.
const PLAYER_HERO := &"root"
const TURN_RATE := 540.0
const FIGHT_RANGE := 34.0
## Melee pilot closes to this distance (m) and never strays farther than LEASH from home.
const MELEE_RANGE := 2.0
const LEASH := 16.0
## Watching a core: walk up to this distance (m) so the 0.5 m core reads in the shot.
const WATCH_DISTANCE := 3.6

var _out: String = OS.get_environment("CHECK_OUT")
var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}
var _shots: Array[String] = []

var squad: Node
var run: Node
var hero: CharacterBody3D
var cam: Camera3D
var events: Node
var spawned: Array = []
var taken: Array = []

## Pilot: &"fight" (shoot nearest visible enemy, stay near home), &"watch" (look at `focus`,
## hold still), &"fetch" (walk to `focus` while looking at it).
var mode: StringName = &"fight"
var focus: Node3D
var home: Vector3 = Vector3.INF
var target: Node3D
var _retarget_left: float = 0.0
var _path: PackedVector3Array = PackedVector3Array()
var _path_i: int = 0
var _path_goal: Vector3 = Vector3.INF
var _repath_left: float = 0.0
var pilot_on: bool = false
var pickup_ok: bool = false
var _taken_seen: int = 0
var damage_taken: float = 0.0
## After the landed / blink shots: while at >= 85 % health the pilot walks into the nearest enemy
## without firing so it gets hit (normal input; health is never edited), then fights again.
var bait: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		push_error("CHECK FAILED: " + label)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _until(cond: Callable, limit: float) -> bool:
	var t: float = 0.0
	while t < limit:
		if bool(cond.call()):
			return true
		await physics_frame
		t += 1.0 / float(Engine.physics_ticks_per_second)
	return bool(cond.call())


func _shot(shot_name: String) -> void:
	if DisplayServer.get_name() == "headless" or _out.is_empty():
		return
	await RenderingServer.frame_post_draw
	var path: String = _out.path_join(shot_name + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	_shots.append(path)


func _click(control: Control) -> void:
	var at: Vector2 = root.get_final_transform() * control.get_global_rect().get_center()
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		Input.parse_input_event(e)
		await _frames(2)


func _run() -> void:
	events = root.get_node("/root/SquadEvents")
	events.connect(
			&"pickup_spawned",
			func(p: Node3D, id: StringName, kind: StringName, _v: float, _pos: Vector3) -> void:
				spawned.append({ "pickup": p, "id": id, "kind": kind }),
	)
	events.connect(
			&"pickup_taken",
			func(
					id: StringName,
					kind: StringName,
					h: Node3D,
					credited: float,
					m: StringName
			) -> void:
				taken.append(
						{ "id": id, "kind": kind, "hero": h, "credited": credited, "mode": m }
				),
	)
	events.connect(
			&"hero_damaged",
			func(h: Node3D, amount: float, _from: Vector3) -> void:
				if h == hero:
					damage_taken += amount,
	)
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	while current_scene == null:
		await process_frame
	await _frames(6)
	if await _enter():
		await _shots_desktop()
		await _shot_mobile()
	_finish()


func _enter() -> bool:
	var menus: Node = current_scene.get_node("GameRoot/MenuLayer/Menus")
	var button: Button = menus.call(&"squad_button") as Button
	await _click(button)
	var limit: int = Time.get_ticks_msec() + 15000
	while current_scene.get_node_or_null("SquadRoot") == null and Time.get_ticks_msec() < limit:
		await process_frame
	if current_scene.get_node_or_null("SquadRoot") == null:
		button.pressed.emit()
		while (
				current_scene.get_node_or_null("SquadRoot") == null
				and Time.get_ticks_msec() < limit + 15000
		):
			await process_frame
	squad = current_scene.get_node_or_null("SquadRoot")
	_check(squad != null, "main menu 英雄小队 opens SquadRoot")
	if squad == null:
		return false
	await _frames(3)
	run = squad.get_node("Run")
	var select: Control = squad.get_node("MenuLayer/HeroSelect") as Control
	await _click(select.get_node("Layout/Cards/Card_%s" % PLAYER_HERO) as Button)
	var start_button: Button = select.get_node("%StartButton") as Button
	await _click(start_button)
	var heroes: Node = squad.get_node("Heroes")
	if not await _until(func() -> bool: return heroes.get_child_count() == 3, 2.0):
		start_button.pressed.emit()
	var landed: bool = await _until(func() -> bool: return int(run.get(&"state")) == 3, 30.0)
	var map: Node = squad.call(&"current_map") as Node
	while map != null and map.has_method(&"is_revealed") and not bool(map.call(&"is_revealed")):
		await process_frame
	_check(
			landed and map != null and map.scene_file_path.ends_with("Map01Neon.tscn"),
			"real map 1 (Map01Neon) is playing"
	)
	hero = squad.get(&"player_hero") as CharacterBody3D
	cam = root.get_viewport().get_camera_3d()
	if not landed or hero == null:
		return false
	squad.call(&"set_hud_mode", 2)
	await _frames(2)
	home = hero.global_position
	hero.call(&"set_input_owner", &"pilot")
	pilot_on = true
	return true


## A live core of the player's reach that is still on the ground (not taken, not expired).
func _live_core(entry: Dictionary) -> Node3D:
	var p: Variant = entry["pickup"]
	if p == null or not is_instance_valid(p):
		return null
	var core: Node3D = p as Node3D
	if bool(core.get(&"taken")) or bool(core.get(&"expired")) or not core.is_inside_tree():
		return null
	return core


func _on_screen(node: Node3D) -> bool:
	var p: Vector3 = node.global_position + Vector3.UP * 0.5
	if cam == null or cam.is_position_behind(p):
		return false
	var s: Vector2 = cam.unproject_position(p)
	var size: Vector2 = root.get_visible_rect().size
	return s.x > 40.0 and s.y > 40.0 and s.x < size.x - 40.0 and s.y < size.y - 40.0


## Screen position of a core (for cropping the evidence), as [x, y].
func _screen_of(node: Node3D) -> Array:
	if cam == null or not is_instance_valid(node):
		return []
	var s: Vector2 = cam.unproject_position(node.global_position + Vector3.UP * 0.5)
	return [int(s.x), int(s.y)]


## The player just took a core (contact, any phase): capture the pickup moment once.
func _maybe_pickup_shot() -> void:
	if pickup_ok:
		_taken_seen = taken.size()
		return
	for i in range(_taken_seen, taken.size()):
		if taken[i]["hero"] == hero and taken[i]["mode"] == &"contact":
			_taken_seen = taken.size()
			await _frames(2)
			(
					_data["pickup"]
			) = {
				"kind": String(taken[i]["kind"]),
				"credited": snappedf(float(taken[i]["credited"]), 0.01),
			}
			(
					_data["pickup_hp"]
			) = [
				snappedf(float(hero.get(&"health")), 0.1),
				snappedf(float(hero.call(&"max_health")), 0.1),
			]
			await _shot("push_map_pickup")
			pickup_ok = true
			return
	_taken_seen = taken.size()


## Fight until a fresh core lands outside pickup reach; returns it (null after `limit` seconds).
func _wait_core(limit: float, need_health: bool) -> Node3D:
	mode = &"fight"
	focus = null
	var start: int = spawned.size()
	var t: float = 0.0
	while t < limit:
		await _maybe_pickup_shot()
		for i in range(start, spawned.size()):
			var core: Node3D = _live_core(spawned[i])
			if (
					core != null
					and (not need_health or spawned[i]["kind"] == &"health")
					and _flat(core.global_position - hero.global_position).length() > 1.6
			):
				return core
		await physics_frame
		t += 1.0 / 60.0
	return null


func _shots_desktop() -> void:
	var landed_ok: bool = false
	var blink_ok: bool = false
	var tries: int = 0
	var t0: int = Time.get_ticks_msec()
	while (
			tries < 14
			and not (landed_ok and blink_ok and pickup_ok)
			and Time.get_ticks_msec() - t0 < 330000
	):
		tries += 1
		var core: Node3D = await _wait_core(90.0, true)
		if core == null:
			continue
		if landed_ok and blink_ok:
			# Pickup phase: walk over the fresh core at once if hurt.
			if float(hero.get(&"health")) < float(hero.call(&"max_health")):
				mode = &"fetch"
				focus = core
				(
						await _until(
								func() -> bool: return (
										pickup_ok
										or not is_instance_valid(core)
										or bool(core.get(&"taken"))
										or bool(core.get(&"expired"))
								),
								4.0
						)
				)
				await _maybe_pickup_shot()
			continue
		mode = &"watch"
		focus = core
		(
				await _until(
						func() -> bool: return (
								not is_instance_valid(core)
								or (
										bool(core.call(&"is_landed"))
										and _on_screen(core)
										and _flat(
												core.global_position - hero.global_position
										).length()
										<= WATCH_DISTANCE + 0.3
								)
						),
						2.5
				)
		)
		if not is_instance_valid(core) or bool(core.get(&"taken")):
			continue
		if not landed_ok and _on_screen(core):
			_data["landed_grounded"] = bool(core.get(&"grounded"))
			_data["landed_kind"] = String(core.get(&"kind"))
			_data["landed_screen"] = _screen_of(core)
			await _shot("push_map_landed")
			landed_ok = true
		(
				await _until(
						func() -> bool: return (
								not is_instance_valid(core)
								or bool(core.get(&"blinking"))
						),
						6.0
				)
		)
		if not is_instance_valid(core) or bool(core.get(&"taken")) or bool(core.get(&"expired")):
			continue
		# Blink: shoot while the model is in its "on" phase so the frame shows the pulse scale.
		(
				await _until(
						func() -> bool: return (
								not is_instance_valid(core)
								or (core.get_node("Model") as Node3D).visible
						),
						0.3
				)
		)
		if is_instance_valid(core) and not blink_ok and _on_screen(core):
			_data["blink_time_left"] = snappedf(float(core.call(&"time_left")), 0.01)
			_data["blink_screen"] = _screen_of(core)
			await _shot("push_map_blink")
			blink_ok = true
		if not is_instance_valid(core) or bool(core.get(&"expired")):
			continue
		bait = true
		# Walk over it (only counts when the player hero is hurt).
		if float(hero.get(&"health")) >= float(hero.call(&"max_health")):
			continue
		mode = &"fetch"
		var before: int = taken.size()
		var got: bool = (
				await _until(
						func() -> bool:
							for i in range(before, taken.size()):
								if taken[i]["hero"] == hero:
									return true
							return not is_instance_valid(core) or bool(core.get(&"expired")),
						3.0
				)
		)
		var mine: Array = taken.slice(
				before
		).filter(func(e: Dictionary) -> bool: return e["hero"] == hero)
		if got and not mine.is_empty():
			await _maybe_pickup_shot()
	_data["desktop_tries"] = tries
	_data["player_damage_taken"] = snappedf(damage_taken, 0.1)
	bait = false
	_data["spawned_total"] = spawned.size()
	_data["taken_total"] = taken.size()
	(
			_data["taken_by_bots"]
	) = taken.filter(
			func(e: Dictionary) -> bool: return e["hero"] != hero and e["hero"] != null
	).size()
	_check(landed_ok, "desktop HUD: a core from a real kill landed on map 1 and was on screen")
	_check(bool(_data.get("landed_grounded", false)), "the landed core found map ground below it")
	_check(blink_ok, "desktop HUD: the blinking phase was captured")
	_check(pickup_ok, "desktop HUD: the player walked over a core and took it (pickup moment)")


func _shot_mobile() -> void:
	squad.call(&"set_hud_mode", 1)
	await _frames(2)
	hero.call(&"set_input_owner", &"pilot")
	var ok: bool = false
	for i in 6:
		var core: Node3D = await _wait_core(90.0, false)
		if core == null:
			continue
		mode = &"watch"
		focus = core
		(
				await _until(
						func() -> bool: return (
								not is_instance_valid(core)
								or (
										bool(core.call(&"is_landed"))
										and _on_screen(core)
										and _flat(
												core.global_position - hero.global_position
										).length()
										<= WATCH_DISTANCE + 0.3
								)
						),
						2.5
				)
		)
		if is_instance_valid(core) and not bool(core.get(&"taken")) and _on_screen(core):
			_data["mobile_screen"] = _screen_of(core)
			await _shot("push_map_mobile")
			ok = true
			break
	_check(bool(squad.call(&"mobile_hud_active")), "mobile HUD is the visible variant")
	_check(ok, "mobile HUD: a landed core on map 1 captured")


# --- Pilot (HeroIntent only) --------------------------------------------------------------------


func _physics_process(delta: float) -> bool:
	if (
			not pilot_on
			or hero == null
			or not is_instance_valid(hero)
			or hero.get(&"input_owner") != &"pilot"
	):
		return false
	var intent: Object = hero.get(&"intent")
	if focus != null and not is_instance_valid(focus):
		focus = null
		mode = &"fight"
	var look: Vector3 = Vector3.INF
	var dir: Vector3 = Vector3.ZERO
	var fire: bool = false
	if mode == &"fight":
		_retarget_left -= delta
		if _retarget_left <= 0.0:
			_retarget_left = 0.2
			target = _pick_target()
		if target != null and not _alive(target):
			target = null
		var baiting: bool = (
				bait
				and float(hero.get(&"health")) >= float(hero.call(&"max_health")) * 0.85
		)
		if target != null and baiting:
			look = target.global_position + Vector3.UP
			if _flat(target.global_position - hero.global_position).length() > 1.0:
				dir = _path_dir(target.global_position, delta)
		elif target != null:
			(
					look
			) = (
					target.call(&"aim_point") as Vector3 if target.has_method(&"aim_point")
					else target.global_position + Vector3.UP
			)
			fire = true
			if (
					_flat(target.global_position - hero.global_position).length() > MELEE_RANGE
					and _flat(target.global_position - home).length() < LEASH
			):
				dir = _path_dir(target.global_position, delta)
		elif home != Vector3.INF and _flat(hero.global_position - home).length() > LEASH * 0.5:
			dir = _path_dir(home, delta)
	elif focus != null:
		look = focus.global_position + Vector3.UP * 0.4
		if (
				mode == &"fetch"
				or _flat(focus.global_position - hero.global_position).length() > WATCH_DISTANCE
		):
			dir = _path_dir(focus.global_position, delta)
	var turned: bool = false
	if look != Vector3.INF:
		turned = _turn(look, delta, intent)
	intent.set(&"move", hero.call(&"world_to_move", dir) if dir != Vector3.ZERO else Vector2.ZERO)
	intent.set(&"aim_point", look if fire else Vector3.ZERO)
	intent.set(&"primary", fire and turned)
	return false


func _path_dir(want: Vector3, delta: float) -> Vector3:
	var pos: Vector3 = hero.global_position
	if _flat(pos - want).length() < 0.3:
		return Vector3.ZERO
	_repath_left -= delta
	if _path.is_empty() or _repath_left <= 0.0 or _path_goal.distance_to(want) > 1.0:
		_path_goal = want
		_repath_left = 0.8
		_path_i = 1
		var map: Node = squad.call(&"current_map") as Node
		var region: NavigationRegion3D = (
				map.call(&"navigation_region", false) as NavigationRegion3D if map != null
				else null
		)
		_path = PackedVector3Array([pos, want])
		if region != null:
			var nav: RID = region.get_navigation_map()
			var p: PackedVector3Array = NavigationServer3D.map_get_path(
					nav,
					NavigationServer3D.map_get_closest_point(nav, pos),
					NavigationServer3D.map_get_closest_point(nav, want),
					true,
					1
			)
			if p.size() >= 2:
				_path = p
	while _path_i < _path.size() and _flat(pos - _path[_path_i]).length() < 0.6:
		_path_i += 1
	var next: Vector3 = _path[_path_i] if _path_i < _path.size() else want
	return _flat(next - pos).normalized()


func _turn(point: Vector3, delta: float, intent: Object) -> bool:
	var to: Vector3 = point - (hero.call(&"aim_origin") as Vector3)
	var flat_len: float = Vector2(to.x, to.z).length()
	if flat_len < 0.05:
		return true
	var yaw: float = float(hero.get(&"view_yaw"))
	var pitch: float = float(hero.get(&"view_pitch"))
	var want_yaw: float = atan2(-to.x, -to.z)
	var want_pitch: float = clampf(atan2(to.y, flat_len), deg_to_rad(-60.0), deg_to_rad(60.0))
	var step: float = deg_to_rad(TURN_RATE) * delta
	var dy: float = clampf(angle_difference(yaw, want_yaw), -step, step)
	var dp: float = clampf(want_pitch - pitch, -step, step)
	intent.set(&"look", Vector2(-dy, -dp))
	return absf(angle_difference(yaw + dy, want_yaw)) < deg_to_rad(8.0)


func _pick_target() -> Node3D:
	var eye: Vector3 = hero.call(&"aim_origin") as Vector3
	var space: PhysicsDirectSpaceState3D = hero.get_world_3d().direct_space_state
	var best: Node3D = null
	var best_d: float = FIGHT_RANGE
	for node in get_nodes_in_group(&"enemy"):
		var e: Node3D = node as Node3D
		if e == null or not _alive(e):
			continue
		var p: Vector3 = (
				e.call(&"aim_point") as Vector3 if e.has_method(&"aim_point")
				else e.global_position + Vector3.UP
		)
		var d: float = eye.distance_to(p)
		if (
				d < best_d
				and space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, p, 1)).is_empty()
		):
			best_d = d
			best = e
	return best


func _alive(e: Node) -> bool:
	return (
			is_instance_valid(e)
			and e.is_inside_tree()
			and (not e.has_method(&"is_alive") or bool(e.call(&"is_alive")))
	)


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func _finish() -> void:
	pilot_on = false
	_data["shots"] = _shots
	_data["failures"] = _failures
	var ok: bool = _failures.is_empty()
	if not _out.is_empty():
		var f: FileAccess = FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({ "ok": ok, "data": _data }))
		f.close()
	print("SQ_PUSH_SHOTS_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	quit(0 if ok else 1)
