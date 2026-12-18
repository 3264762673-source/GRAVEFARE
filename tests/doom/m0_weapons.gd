extends SceneTree
## Weapons rules (AC-03 ammo part, AC-07 M0 part): Glock 17+1 display, tactical reload keeps the
## chambered round and is faster than an empty reload, axe swing, dry fire.
##   engine-cli check run --project <game> --script <game>/tests/doom/m0_weapons.gd --label IMP-01 --headless
## Drives the player through its intent object (input_owner = script). Setting an empty magazine
## uses a fixture write and is marked as such in the result.

const Util = preload("res://tests/doom/check_util.gd")

var events: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main()
	var game: Node = u.game_root()
	var player: Node = game.get("player")
	var weapons: Node = player.get_node("Weapons")
	var bus: Node = root.get_node("CombatEvents")
	bus.weapon_fired.connect(func(id: StringName, _m: Transform3D) -> void: events.append(["fired", id]))
	bus.reload_started.connect(func(id: StringName, empty: bool) -> void: events.append(["reload_started", id, empty]))
	bus.reload_finished.connect(func(id: StringName) -> void: events.append(["reload_finished", id]))
	bus.melee_swung.connect(func(id: StringName) -> void: events.append(["swung", id]))
	bus.dry_fire.connect(func(id: StringName) -> void: events.append(["dry", id]))
	player.call(&"set_input_owner", &"script")
	var intent: Object = player.get("intent")
	await u.frames(5)

	var current: Resource = weapons.get("current")
	u.check(current != null and current.get("id") == &"glock17", "starts holding the Glock 17")
	var shown: Dictionary = weapons.call(&"display_rounds")
	u.data["start_display"] = shown
	u.check(shown.magazine == 17 and shown.chambered == true, "full Glock shows 17 with +1 chambered")
	var reserve_before: int = weapons.call(&"reserve_for", &"9x19")

	intent.set(&"fire_pressed", true)
	await u.frames(3)
	u.check(_count("fired") == 1, "one trigger press fires exactly one round (semi-auto)")
	shown = weapons.call(&"display_rounds")
	u.check(shown.magazine == 17 and shown.chambered == false, "after one shot: 17 in the magazine, no +1")

	# Holding the trigger must not keep firing a semi-automatic pistol.
	intent.set(&"fire", true)
	await u.frames(30)
	intent.set(&"fire", false)
	u.check(_count("fired") <= 2, "holding the trigger does not auto-fire the Glock")
	var fired_so_far := _count("fired")
	await u.frames(30)

	# Tactical reload.
	intent.set(&"reload", true)
	var tactical_frames: int = await _frames_until_reload_done(u)
	u.data["tactical_reload_frames"] = tactical_frames
	var started: Array = _last("reload_started")
	u.check(started.size() == 3 and started[2] == false, "reload with rounds left is a tactical reload")
	shown = weapons.call(&"display_rounds")
	u.check(shown.magazine == 17 and shown.chambered == true, "tactical reload keeps the chambered round (+1)")
	var reserve_after: int = weapons.call(&"reserve_for", &"9x19")
	u.check(reserve_before - reserve_after == fired_so_far, "reserve paid exactly the rounds fired")

	# Empty reload (fixture: empty the magazine directly).
	var mags: Dictionary = weapons.get("magazine")
	mags[&"glock17"] = 0
	u.data["fixture"] = "magazine emptied by direct write for the empty-reload case"
	intent.set(&"reload", true)
	var empty_frames: int = await _frames_until_reload_done(u)
	u.data["empty_reload_frames"] = empty_frames
	started = _last("reload_started")
	u.check(started.size() == 3 and started[2] == true, "reload from empty is an empty reload")
	u.check(empty_frames > tactical_frames + 10, "empty reload (bolt pull) takes clearly longer than tactical")
	shown = weapons.call(&"display_rounds")
	u.check(shown.magazine == 17 and shown.chambered == false, "empty reload loads 17 without +1")

	# Dry fire with no ammo at all.
	mags[&"glock17"] = 0
	var reserve: Dictionary = weapons.get("reserve")
	reserve[&"9x19"] = 0
	intent.set(&"fire_pressed", true)
	await u.frames(3)
	u.check(_count("dry") >= 1, "pulling the trigger on an empty gun clicks (dry_fire)")

	# Axe swing via the melee key (no executable enemy nearby).
	intent.set(&"melee", true)
	await u.frames(3)
	u.check(_last("swung").size() == 2 and _last("swung")[1] == &"axe", "melee key swings the tactical axe")
	var view_model: Node = player.get_node("Head/Camera/ViewModel")
	u.check(view_model.get("_shown") == weapons.get("current") and (weapons.get("current") as Resource).get("id") == &"axe", "view model shows the axe during the swing")
	await u.frames(40)
	u.check(not bool(weapons.get("swinging")), "axe swing finishes")
	u.check((weapons.get("current") as Resource).get("id") == &"glock17", "after a quick melee the Glock is back in hand")
	u.check(view_model.get("_shown") == weapons.get("current"), "view model shows the weapon the weapon system holds")
	# Slot 1 holds the axe; the fire button swings it.
	intent.set(&"weapon_slot", 1)
	await u.frames(20)
	u.check((weapons.get("current") as Resource).get("id") == &"axe" and view_model.get("_shown") == weapons.get("current"), "slot 1 equips the axe in hand")
	var swings_before := _count("swung")
	intent.set(&"fire_pressed", true)
	await u.frames(3)
	u.check(_count("swung") == swings_before + 1, "fire button swings the equipped axe")
	await u.frames(40)
	u.check((weapons.get("current") as Resource).get("id") == &"axe", "an equipped axe stays in hand after swinging")
	u.data["events"] = events.size()
	u.finish("M0_WEAPONS_RESULT")


func _frames_until_reload_done(u: Object) -> int:
	var before := _count("reload_finished")
	var frames := 0
	while _count("reload_finished") == before and frames < 600:
		await physics_frame
		frames += 1
	return frames


func _count(kind: String) -> int:
	var n := 0
	for e in events:
		if e[0] == kind:
			n += 1
	return n


func _last(kind: String) -> Array:
	for i in range(events.size() - 1, -1, -1):
		if events[i][0] == kind:
			return events[i]
	return []
