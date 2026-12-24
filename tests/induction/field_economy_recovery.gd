extends "res://tests/induction/field_touch.gd"
## Synthetic placement and forced deaths, no difficulty claims. Check the
## physical trigger on every pad, then restore each actual checkpoint with
## empty supplies. field_economy_station and field_economy_route walk normally.

var _grants: Dictionary = {}
var _kit: Node


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/economy/recovery")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 800:
			if not game.boot_loading():
				break
			await process_frame
	root.get_node("CombatEvents").pickup_collected.connect(_picked)
	u.data["pads"] = {}
	u.data["checkpoints"] = {}
	await _chapter(1)
	_projection_edges()
	await _collect("Arsenal", 10)
	await _cycle_all()
	await _collect("Supplies", 5)
	mission._on_lever_pulled()
	await _wait_for(&"relay")
	await _restore(&"bridge")
	mission._ring_bell()
	await _settle()
	await _restore(&"relay")
	await _chapter(2)
	await _collect("Pickups", 9)
	for id: StringName in [&"low", &"high"]:
		mission._shut_valve(id)
		await _settle()
		await _restore(StringName("m2_valve_%s" % id))
	u.check(u.data.pads.size() == 24, "all physical pads accounted for")
	game.open_main_menu()
	await u.frames(4)
	if AudioServer.get_driver_name() == "Dummy":
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("FIELD_ECONOMY_RECOVERY_RESULT")


func _chapter(number: int) -> void:
	game.open_main_menu()
	await u.frames(5)
	game.start_induction(number)
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.intent
	pad = game.touch
	pad.force_visible = true
	pad.easy_fire = false
	_kit = player.weapons
	film = level.get_node("Orders")
	player.invulnerable = true
	await _settle()
	await u.frames(42)
	u.check(player.alive and not paused and _kit.owned.size() == 3, "fresh kit %d" % number)


func _settle() -> void:
	await u.frames(3)
	for tick in 80:
		if not film.active:
			break
		film.skip()
		await process_frame
	await u.frames(3)
	u.check(not film.active and not paused, "controls available")


func _picked(kind: StringName, amount: int) -> void:
	_grants[kind] = int(_grants.get(kind, 0)) + amount


func _projection_edges() -> void:
	# Crossing a pad can put the current waypoint on the camera plane.
	# Borrow the real waypoint for one synchronous set of projections.
	var marker: Node3D = level.get_node("Waypoints/GalleryMouth")
	var cam: Camera3D = root.get_camera_3d()
	var old_position: Vector3 = marker.global_position
	var previous: Node3D = game.objective.target
	game.objective.target = marker
	for offset: Vector3 in [Vector3(0.2, 0.1, -8), Vector3(4, 0, 0), Vector3(-2, 0, 3)]:
		marker.global_position = cam.to_global(offset) - Vector3.UP * 1.6
		var world: Vector3 = game.objective.target_position()
		var state: Dictionary = game.hud.objective_screen_state()
		u.check(state.has_target and state.dir.is_finite(), "finite direction at %s" % offset)
		if offset.z < 0:
			u.check(
					state.on_screen and state.point.is_equal_approx(cam.unproject_position(world)),
					"front objective retains exact projection"
			)
		else:
			u.check(
					not state.on_screen
					and state.point == Vector2.ZERO
					and state.dir.x * offset.x > 0,
					"side and rear objectives use a local bearing"
			)
	marker.global_position = old_position
	game.objective.target = previous


func _collect(group: String, expected: int) -> void:
	var pads: Array[Node] = level.get_node(group).get_children()
	u.check(pads.size() == expected, "%s pad count" % group)
	for spot: Area3D in pads:
		var name: StringName = spot.name
		var at: Vector3 = spot.global_position
		var reward: Dictionary = {}
		var pickup: bool = spot.is_in_group(&"weapon_pickup")
		if pickup:
			reward[StringName("weapon_%s" % spot.weapon_id)] = 1
		elif spot.is_in_group(&"armor_shard"):
			player.armor = player.max_armor
			u.check(not spot.try_collect(player), "no waste when armor is full")
			player.armor -= 12.0
			reward[&"armor"] = 12
		elif spot.kind == 0:
			player.health = player.balance.overheal_max
			u.check(not spot.try_collect(player), "no waste when health is capped")
			player.health = 50
			reward[&"health"] = 25
		else:
			var cell: bool = name == &"Item_6"
			_kit.select_weapon_id(&"rail" if cell else &"bolter")
			reward[&"ammo_bolt"] = 8 if cell else 24
			reward[&"ammo_cell"] = 10 if cell else 4
		var before: int = _kit.reserve_for(&"cell")
		_grants = {}
		await _teleport(at, at + Vector3.FORWARD)
		if film.active:
			await _settle()
		u.check(not is_instance_valid(spot), "pad removed %s" % name)
		u.check(_grants == reward, "grant %s should be %s, got %s" % [name, reward, _grants])
		if name == &"Pickup_rail":
			u.check(_kit.reserve_for(&"cell") == before + 10, "duplicate becomes ammunition")
		u.data.pads[name] = { "at": str(at), "received": _grants }
	u.check(level.get_node(group).get_child_count() == 0, "no pads left in %s" % group)


func _cycle_all() -> void:
	var initial: Resource = _kit.current
	var seen: Array[StringName] = []
	for i in _kit.owned.size():
		var current: Resource = _kit.current
		var next: Resource = _kit.cycle_target()
		u.check(
				pad._preview == next.id and pad.button(&"swap").label_text != "",
				"live preview before leaving %s" % current.id
		)
		u.check(
				pad.button(&"aim").visible == (current.kind == WeaponData.Kind.FIREARM),
				"aim eligibility %s" % current.id
		)
		u.check(not seen.has(current.id), "cycle visits %s once" % current.id)
		seen.append(current.id)
		_press_at(pad.button(&"swap").get_global_rect().get_center())
		await u.frames(18)
		u.check(_kit.current == next, "touch selects predicted %s" % next.id)
	u.check(seen.size() == 12 and _kit.current == initial, "three initial and nine new items")
	u.data["cycle"] = seen


func _press_at(point: Vector2) -> void:
	_tap(1, point, true)
	_tap(1, point, false)


func _restore(id: StringName) -> void:
	u.check(mission.checkpoint_id == id and mission.has_checkpoint(), "save %s" % id)
	var owned: Array[StringName] = []
	var cells: int = game.induction_cells
	for item: Resource in _kit.owned:
		owned.append(item.id)
		# Retained plasma shares the starting cell pool. Re-issuing the kit
		# includes its reserve, but the duplicate rail pad is not re-issued.
		if item.id == &"plasma":
			cells += item.pickup_reserve
		if _kit.magazine.has(item.id):
			_kit.magazine[item.id] = 0
			_kit.reserve[item.caliber] = 0
	var gained: float = mission.stats.armor_gained
	_grants = {}
	await _die_and_continue()
	u.check(
			player.alive
			and player.health == player.balance.max_health
			and player.armor == player.max_armor,
			"base health and armor restored %s" % id
	)
	u.check(
			_kit.magazine[&"bolter"] == game.v2_bolter.start_magazine
			and _kit.magazine[&"rail"] == game.induction_sniper.start_magazine
			and _kit.reserve_for(&"bolt") == game.v2_bolter_reserve
			and _kit.reserve_for(&"cell") == cells,
			"standard supplies restored %s" % id
	)
	for key: StringName in owned:
		u.check(_kit.has_weapon(key), "kept %s at %s" % [key, id])
	u.check(_grants.is_empty() and gained == mission.stats.armor_gained, "no reward replay %s" % id)
	for group: String in ["Arsenal", "Supplies", "Pickups"]:
		if level.has_node(group):
			u.check(level.get_node(group).get_child_count() == 0, "no pad respawn at %s" % id)
	u.data.checkpoints[id] = {
		"health": player.health,
		"armor": player.armor,
		"bolt": _kit.reserve_for(&"bolt"),
		"cell": _kit.reserve_for(&"cell"),
		"owned": owned.size(),
	}
