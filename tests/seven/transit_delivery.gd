extends SceneTree
## Headless checks use isolated reel data. A rendered run also decodes every
## movie from user:// and verifies actual frames. SDK mounts use stream_delivery.gd.

const Util = preload("res://tests/doom/check_util.gd")
const Cinema = preload("res://game/greyline/transit/cinema.gd")
const FOLDER := "res://assets/client/greyline/cinema/"

var u: RefCounted
var delivery: Reels
var ready: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _part(data: PackedByteArray, total: int) -> Resource:
	var part := Resource.new()
	part.set_meta("frames", data)
	part.set_meta("total", total)
	return part


func _run() -> void:
	u = Util.new(self)
	if not u.out_dir.is_absolute_path() or not OS.get_user_data_dir().begins_with(u.out_dir + "/"):
		quit(2)
		return
	for profile in ["mobile-low", "mobile-mid", "mobile-high", "medium", "high", "", null, 100]:
		var expected := &"high" if profile in ["mobile-mid", "mobile-high"] else &"low"
		u.check(Cinema.delivery_tier(true, profile) == expected, "Android mounted profile " + str(profile))
		u.check(Cinema.delivery_tier(false, profile) == &"low", "non-Android " + str(profile))
	delivery = Reels.new()
	root.add_child(delivery)
	delivery.add_to_group(&"field_delivery")
	delivery.movie_ready.connect(func(clip: String) -> void: ready.append(clip))
	await _faults()
	for clip: String in Cinema.CLIPS:
		var source := FOLDER + clip + ".ogv"
		var bytes := FileAccess.get_file_as_bytes(source)
		u.check(Cinema.valid(clip, source) and bytes.size() < 4000000, clip + " approved source")
		if clip.begins_with("transit") and not clip.ends_with("_tail"):
			var tail := FileAccess.get_file_as_bytes(FOLDER + clip + "_tail.ogv")
			u.check(bytes.size() + tail.size() < 4000000, clip + " combined budget")
		var split := mini(700000, bytes.size() - 1)
		delivery.parts = [
			_part(bytes.slice(0, split), bytes.size()),
			_part(bytes.slice(split), bytes.size()),
		]
		await delivery._unpack(clip, delivery._film_epoch)
		var target: String = delivery.movie(source)
		u.check(not target.is_empty() and target.begins_with("user://"), clip + " published")
		var stream := Cinema.stream(clip, target)
		u.check(stream != null and stream.file == target, clip + " direct stream")
		if stream != null and DisplayServer.get_name() != "headless":
			await _picture(clip, stream)
	u.check(ready.size() == Cinema.CLIPS.size(), "exactly one notification per complete reel")
	for tier: StringName in [&"high", &"low"]:
		u.check(Cinema.variant("transit12", tier) == "transit12", String(tier) + " falls back to base clip")
	Cinema.register_bundled_variants()
	for clip: String in ["transit12", "transit23", "transit34", "transit45"]:
		for tier: StringName in [&"high", &"low"]:
			var variant := Cinema.variant(clip, tier)
			u.check(variant == "%s_%s" % [clip, String(tier)], clip + " " + String(tier) + " bundled variant selected")
			u.check(Cinema.valid(variant, Cinema.path(variant)), clip + " " + String(tier) + " bundled file integrity")
			var variant_stream := Cinema.stream(variant, Cinema.path(variant))
			u.check(variant_stream != null, clip + " " + String(tier) + " bundled stream opens")
			if variant_stream != null and DisplayServer.get_name() != "headless":
				await _picture(variant, variant_stream)
			var tail := Cinema.variant(clip + "_tail", tier)
			u.check(tail == "%s_tail_%s" % [clip, String(tier)], clip + " " + String(tier) + " bundled tail selected")
			u.check(Cinema.valid(tail, Cinema.path(tail)), clip + " " + String(tier) + " bundled tail integrity")
			var tail_stream := Cinema.stream(tail, Cinema.path(tail))
			u.check(tail_stream != null, clip + " " + String(tier) + " bundled tail stream opens")
			if tail_stream != null and DisplayServer.get_name() != "headless":
				await _picture(tail, tail_stream)
	var base_meta: Dictionary = Cinema.CLIPS["transit12"]
	Cinema.register_variant(
		"transit12", &"low", FOLDER + "transit12.ogv", base_meta.bytes, base_meta.size, base_meta.sha256
	)
	u.check(Cinema.variant("transit12", &"low") == "transit12_low", "registered low clip is selected")
	u.check(Cinema.valid("transit12_low", Cinema.path("transit12_low")), "registered clip passes integrity")
	Cinema._variants.clear()
	delivery._movies.clear()
	await delivery.projection(1)
	u.check(not delivery.movie("transit12").is_empty(), "verified cache survives offline restart")
	delivery.queue_free()
	await process_frame
	u.finish("TRANSIT_DELIVERY_RESULT")


func _faults() -> void:
	var clip := "transit12"
	var data := FileAccess.get_file_as_bytes(FOLDER + clip + ".ogv")
	var total := data.size()
	var first := _part(data.slice(0, 1000), total)
	var corrupt := data.duplicate()
	corrupt[total - 21] ^= 1
	var wrong_type := _part(data, total)
	wrong_type.set_meta("total", "invalid")
	for bad in [
		[first],
		[wrong_type],
		[_part(data.slice(1000), total), first],
		[_part(corrupt, total)],
		[_part(data, total + 1)],
		[first, _part(data.slice(1000), total - 1)],
		[first, _part(data, total)],
		[_part(PackedByteArray(), total)],
		[Resource.new()],
	]:
		delivery.parts.assign(bad)
		await delivery._unpack(clip, delivery._film_epoch)
		u.check(ready.is_empty() and delivery.movie(clip).is_empty(), "invalid reel not published")
		u.check(
				delivery._reel_sink == null and delivery._temporary.is_empty(),
				"failed sink retired"
		)
	delivery.parts = [_part(data, total)]
	delivery._unpack(clip, delivery._film_epoch)
	var partial := delivery._temporary
	u.check(not partial.is_empty() and FileAccess.file_exists(partial), "write in progress")
	delivery.cancel_projection()
	u.check(
			delivery._reel_sink == null and not FileAccess.file_exists(partial),
			"cancel closed and removed"
	)
	await process_frame
	u.check(ready.is_empty() and delivery.movie(clip).is_empty(), "late completion ignored")
	# Abort at the last yield of a one-chunk write, while the byte count already matches.
	var tail := clip + "_tail"
	var short := FileAccess.get_file_as_bytes(FOLDER + tail + ".ogv")
	delivery.parts = [_part(short, short.size())]
	delivery._unpack(tail, delivery._film_epoch)
	partial = delivery._temporary
	delivery.cancel_projection()
	await process_frame
	u.check(ready.is_empty() and not FileAccess.file_exists(partial), "final chunk cancelled")
	# Leave a stale, same-length cache file. It must not count as ready when
	# offline, and the subsequent successful assembly must replace it.
	var stale := FileAccess.open("user://field_transit12.ogv", FileAccess.WRITE)
	u.check(stale.store_buffer(corrupt), "stale fixture written")
	stale.close()
	await delivery.projection(1)
	u.check(ready.is_empty() and delivery.movie(clip).is_empty(), "stale cache rejected")


func _picture(clip: String, stream: VideoStream) -> void:
	var player := VideoStreamPlayer.new()
	player.expand = true
	player.volume = 0
	player.size = Vector2(Cinema.metadata(clip).size)
	player.stream = stream
	root.add_child(player)
	player.play()
	var decoded := false
	for frame in 120:
		await RenderingServer.frame_post_draw
		var texture := player.get_video_texture()
		if player.stream_position <= 0.05 or texture == null:
			continue
		var image := texture.get_image()
		decoded = image != null and image.get_size() == Cinema.metadata(clip).size
		u.data[clip] = [str(texture.get_size()), player.stream_position]
		break
	u.check(decoded and player.is_playing(), clip + " real decoded frame")
	player.stop()
	player.stream = null
	player.queue_free()
	await process_frame


class Reels extends "res://game/greyline/quality/field_delivery.gd":
	var parts: Array[Resource] = []

	func _read_reel(_clip: String, part: int) -> Resource:
		return parts[part] if part < parts.size() else null
