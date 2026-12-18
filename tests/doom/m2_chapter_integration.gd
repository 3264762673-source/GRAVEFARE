extends SceneTree
## INT-01 four-chapter integration: the main menu offers C1-C4, the level chain runs
## C1 -> C2 -> C3 -> C4 and C4 returns to the menu, chapters 2-4 start with the late
## loadout without duplicating it, each chapter maps to its footstep surface, and the
## music / ambience chapter tables reuse the documented placeholder streams.
##   engine-cli check run --project <game> --script <game>/tests/doom/m2_chapter_integration.gd --label INT-01 --headless

const Util = preload("res://tests/doom/check_util.gd")

const EXPECTED_MAPS: Array[Array] = [
	["c1_m1", "res://game/levels/C1M1.tscn", "第一章 · 信息茧房"],
	["c2_m1", "res://game/levels/C2M1.tscn", "第二章 · 终端坟场"],
	["c3_m1", "res://game/levels/C3M1.tscn", "第三章 · 童话书堡"],
	["c4_m1", "res://game/levels/C4M1.tscn", "第四章 · 废土朋克"],
]

var footsteps: Array[StringName] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	var bus: Node = root.get_node("CombatEvents")
	bus.player_footstep.connect(func(surface: StringName) -> void: footsteps.append(surface))
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var gs: Node = root.get_node("GameState")
	var player: Node = game.get("player")
	var weapons: Node = player.get_node("Weapons")

	u.check(bool(menus.call(&"main_menu_visible")), "main menu is open at launch")
	var maps: Array = menus.get("maps")
	u.check(maps.size() == EXPECTED_MAPS.size(), "menu lists four chapter maps")
	for i in EXPECTED_MAPS.size():
		var entry: Dictionary = maps[i]
		u.check(String(entry.get("id")) == EXPECTED_MAPS[i][0], "menu entry %d uses id %s" % [i, EXPECTED_MAPS[i][0]])
		u.check(String(entry.get("path")) == EXPECTED_MAPS[i][1], "menu entry %d points at %s" % [i, EXPECTED_MAPS[i][1]])
		u.check(String(entry.get("title")) == EXPECTED_MAPS[i][2], "menu entry %d is titled %s" % [i, EXPECTED_MAPS[i][2]])
		u.check(bool(entry.get("enabled")), "menu entry %d is enabled" % i)
		u.check(ResourceLoader.exists(String(entry.get("path"))), "%s scene exists" % EXPECTED_MAPS[i][0])

	# Chapter 1 keeps the basic kit; the later chapters add AK-74N and MP-133.
	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(6)
	u.check(StringName((game.get("level") as Node).get("level_id")) == &"c1_m1", "menu starts chapter 1")
	u.check(_owns(weapons, &"glock17") and _owns(weapons, &"axe"), "chapter 1 has the Glock and axe")
	u.check(not _owns(weapons, &"ak74n") and not _owns(weapons, &"mp133"), "chapter 1 does not start with the late firearms")
	u.check(_owned_size(weapons) == 2, "chapter 1 owns exactly two weapons")
	u.check(String((game.get("level") as Node).get("next_level_path")) == "res://game/levels/C2M1.tscn", "chapter 1 leads to chapter 2")

	menus.call(&"choose_and_start", &"root", "c2_m1")
	await u.frames(6)
	var level: Node = game.get("level")
	u.check(StringName(level.get("level_id")) == &"c2_m1", "menu starts chapter 2")
	u.check(_has_late_kit(weapons), "chapter 2 has Glock, axe, AK-74N and MP-133")
	u.check(_owned_size(weapons) == 6, "chapter 2 owns the four classic weapons plus the chapter-1 arsenal pair")
	u.check(String(level.get("next_level_path")) == "res://game/levels/C3M1.tscn", "chapter 2 leads to chapter 3")

	# Footsteps: C2/C4 metal, C1/C3 floor. Drive the real player on the C2 spawn floor.
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var intent: Object = player.get("intent")
	var spawn: Vector3 = player.global_position
	for chapter: int in [1, 2, 3, 4]:
		gs.set(&"chapter", chapter)
		footsteps.clear()
		player.global_position = spawn + Vector3(0.0, 0.05, 0.0)
		player.rotation.y = PI
		await u.frames(3)
		player.set(&"velocity", Vector3.ZERO)
		intent.set(&"move", Vector2(0, 1))
		await u.frames(45)
		intent.set(&"move", Vector2.ZERO)
		var expected: StringName = &"metal" if chapter == 2 or chapter == 4 else &"floor"
		u.check(footsteps.size() >= 1, "chapter %d walking emits footsteps" % chapter)
		u.check(footsteps.all(func(s: StringName) -> bool: return s == expected),
			"chapter %d footsteps are %s" % [chapter, expected])
	gs.set(&"chapter", 2)

	# C2 -> C3 -> C4 through the real "next map" path, then C4 falls back to the menu.
	game.call(&"next_level")
	await u.frames(6)
	level = game.get("level")
	u.check(StringName(level.get("level_id")) == &"c3_m1", "next map from chapter 2 loads chapter 3")
	u.check(int(level.get("chapter")) == 3, "chapter 3 level declares chapter 3")
	u.check(_has_late_kit(weapons), "chapter 3 starts with the late kit")
	u.check(_owned_size(weapons) == 8, "chapter 3 owns the classic four plus four arsenal weapons")
	u.check(String(level.get("next_level_path")) == "res://game/levels/C4M1.tscn", "chapter 3 leads to chapter 4")

	game.call(&"next_level")
	await u.frames(6)
	level = game.get("level")
	u.check(StringName(level.get("level_id")) == &"c4_m1", "next map from chapter 3 loads chapter 4")
	u.check(int(level.get("chapter")) == 4, "chapter 4 level declares chapter 4")
	u.check(_has_late_kit(weapons), "chapter 4 starts with the late kit")
	u.check(_owned_size(weapons) == 10, "chapter 4 owns the classic four plus six arsenal weapons")
	u.check(String(level.get("next_level_path")) == "", "chapter 4 has no next level")

	# Re-entering chapter 4 from the menu must not duplicate weapons or reserve ammo.
	var reserve_before: Dictionary = (weapons.get("reserve") as Dictionary).duplicate()
	menus.call(&"choose_and_start", &"sudo", "c4_m1")
	await u.frames(6)
	u.check(StringName(gs.get("protagonist")) == &"sudo", "menu hero choice applies to chapter 4")
	u.check(_owned_size(weapons) == 10, "restarting chapter 4 still owns the same ten weapons")
	u.check((weapons.get("reserve") as Dictionary) == reserve_before, "restarting chapter 4 does not stack reserve ammo")
	u.check(bool(menus.call(&"main_menu_visible")) == false, "starting a map hides the main menu")

	# C4 exit: results offer the ending, and the ending returns to the menu.
	level = game.get("level")
	var exits: Array = level.call(&"members", &"exit")
	u.check(not exits.is_empty(), "chapter 4 exposes its exit")
	if not exits.is_empty():
		(exits[0] as Node).emit_signal(&"reached")
	await u.frames(5)
	u.check(bool(menus.call(&"results_visible")), "finishing chapter 4 opens the results screen")
	u.check(String((menus.call(&"results_primary_button") as Button).text) == "查看结局", "chapter 4 results offer the ending")
	(menus.call(&"results_primary_button") as Button).pressed.emit()
	await u.frames(3)
	u.check(bool(menus.call(&"ending_visible")), "chapter 4 leads into the ending")
	(menus.call(&"ending_menu_button") as Button).pressed.emit()
	await u.frames(3)
	u.check(bool(menus.call(&"main_menu_visible")), "finishing chapter 4 returns to the main menu")
	u.check(StringName((game.get("level") as Node).get("level_id")) == &"c4_m1", "returning to the menu keeps chapter 4 loaded underneath")

	# Music and ambience chapter tables: four entries, C3 aliases C1, C4 aliases C2.
	var music: Node = game.get_node("AudioDirector/MusicSlot/MusicPlayer")
	var sets: Array = music.get("chapters")
	u.check(sets.size() == 4, "music player has four chapter sets")
	if sets.size() == 4:
		u.check(int((sets[2] as Resource).get("chapter")) == 3, "music set 3 is chapter 3")
		u.check(int((sets[3] as Resource).get("chapter")) == 4, "music set 4 is chapter 4")
		u.check(_cue_id(sets[2], "explore") == &"c3_explore", "chapter 3 explore cue has its own id")
		u.check(_cue_id(sets[3], "explore") == &"c4_explore", "chapter 4 explore cue has its own id")
		u.check(_same_stream(sets[2], sets[0]), "chapter 3 music aliases chapter 1 streams")
		u.check(_same_stream(sets[3], sets[1]), "chapter 4 music aliases chapter 2 streams")

	var ambience: Node = game.get_node("AudioDirector/AmbienceSlot/AmbiencePlayer")
	var beds: Array = ambience.get("chapter_beds")
	var trims: PackedFloat32Array = ambience.get("chapter_bed_trim_db")
	u.check(beds.size() == 4 and trims.size() == 4, "ambience has four beds and four trims")
	if beds.size() == 4 and trims.size() == 4:
		u.check(beds[2] == beds[0], "chapter 3 bed aliases chapter 1")
		u.check(beds[3] == beds[1], "chapter 4 bed aliases chapter 2")
		u.check(is_equal_approx(trims[2], trims[0]), "chapter 3 keeps the chapter 1 trim")
		u.check(is_equal_approx(trims[3], trims[1]), "chapter 4 keeps the chapter 2 trim")
	var c3_spots: Array = ambience.call(&"spots_for", 3)
	var c4_spots: Array = ambience.call(&"spots_for", 4)
	u.check(c3_spots == ambience.call(&"spots_for", 1), "chapter 3 spot families alias chapter 1")
	u.check(c4_spots == ambience.call(&"spots_for", 2), "chapter 4 spot families alias chapter 2")

	u.finish("INT-01")


func _owns(weapons: Node, id: StringName) -> bool:
	return bool(weapons.call(&"has_weapon", id))


func _owned_size(weapons: Node) -> int:
	return (weapons.get("owned") as Array).size()


func _has_late_kit(weapons: Node) -> bool:
	return _owns(weapons, &"glock17") and _owns(weapons, &"axe") \
		and _owns(weapons, &"ak74n") and _owns(weapons, &"mp133")


func _same_stream(a: Resource, b: Resource) -> bool:
	var a_explore: Resource = a.get("explore")
	var b_explore: Resource = b.get("explore")
	var a_combat: Resource = a.get("combat")
	var b_combat: Resource = b.get("combat")
	var a_overclock: Resource = a.get("overclock")
	var b_overclock: Resource = b.get("overclock")
	return a_explore.get("stream") == b_explore.get("stream") \
		and a_combat.get("stream") == b_combat.get("stream") \
		and a_overclock.get("stream") == b_overclock.get("stream")


func _cue_id(music_set: Resource, layer: String) -> StringName:
	var cue: Resource = music_set.get(layer)
	return StringName(cue.get("id"))
