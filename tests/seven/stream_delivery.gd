extends SceneTree
## External caller. Run against --main-pack with only the SDK pack directory
## available over HTTP. Never mount PCKs by hand or simulate an entitlement.

const STOPS := [
	"res://game/induction/FieldBelfry.tscn",
	"res://game/greyline/foundry/FieldFoundry.tscn",
	"res://game/greyline/yard/FieldRailyard.tscn",
	"res://game/greyline/archive/FieldReliquary.tscn",
	"res://game/greyline/dawn/FieldDawn.tscn",
]
var failed := 0
const ECHO_CUES := [
	"move aim swap vitals ready fire blade armor reload lever scope dash",
	"valve valve_back heat", "escort catch_up points", "archive extract guard", "socket board rejoin",
]


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, what: String) -> void:
	if not ok:
		failed += 1
		push_error(what)


func _check_chapter(delivery: Node, chapter: int, isolated: bool) -> void:
	var plan := load("res://game/greyline/quality/field_shaders.gd") as Script
	var required := {}
	for chapters: String in plan.CHAPTERS:
		if str(chapter) in chapters:
			for path: String in plan.CHAPTERS[chapters]:
				required[path] = true
				_expect(load(path) is Shader, "Missing shader for map%d: %s" % [chapter, path])
	_expect(not required.is_empty(), "Empty chapter shader list")
	print("STREAM_SHADERS map", chapter, " ", required.size())
	var expected := {"route": chapter >= 3, "freight": chapter in [3, 5], "wings": chapter >= 4, "showcase": true}
	if isolated:
		for group in delivery._groups:
			if group in expected or group == "classic" or group.begins_with("map"):
				var needed: bool = expected.get(group, group == "map%d" % chapter)
				_expect(delivery.mounted(group) == needed, "Unexpected mount status for " + group)
	var dynamic := ["res://game/induction/epilogue/FieldEpilogue.tscn"]
	if delivery._groups.has("showcase"):
		_expect(delivery.mounted("showcase"), "Missing field equipment")
		dynamic.append("res://game/v2/menu/StationDisplay.tscn")
	if expected.freight:
		dynamic.append("res://assets/client/greyline/armory/Switchgear.tscn")
		dynamic.append("res://assets/client/greyline/armory/Rack/Switchgear.tscn")
	if expected.wings:
		dynamic.append("res://game/v2/enemies/XenoWinged.tscn")
		dynamic.append("res://game/v2/enemies/XenoWingedCorpse.tscn")
	for path in dynamic:
		var scene := load(path) as PackedScene
		_expect(scene != null and scene.can_instantiate(), path)
	for cue in ECHO_CUES[chapter - 1].split(" "):
		var path := "res://audio/echo/en/%s.wav" % cue
		_expect(load(path) is AudioStream, path)


func _check_cinema_tiers(delivery: Node) -> void:
	var cinema := load("res://game/greyline/transit/cinema.gd")
	var tiers: Array[StringName] = [&"high", &"low"]
	if "--cinema-high-only" in OS.get_cmdline_user_args():
		tiers = [&"high"]
	for tier in tiers:
		for chapter in range(1, 5):
			# Exercise the campaign scheduler. Calling the low-level loader directly
			# would pass even if a cold campaign never requested a reel.
			await delivery.projection(chapter, tier)
			var group := "cinema-%s-t%d%d" % [tier, chapter, chapter + 1]
			_expect(delivery.mounted(group), "Cinema pack unavailable " + group)
			var stem := "transit%d%d_%s" % [chapter, chapter + 1, tier]
			var tail := "transit%d%d_tail_%s" % [chapter, chapter + 1, tier]
			for clip in [stem, tail]:
				var base := String(clip).trim_suffix("_" + String(tier))
				_expect(cinema.variant(base, tier, delivery) == clip, "Mounted variant selected " + clip)
				var authored: String = cinema.path(clip)
				var movie: String = delivery.movie(authored)
				var video: VideoStream = cinema.stream(clip, movie)
				_expect(video != null and video.file == movie, "Cinema decode failed " + clip)
				if video != null:
					print("STREAM_CINEMA_TIER ", clip, " ", FileAccess.get_sha256(movie))


func _run() -> void:
	var host := Node.new()
	root.add_child(host)
	var api := load("res://game/greyline/quality/field_delivery.gd")
	var delivery: Node = api.install(host)
	if delivery == null:
		push_error("Expected a streamed export")
		quit(1)
		return
	var start := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	if "--offline-check" in args:
		_expect(not await delivery.require_groups(["station"], null, true), "offline request returned success")
		_expect(not delivery.mounted("station"), "offline content was mounted")
		print("STREAM_OFFLINE_RESULT failures=", failed)
		quit(failed)
		return
	if "--all-packs" in args:
		for group in delivery._groups:
			var ready: bool = await delivery.require_groups([group], null, false)
			_expect(ready, "Unable to fetch " + group)
			print("STREAM_GROUP ", group, " ", ready)
	elif not await delivery.require_groups(["station"], null, true):
		push_error("Station unavailable")
		quit(1)
		return
	print("STREAM_STATION ", Time.get_ticks_msec() - start)
	var entry := load("res://game/greyline/quality/mobile_entry.gd") as Script
	var game := load(entry.STREAM_ROOT) as PackedScene
	_expect(game != null and game.can_instantiate(), "GameRoot failed")
	var menu := load("res://game/v2/menu/V2MainMenu.tscn") as PackedScene
	_expect(menu != null and menu.can_instantiate(), "Menu failed")
	if delivery._groups.has("showcase") and "--all-packs" not in args:
		_expect(not delivery.mounted("showcase"), "Display fetched at boot")
		_expect(not ResourceLoader.has_cached("res://assets/models/V2-MARINE/V2-MARINE.tscn"), "Marine at boot")
		_expect(not ResourceLoader.has_cached("res://game/v2/weapons/bolter.tres"), "Bolter at boot")
		_expect(not ResourceLoader.has_cached("res://game/v2/weapons/chainsword.tres"), "Chainsword at boot")
	var score: Node = load("res://audio/greyline_music/campaign_score.gd").new()
	var isolated := 0
	for arg in args:
		if arg.begins_with("--isolated="):
			isolated = arg.get_slice("=", 1).to_int()
			_expect(isolated >= 1 and isolated <= 5, "Invalid chapter")
	for c in range(1,6):
		if isolated and c != isolated:
			continue
		var group := "map%d" % c
		_expect(await delivery.require_groups(["field", group], null, false), group)
		_expect(delivery.mounted(group), "Not mounted " + group)
		score.prepare_chapter(c)
		var level := load(STOPS[c-1]) as PackedScene
		_expect(level != null and level.can_instantiate(), STOPS[c-1])
		_check_chapter(delivery, c, isolated > 0)
		if c > 1:
			for stems in [score.chapters, score.kits, score.basses, score.riffs]:
				_expect(stems[c-2] != null, "Missing chapter stem")
		print("STREAM_MAP ", c, " ", level != null)
		await process_frame
	score.free()
	if "--films" in args:
		var cinema := load("res://game/greyline/transit/cinema.gd")
		for c in range(1,6):
			if c == 5:
				# A verified assembled OGV survives relaunch. Only cold starts
				# need to mount the source pack again.
				var cached: bool = cinema.valid("after_two_taps", "user://field_after_two_taps.ogv")
				await delivery.projection(c, &"low")
				_expect(cached or delivery.mounted("epilogue"), "Final replay must use the epilogue pack")
			else:
				await delivery.projection(c)
			var stem := "after_two_taps" if c == 5 else "transit%d%d" % [c, c+1]
			for ext in ([".ogv"] if c == 5 else [".ogv", "_tail.ogv"]):
				var movie: String = delivery.movie(stem + ext)
				var video: VideoStream = cinema.stream((stem + ext).get_basename(), movie)
				_expect(video != null and video.file == movie, stem)
				if video == null:
					continue
				print("STREAM_MOVIE ", stem + ext, " ", FileAccess.get_sha256(movie))
	if "--cinema-tiers" in args:
		await _check_cinema_tiers(delivery)
	print("STREAM_RESULT failures=", failed)
	host.queue_free()
	await process_frame
	quit(0 if failed == 0 else 1)
