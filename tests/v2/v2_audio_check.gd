extends SceneTree
## D40-AUDIO check: V2 xeno voices, V2 music set / menu theme / witch boss loop, stingers.
## Rendered only (music timing; headless gives false timing failures):
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_audio_check.gd --label D40-AUD --resolution 1280x720
## Prints V2_AUDIO_RESULT checks=N failures=M and writes $CHECK_OUT/result.json.
## Part 1 drives a standalone EnemyVoices with stand-in enemies that carry the real enemy
## data resources; part 2 a standalone MusicPlayer; part 3 the real main scene (V2 menu
## theme at launch, V2 set in the real mission).

const VOICES_SCENE := "res://audio/enemies/EnemyVoices.tscn"
const MUSIC_SCENE := "res://audio/music/MusicPlayer.tscn"
const DATA := {
	&"xeno": "res://game/data/enemies/xeno.tres",
	&"xeno_brute": "res://game/data/enemies/xeno_brute.tres",
	&"xeno_brute_boss": "res://game/data/enemies/xeno_brute_boss.tres",
	&"xeno_spitter": "res://game/data/enemies/xeno_spitter.tres",
	&"xeno_bloater": "res://game/data/enemies/xeno_bloater.tres",
	&"xeno_winged": "res://game/data/enemies/xeno_winged.tres",
	&"xeno_witch": "res://game/data/enemies/xeno_witch.tres",
	&"scroller": "res://game/data/enemies/scroller.tres",
}
const SCENES := {
	"res://game/v2/enemies/Xeno.tscn": &"xeno",
	"res://game/v2/enemies/XenoBrute.tscn": &"xeno_brute",
	"res://game/v2/enemies/XenoBruteBoss.tscn": &"xeno_brute_boss",
	"res://game/v2/enemies/XenoSpitter.tscn": &"xeno_spitter",
	"res://game/v2/enemies/XenoBloater.tscn": &"xeno_bloater",
	"res://game/v2/enemies/XenoWinged.tscn": &"xeno_winged",
	"res://game/v2/enemies/XenoWitch.tscn": &"xeno_witch",
	"res://game/v2/training/TrainingXeno.tscn": &"xeno",
}
## Families every V2 kind must own (streams present).
const FAMILIES := {
	&"xeno": [&"alert", &"windup", &"hurt", &"death", &"idle"],
	&"xeno_brute": [&"roar", &"windup", &"hurt", &"death", &"heavy_step"],
	&"xeno_brute_boss": [&"roar", &"windup", &"hurt", &"death", &"heavy_step"],
	&"xeno_spitter": [&"windup", &"hurt", &"death"],
	&"xeno_bloater": [&"swell", &"hurt"],
	&"xeno_winged": [&"alert", &"dive", &"grounded", &"death"],
	&"xeno_witch": [&"cast", &"scream", &"nova", &"teleport", &"kneel", &"dissolve", &"hurt"],
}
const STAND_IN := """extends Node3D
var data: Resource
var state: StringName = &"idle"
var alive: bool = true
func is_alive() -> bool:
	return alive
func aim_point() -> Vector3:
	return global_position + Vector3.UP * 1.5
"""
const FAKE_MENUS := """extends Node
var open: bool = true
var v2: bool = true
func main_menu_visible() -> bool:
	return open
func v2_menu_visible() -> bool:
	return open and v2
"""

var _checks: int = 0
var _failures: PackedStringArray = []
var _data: Dictionary = {}
var _events: Node
var _stand_in: GDScript
var _voices: Node
var _played: Array[Array] = []
var _stingers: Array[StringName] = []


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _seconds(t: float) -> void:
	var end: int = Time.get_ticks_msec() + int(t * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame


func _emit(signal_name: StringName, args: Array) -> void:
	_events.callv(&"emit_signal", [signal_name] + args)


func _run() -> void:
	_events = root.get_node_or_null(^"CombatEvents")
	_expect(_events != null, "CombatEvents autoload present")
	_stand_in = GDScript.new()
	_stand_in.source_code = STAND_IN
	_stand_in.reload()
	await _check_voices()
	await _check_music()
	await _check_game()
	_finish()


# ------------------------------------------------------------------ enemy voices


func _enemy(kind: StringName, at: Vector3 = Vector3.ZERO) -> Node3D:
	var e := Node3D.new()
	e.set_script(_stand_in)
	e.set(&"data", load(String(DATA[kind])))
	e.name = "StandIn_%s_%d" % [kind, _played.size() + root.get_child_count()]
	root.add_child(e)
	e.global_position = at
	return e


func _on_voice(kind: StringName, family: StringName, _position: Vector3) -> void:
	_played.append([kind, family])


func _heard(kind: StringName, family: StringName) -> bool:
	for entry: Array in _played:
		if entry[0] == kind and entry[1] == family:
			return true
	return false


## Fresh stand-in per event, and the family min-interval clock reset, so a family's real
## rate limit (tested separately by the swarm) never hides it here.
func _state_plays(
		kind: StringName,
		state: StringName,
		family: StringName,
		prior: StringName = &""
) -> void:
	var e: Node3D = _enemy(kind)
	if prior != &"":
		_emit(&"enemy_state_changed", [e, prior])
	(_voices.get(&"_family_last") as Dictionary).clear()
	(_voices.get(&"_enemy_last") as Dictionary).clear() # per-enemy gap after the prior state
	_played.clear()
	_emit(&"enemy_state_changed", [e, state])
	_expect(
			_heard(kind, family),
			"%s state %s plays %s (got %s)" % [kind, state, family, str(_played)]
	)
	e.queue_free()


func _cue_plays(kind: StringName, cue: StringName, family: StringName) -> void:
	var e: Node3D = _enemy(kind)
	(_voices.get(&"_family_last") as Dictionary).clear()
	_played.clear()
	_emit(&"enemy_cue", [e, cue])
	_expect(_heard(kind, family), "%s cue %s plays %s (got %s)" % [kind, cue, family, str(_played)])
	e.queue_free()


func _check_voices() -> void:
	var voices: Node = (load(VOICES_SCENE) as PackedScene).instantiate()
	_voices = voices
	voices.set(&"allow_dummy_driver", true)
	_expect(&"allow_dummy_driver" in voices, "EnemyVoices.allow_dummy_driver exists")
	root.add_child(voices)
	voices.connect(&"voice_played", _on_voice)
	_emit(&"level_started", [&"v2_test", 4])
	# Kind detection: real enemy scenes' data ids, longest prefix first.
	for path: String in SCENES:
		var node: Node = (load(path) as PackedScene).instantiate()
		var kind: StringName = voices.call(&"kind_of", node)
		_expect(
				kind == SCENES[path],
				"%s detected as %s (got %s)" % [path.get_file(), SCENES[path], kind]
		)
		node.free()
	var witch_probe: Node3D = _enemy(&"xeno_witch")
	_expect(
			voices.call(&"kind_of", witch_probe) == &"xeno_witch",
			"xeno_witch is not detected as xeno"
	)
	var scroller_probe: Node3D = _enemy(&"scroller")
	_expect(
			voices.call(&"kind_of", scroller_probe) == &"scroller",
			"classic scroller still detected"
	)
	witch_probe.free()
	scroller_probe.free()
	# Every V2 family exists with loadable streams.
	var streams: int = 0
	for kind: StringName in FAMILIES:
		var ids: Array = voices.call(&"family_ids", kind)
		for family: StringName in FAMILIES[kind]:
			_expect(ids.has(family), "%s owns family %s" % [kind, family])
	for prop: String in [
		"xeno_sounds",
		"brute_sounds",
		"spitter_sounds",
		"bloater_sounds",
		"winged_sounds",
		"witch_sounds",
	]:
		for sound: Resource in voices.get(prop):
			var list: Array = sound.get(&"streams")
			_expect(
					list.size() >= 1
					and list.all(func(s: Variant) -> bool: return s is AudioStream),
					"%s/%s streams load" % [prop, sound.get(&"id")]
			)
			streams += list.size()
	_data["v2_voice_streams"] = streams
	_expect(streams >= 40, "at least 40 V2 voice streams (%d)" % streams)
	# Events -> families, per kind.
	_state_plays(&"xeno", &"chase", &"alert")
	_state_plays(&"xeno", &"windup", &"windup", &"chase")
	_state_plays(&"xeno", &"lunge", &"windup", &"chase")
	_state_plays(&"xeno", &"stagger", &"hurt", &"chase")
	_state_plays(&"xeno", &"dead", &"death", &"chase")
	var idle_xeno: Node3D = _enemy(&"xeno")
	_played.clear()
	voices.call(&"play_for", idle_xeno, &"xeno", &"idle")
	_expect(_heard(&"xeno", &"idle"), "xeno idle chatter plays")
	idle_xeno.queue_free()
	for kind: StringName in [&"xeno_brute", &"xeno_brute_boss"]:
		_state_plays(kind, &"chase", &"roar")
		_state_plays(kind, &"charge", &"roar", &"chase")
		_state_plays(kind, &"combo", &"windup", &"chase")
		_state_plays(kind, &"sweep", &"windup", &"chase")
		_state_plays(kind, &"slam", &"windup", &"chase")
		_state_plays(kind, &"charge_windup", &"windup", &"chase")
		_state_plays(kind, &"stagger", &"hurt", &"chase")
		_state_plays(kind, &"dead", &"death", &"chase")
		_state_plays(kind, &"executable", &"roar", &"chase")
	_state_plays(&"xeno_spitter", &"chase", &"windup")
	_state_plays(&"xeno_spitter", &"windup", &"windup", &"chase")
	_state_plays(&"xeno_spitter", &"stagger", &"hurt", &"chase")
	_state_plays(&"xeno_spitter", &"dead", &"death", &"chase")
	_cue_plays(&"xeno_bloater", &"bloater_swell", &"swell")
	_state_plays(&"xeno_bloater", &"stagger", &"hurt", &"chase")
	_state_plays(&"xeno_winged", &"chase", &"alert")
	_state_plays(&"xeno_winged", &"windup", &"dive", &"chase")
	_state_plays(&"xeno_winged", &"lunge", &"dive", &"chase")
	_cue_plays(&"xeno_winged", &"winged_grounded", &"grounded")
	_state_plays(&"xeno_winged", &"dead", &"death", &"chase")
	_state_plays(&"xeno_witch", &"volley", &"cast", &"float")
	_state_plays(&"xeno_witch", &"spear", &"cast", &"float")
	_state_plays(&"xeno_witch", &"stagger", &"hurt", &"float")
	_cue_plays(&"xeno_witch", &"witch_scream", &"scream")
	_cue_plays(&"xeno_witch", &"witch_nova", &"nova")
	_cue_plays(&"xeno_witch", &"witch_teleport_warn", &"teleport")
	_cue_plays(&"xeno_witch", &"witch_teleport_in", &"teleport")
	_cue_plays(&"xeno_witch", &"witch_kneel", &"kneel")
	_cue_plays(&"xeno_witch", &"witch_dissolve", &"dissolve")
	# Later chases of an alerted xeno stay quiet (the alert is the first-spotted moment).
	var once: Node3D = _enemy(&"xeno")
	_emit(&"enemy_state_changed", [once, &"chase"])
	_emit(&"enemy_state_changed", [once, &"windup"])
	await _seconds(0.5)
	_played.clear()
	_emit(&"enemy_state_changed", [once, &"chase"])
	_expect(not _heard(&"xeno", &"alert"), "second chase of one xeno plays no alert")
	once.queue_free()
	# The boss voice is deeper than the brute's.
	var boss: Node3D = _enemy(&"xeno_brute_boss")
	var boss_voice: AudioStreamPlayer3D = voices.call(
			&"play_for",
			boss,
			&"xeno_brute_boss",
			&"hurt",
			true
	)
	_expect(
			boss_voice != null and boss_voice.pitch_scale < 0.9,
			"brute boss voice pitched down (%s)"
			% (str(boss_voice.pitch_scale) if boss_voice != null else "no voice")
	)
	boss.queue_free()
	# Brute footsteps come from its movement (brutes emit no step cue).
	var walker: Node3D = _enemy(&"xeno_brute", Vector3(2, 0, 2))
	_emit(&"enemy_state_changed", [walker, &"chase"])
	await _frames(2)
	_played.clear()
	for i in 8:
		walker.global_position += Vector3(0.5, 0, 0)
		await _frames(1)
	_expect(_heard(&"xeno_brute", &"heavy_step"), "walking brute plays heavy_step")
	walker.queue_free()
	voices.call(&"stop_all")
	await _seconds(0.3)
	# Swarm: 30 xenos notice the player in one frame.
	_emit(&"level_started", [&"v2_test", 4])
	var swarm: Array[Node3D] = []
	for i in 30:
		swarm.append(
				_enemy(&"xeno", Vector3(float(i % 6) * 1.5 - 4.0, 0, -6.0 - float(i / 6) * 1.5))
		)
	_played.clear()
	for e: Node3D in swarm:
		_emit(&"enemy_state_changed", [e, &"chase"])
	var busy: int = _busy(voices)
	var cap: int = int(voices.get(&"max_voices"))
	var family_cap: int = int(voices.get(&"xeno_max_same_family"))
	_data["swarm_voice_events"] = _played.size()
	_data["swarm_busy_voices"] = busy
	_expect(_played.size() >= 1, "swarm plays an alert")
	_expect(
			_played.size() <= family_cap,
			"swarm alerts within the xeno family cap (%d > %d)" % [_played.size(), family_cap]
	)
	_expect(busy <= cap, "swarm within max_voices (%d > %d)" % [busy, cap])
	# Everyone winds up at once: windups are urgent but still bounded by the pool.
	_played.clear()
	for e: Node3D in swarm:
		_emit(&"enemy_state_changed", [e, &"windup"])
	busy = _busy(voices)
	_data["swarm_windup_busy"] = busy
	_expect(busy <= cap, "30 windups within max_voices (%d > %d)" % [busy, cap])
	_expect(
			_family_count(voices, &"xeno", &"windup") <= family_cap,
			"30 windups within the family cap"
	)
	for e: Node3D in swarm:
		e.queue_free()
	voices.call(&"stop_all")
	voices.queue_free()
	await _frames(2)


func _busy(voices: Node) -> int:
	var count: int = 0
	for child: Node in voices.get_children():
		if child is AudioStreamPlayer3D and (child as AudioStreamPlayer3D).playing:
			count += 1
	return count


func _family_count(voices: Node, kind: StringName, family: StringName) -> int:
	var owners: Dictionary = voices.get(&"_owner_of")
	var count: int = 0
	for player: AudioStreamPlayer3D in owners:
		var entry: Dictionary = owners[player]
		if (
				player.playing
				and StringName(entry.get("kind", &"")) == kind
				and StringName(entry.get("family", &"")) == family
		):
			count += 1
	return count


# ------------------------------------------------------------------ music


func _on_stinger(stinger: StringName) -> void:
	_stingers.append(stinger)


func _wait_layer(music: Node, layer: StringName, limit: float) -> bool:
	var end: int = Time.get_ticks_msec() + int(limit * 1000.0)
	while Time.get_ticks_msec() < end:
		if music.call(&"current_layer") == layer:
			return true
		await process_frame
	return music.call(&"current_layer") == layer


func _check_music() -> void:
	var menus_script := GDScript.new()
	menus_script.source_code = FAKE_MENUS
	menus_script.reload()
	var menus := Node.new()
	menus.set_script(menus_script)
	menus.name = "FakeMenus"
	root.add_child(menus)
	var music: Node = (load(MUSIC_SCENE) as PackedScene).instantiate()
	_expect(&"allow_dummy_driver" in music, "MusicPlayer.allow_dummy_driver exists")
	music.set(&"allow_dummy_driver", true)
	music.set(&"menus_path", menus.get_path())
	root.add_child(music)
	music.connect(&"stinger_started", _on_stinger)
	var v2_set: Resource = music.get(&"v2_set")
	var v2_menu: Resource = music.get(&"v2_menu_track")
	var v2_boss: Resource = music.get(&"v2_boss_track")
	var chapters: Array = music.get(&"chapters")
	_expect(
			v2_set != null and v2_menu != null and v2_boss != null,
			"MusicPlayer has the V2 set, menu and boss tracks"
	)
	if v2_set == null or v2_menu == null or v2_boss == null:
		return
	var explore: AudioStreamPlayer = music.get_node(^"Explore")
	var combat: AudioStreamPlayer = music.get_node(^"Combat")
	var menu_voice: AudioStreamPlayer = music.get_node(^"Menu")
	var stinger: AudioStreamPlayer = music.get_node(^"Stinger")
	for track: Resource in [v2_set.get(&"explore"), v2_set.get(&"combat"), v2_menu, v2_boss]:
		var stream: AudioStreamOggVorbis = track.get(&"stream") as AudioStreamOggVorbis
		_expect(stream != null and stream.loop, "%s is a looping OGG" % track.get(&"id"))
	_expect(
			is_equal_approx(
					float(v2_set.get(&"explore").get(&"bpm")),
					float(v2_set.get(&"combat").get(&"bpm"))
			),
			"V2 explore and combat share the tempo"
	)
	# V2 menu theme while the V2 menu shows; classic theme for the classic menu.
	await _frames(3)
	_expect(music.call(&"current_layer") == &"menu", "menu layer while the menu is open")
	_expect(
			music.call(&"menu_track_id") == &"v2_menu"
			and menu_voice.stream == v2_menu.get(&"stream"),
			"V2 menu plays the V2 menu theme"
	)
	_expect(menu_voice.playing, "menu voice playing")
	menus.set(&"v2", false)
	await _frames(3)
	_expect(
			music.call(&"menu_track_id") == &"menu"
			and menu_voice.stream == (music.get(&"menu_track") as Resource).get(&"stream"),
			"classic menu keeps the classic theme"
	)
	menus.set(&"v2", true)
	await _frames(3)
	_expect(music.call(&"menu_track_id") == &"v2_menu", "back to the V2 theme")
	menus.set(&"open", false)
	await _frames(2)
	# V2 level -> V2 set; classic C1 -> C1 set.
	_emit(&"level_started", [&"v2_hall", 4])
	await _frames(2)
	_expect(
			music.call(&"current_set_id") == &"v2",
			"V2 level uses the V2 set (%s)" % music.call(&"current_set_id")
	)
	_expect(
			explore.stream == v2_set.get(&"explore").get(&"stream") and explore.playing,
			"V2 explore layer playing"
	)
	_expect(combat.stream == v2_set.get(&"combat").get(&"stream"), "V2 combat layer loaded")
	_emit(&"level_started", [&"c1_m1", 1])
	await _frames(2)
	_expect(music.call(&"current_set_id") == &"c1", "classic C1 uses the C1 set")
	_expect(
			explore.stream == (chapters[0] as Resource).get(&"explore").get(&"stream"),
			"C1 explore stream"
	)
	_emit(&"level_started", [&"c4_m1", 4])
	await _frames(2)
	_expect(
			explore.stream == (chapters[3] as Resource).get(&"explore").get(&"stream"),
			"classic C4 keeps its chapter set"
	)
	# Witch fight from explore: boss loop takes the combat voice; back to V2 combat after death.
	_emit(&"level_started", [&"v2_spire", 4])
	await _frames(2)
	var witch: Node3D = _enemy(&"xeno_witch", Vector3(0, 0, -8))
	var xeno: Node3D = _enemy(&"xeno", Vector3(2, 0, -6))
	_emit(&"enemy_state_changed", [xeno, &"chase"])
	_expect(not bool(music.call(&"boss_music_active")), "a xeno does not start the boss track")
	_emit(&"enemy_state_changed", [xeno, &"dead"])
	_emit(&"enemy_state_changed", [witch, &"float"])
	_expect(bool(music.call(&"boss_music_active")), "witch entrance starts the boss track")
	_expect(
			music.call(&"combat_track_id") == &"v2_witch_boss"
			and combat.stream == v2_boss.get(&"stream"),
			"boss loop on the combat voice"
	)
	_expect(
			await _wait_layer(music, &"combat", 3.5),
			"combat layer during the witch fight (%s)" % music.call(&"current_layer")
	)
	_expect(combat.playing and combat.stream == v2_boss.get(&"stream"), "boss loop playing")
	# Her teleports / kneel keep the boss loop.
	_emit(&"enemy_state_changed", [witch, &"teleport"])
	_emit(&"enemy_cue", [witch, &"witch_kneel"])
	_expect(bool(music.call(&"boss_music_active")), "boss loop holds through teleport and kneel")
	_emit(&"enemy_state_changed", [witch, &"dead"])
	_emit(&"enemy_cue", [witch, &"witch_dissolve"])
	_expect(not bool(music.call(&"boss_music_active")), "boss track ends at her death")
	_expect(
			music.call(&"combat_track_id") == &"v2_combat"
			and combat.stream == v2_set.get(&"combat").get(&"stream"),
			"V2 combat layer back after her death"
	)
	_expect(
			await _wait_layer(music, &"explore", 9.0),
			"calm returns to V2 explore after the boss (%s)" % music.call(&"current_layer")
	)
	# A second witch entrance in the same level does not restart the boss loop.
	_emit(&"enemy_state_changed", [witch, &"float"])
	_expect(not bool(music.call(&"boss_music_active")), "boss track plays once per level")
	witch.queue_free()
	xeno.queue_free()
	# Witch joins mid-combat: the combat voice switches at once.
	_emit(&"level_started", [&"v2_spire", 4])
	await _frames(2)
	var fighter: Node3D = _enemy(&"xeno", Vector3(1, 0, -4))
	_emit(&"enemy_state_changed", [fighter, &"chase"])
	_expect(await _wait_layer(music, &"combat", 3.5), "V2 combat before the witch")
	_expect(
			combat.stream == v2_set.get(&"combat").get(&"stream"),
			"V2 combat stream before the witch"
	)
	var witch2: Node3D = _enemy(&"xeno_witch", Vector3(0, 0, -10))
	_emit(&"enemy_cue", [witch2, &"witch_teleport_in"])
	await _frames(2)
	_expect(
			combat.stream == v2_boss.get(&"stream") and combat.playing,
			"witch mid-combat swaps the combat voice to the boss loop"
	)
	# Stingers still play (and end the boss loop).
	_stingers.clear()
	_emit(&"level_finished", [{}])
	await _frames(2)
	_expect(
			_stingers.has(&"victory")
			and stinger.stream == (music.get(&"victory_track") as Resource).get(&"stream")
			and stinger.playing,
			"victory stinger plays"
	)
	_expect(not bool(music.call(&"boss_music_active")), "victory ends the boss track")
	_emit(&"level_started", [&"v2_spire", 4])
	await _frames(2)
	_stingers.clear()
	_emit(&"player_died", [&"xeno"])
	await _frames(2)
	_expect(
			_stingers.has(&"death")
			and stinger.stream == (music.get(&"death_track") as Resource).get(&"stream")
			and stinger.playing,
			"death stinger plays"
	)
	fighter.queue_free()
	witch2.queue_free()
	music.call(&"stop_music")
	music.queue_free()
	menus.queue_free()
	await _frames(2)


# ------------------------------------------------------------------ real game


func _check_game() -> void:
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	while current_scene == null:
		await process_frame
	await _frames(4)
	var game: Node = current_scene.get_node_or_null("GameRoot")
	_expect(game != null, "GameRoot loaded")
	if game == null:
		return
	var music: Node = game.get_node_or_null(^"AudioDirector/MusicSlot/MusicPlayer")
	var voices: Node = game.get_node_or_null(^"AudioDirector/AmbienceSlot/EnemyVoices")
	_expect(music != null, "MusicPlayer in the game")
	_expect(
			voices != null and (voices.get(&"witch_sounds") as Array).size() > 0,
			"game EnemyVoices carries the V2 sounds"
	)
	if music == null:
		return
	music.call(&"set_active_for_tests")
	var menus: Node = game.get_node("MenuLayer/Menus")
	game.call(&"open_main_menu")
	await _frames(4)
	_expect(bool(menus.call(&"v2_menu_visible")), "V2 main menu is the front door")
	_expect(
			music.call(&"current_layer") == &"menu" and music.call(&"menu_track_id") == &"v2_menu",
			"real V2 main menu plays the V2 theme (%s / %s)"
			% [music.call(&"current_layer"), music.call(&"menu_track_id")]
	)
	_expect(bool(music.call(&"is_playing_voice", &"menu")), "real menu voice playing")
	game.call(&"start_v2_mission")
	for i in 240:
		if music.call(&"current_set_id") == &"v2" and music.call(&"current_layer") == &"explore":
			break
		await process_frame
	var level: Node = game.get(&"level")
	var level_id: String = String(level.get(&"level_id")) if level != null else ""
	_data["game_level"] = level_id
	_expect(level_id.begins_with("v2_"), "real V2 mission started (%s)" % level_id)
	_expect(
			music.call(&"current_set_id") == &"v2",
			"real V2 mission plays the V2 set (%s)" % music.call(&"current_set_id")
	)
	_expect(
			music.call(&"current_layer") == &"explore"
			and bool(music.call(&"is_playing_voice", &"explore")),
			"real V2 explore layer playing"
	)
	await _check_m5_prewarm(game, music)
	music.call(&"stop_music")


## D40-WEBFIX: the real M5. Its LoadStager (and the runtime monster prewarm when no other runs)
## instances frozen (PROCESS_MODE_DISABLED) witch copies offscreen after entry; they must neither
## start nor use up the boss music. Then the real witch fight switches to the boss loop and her
## death falls back.
func _check_m5_prewarm(game: Node, music: Node) -> void:
	# The M1 intro shot starts its prewarm on a deferred call: let it run before replacing the
	# level (replacing it in the same frame leaves the deferred call on a node outside the tree).
	await _seconds(4.0)
	game.call(&"start_level", load("res://game/v2/spire/V2Spire.tscn"), false)
	var level: Node = null
	var stager: Node = null
	var frozen_witches := 0
	var boss_events := [0]
	var events: Node = root.get_node(^"/root/CombatEvents")
	var count_witch := func(enemy: Node3D, _state: StringName) -> void:
		if enemy != null and enemy.has_method(&"total_health_ratio"):
			boss_events[0] += 1
	events.connect(&"enemy_state_changed", count_witch)
	var end: int = Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < end:
		await process_frame
		level = game.get(&"level")
		if level == null or String(level.get(&"level_id")) != "v2_spire":
			continue
		var marine: Node = game.get(&"player")
		if marine != null and not bool(marine.get(&"invulnerable")):
			# The plaza xenos attack at once; a death stinger would pause the tree and the prewarm.
			marine.set(&"invulnerable", true)
			marine.call(&"set_input_owner", &"script")
		for node: Node in level.find_children("*", "Node3D", true, false):
			if node.process_mode == Node.PROCESS_MODE_DISABLED and node.has_method(&"total_health_ratio"):
				frozen_witches = maxi(frozen_witches, 1)
		stager = level.get_node_or_null(^"LoadStager")
		var runtime: Node = level.get_node_or_null(^"RuntimeMonsterPrewarm")
		var stager_done: bool = stager == null or bool(stager.call(&"is_done"))
		var runtime_done: bool = runtime == null or bool(runtime.get(&"done"))
		if stager_done and runtime_done and Time.get_ticks_msec() > end - 12000:
			break
	events.disconnect(&"enemy_state_changed", count_witch)
	_expect(level != null and String(level.get(&"level_id")) == "v2_spire", "real M5 started")
	_expect(stager != null and bool(stager.call(&"is_done")), "M5 load stager finished its offscreen prewarm")
	_data["m5_prewarm_frozen_witch_seen"] = frozen_witches
	_data["m5_prewarm_witch_state_events"] = boss_events[0]
	_expect(boss_events[0] >= 1, "a frozen prewarm witch reported a state during entry (%d events)" % boss_events[0])
	await _seconds(3.0)
	var layer: StringName = music.call(&"current_layer")
	_data["m5_after_prewarm"] = [String(layer), String(music.call(&"combat_track_id"))]
	_expect(music.call(&"current_set_id") == &"v2", "M5 plays the V2 set")
	_expect(layer in [&"explore", &"combat"], "M5 after the prewarm + 3 s: V2 explore/combat layer (%s)" % layer)
	_expect(not bool(music.call(&"boss_music_active")), "the frozen prewarm witch does not start the boss music")
	_expect(music.call(&"combat_track_id") == &"v2_combat", "combat voice still holds v2_combat (%s)" % music.call(&"combat_track_id"))
	# The real witch enters through the mission (tower-top trigger path).
	var mission: Node = level.get_node(^"Mission")
	var player: Node3D = game.get(&"player")
	player.set(&"invulnerable", true)
	mission.call(&"_start_boss")
	var witch: Node3D = mission.get(&"witch")
	await _frames(3)
	_expect(witch != null and bool(music.call(&"boss_music_active")), "the real witch's entrance starts the boss music")
	_expect(music.call(&"combat_track_id") == &"v2_witch_boss", "boss loop on the combat voice (%s)" % music.call(&"combat_track_id"))
	_expect(await _wait_layer(music, &"combat", 3.5), "combat layer during the real witch fight (%s)" % music.call(&"current_layer"))
	if witch != null:
		_emit(&"enemy_state_changed", [witch, &"dead"])
		_emit(&"enemy_cue", [witch, &"witch_dissolve"])
	await _frames(2)
	_expect(not bool(music.call(&"boss_music_active")), "boss music falls back after her death")
	_expect(music.call(&"combat_track_id") == &"v2_combat", "V2 combat back after her death (%s)" % music.call(&"combat_track_id"))


func _finish() -> void:
	var ok: bool = _failures.is_empty()
	_data["failures"] = _failures
	print("V2_AUDIO_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	for failure: String in _failures:
		print("  FAIL: ", failure)
	var out_dir: String = OS.get_environment("CHECK_OUT")
	if not out_dir.is_empty():
		var file := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify({ "ok": ok, "data": _data }))
			file.close()
	quit(0 if ok else 1)
