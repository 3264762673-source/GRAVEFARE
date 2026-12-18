extends "res://tests/induction/field_touch.gd"
## Exercise the earliest permitted skip. A synthetic move onto the first pad
## makes the trigger deterministic even with very different draw rates. A
## collectible omitted from the reveal pass may be freed before its turn.

var _picked: int


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/economy/entry")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for i in 800:
			if not game.boot_loading():
				break
			await process_frame
	game.touch.force_visible = true
	game.start_induction(2)
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	film = level.get_node("Orders")
	var stager: Node = level.get_node("LoadStager")
	var pack: Area3D = level.get_node("Pickups/Item_1")
	var box: Area3D = level.get_node("Pickups/Item_0")
	var lead: int = 0
	for i in 96:
		await process_frame
		lead += 1
		if film.preparing or film._skip_age < film.skip_guard:
			continue
		film.skip()
		break
	u.check(not paused and not film.active, "earliest allowed skip returns player control")
	u.check(box.is_visible_in_tree(), "supply visible before first possible approach")
	u.check(pack.is_visible_in_tree(), "health pack visible before first possible approach")
	u.data["reveal_frames"] = lead
	u.data["pending"] = stager._pending.size()
	print("ECONOMY_ENTRY ", lead, " reveal frames, pending ", stager._pending.size())
	root.get_node("CombatEvents").pickup_collected.connect(_pickup)
	player.invulnerable = true
	player.health = 50.0
	await _teleport(pack.global_position, pack.global_position + Vector3.FORWARD)
	u.check(not is_instance_valid(pack) and _picked == 25, "one physical pickup")
	for i in 42:
		await process_frame
	u.check(stager.is_done() and not stager.is_processing(), "reveal queue drains after pickup")
	u.check(not level.has_node("Pickups/Item_1") and _picked == 25, "pickup stays consumed")
	game.open_main_menu()
	await u.frames(4)
	u.finish("FIELD_ECONOMY_ENTRY_RESULT")


func _pickup(kind: StringName, amount: int) -> void:
	if kind == &"health":
		_picked += amount
