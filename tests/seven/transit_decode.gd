extends SceneTree
## Sample Godot's actual Theora output after drawing, with the presentation clock recorded.
## Compare source regions on a common coordinate grid after checking native pixels.

const Util = preload("res://tests/doom/check_util.gd")
const Cinema = preload("res://game/greyline/transit/cinema.gd")
const CINEMA := "res://assets/client/greyline/cinema/transit"
const SIZE := Vector2i(854, 480)
const TAIL := [0, 15, 45, 59]
const BEATS := {
	"12": [
		0,
		2,
		8,
		15,
		16,
		18,
		21,
		22,
		105,
		161,
		221,
		222,
		239,
		240,
		420,
		426,
		427,
		429,
		435,
		479,
		480,
	],
	"23": [0, 89, 136, 137, 138, 239, 240, 324, 325, 365, 405, 428, 479, 480, 486, 491],
	"34": [
		0,
		15,
		16,
		25,
		26,
		30,
		42,
		46,
		72,
		98,
		239,
		240,
		270,
		271,
		281,
		285,
		303,
		304,
		320,
		345,
		467,
		479,
		480,
	],
	"45": [0, 8, 16, 181, 183, 229, 230, 233, 234, 239, 240, 300, 360, 420, 479, 480],
}
const CENTRES := {
	"12": Vector2i(281, 244),
	"23": Vector2i(298, 427),
	"34": Vector2i(670, 198),
	"45": Vector2i(404, 427),
}
const PATCH := Vector2i(236, 106)
var u: RefCounted


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if "--pilot" in OS.get_cmdline_user_args():
		var wire := await _decode("34_tail", TAIL)
		_wire("tail", wire, 15, 45)
	else:
		var atlas := Image.create(PATCH.x * 6, PATCH.y * 4, false, Image.FORMAT_RGBA8)
		var row: int = 0
		for name: String in BEATS:
			var main := await _decode(name, BEATS[name] + [600, 615, 645, 660, 719])
			var tail := await _decode(name + "_tail", TAIL)
			if not main.is_empty() and not tail.is_empty():
				_compare(name, main, tail, atlas, row)
			row += 1
		u.check(atlas.save_png(u.out_dir.path_join("phases.png")) == OK, "phase strips")
	u.finish("TRANSIT_DECODE_RESULT")


func _decode(name: String, samples: Array) -> Dictionary:
	var player := VideoStreamPlayer.new()
	player.expand = true
	var native: Vector2i = Cinema.CLIPS["transit" + name].size
	player.size = Vector2(native)
	player.volume = 0.0
	player.stream = Cinema.stream("transit" + name, CINEMA + name + ".ogv")
	if player.stream == null:
		player.free()
		u.check(false, name + " failed media validation")
		return {}
	root.add_child(player)
	await RenderingServer.frame_post_draw
	var started := Time.get_ticks_msec()
	player.play()
	var shot: int = 0
	var times := {}
	var frames := {}
	while player.is_playing() and Time.get_ticks_msec() - started < 65000:
		await RenderingServer.frame_post_draw
		if not player.is_playing() or shot >= samples.size():
			continue
		var position := player.stream_position
		if position <= 0.0 or position * 30.0 < samples[shot]:
			continue
		var texture := player.get_video_texture()
		if texture == null:
			continue
		var image := texture.get_image()
		if image == null or image.is_empty():
			continue
		var frame: int = samples[shot]
		var label := "%s_%03d" % [name, frame]
		times[label] = [position, Time.get_ticks_msec() - started, str(image.get_size())]
		u.check(image.get_size() == native, label + " full frame")
		u.check(position * 30.0 < frame + 1.0, label + " source interval")
		frames[frame] = image
		shot += 1
	var complete := shot == samples.size() and not player.is_playing()
	u.check(complete, name + " all requested draws and natural end")
	u.data[name] = times
	player.stop()
	player.stream = null
	player.queue_free()
	await process_frame
	for frame: int in frames:
		var image: Image = frames[frame]
		image.convert(Image.FORMAT_RGBA8)
		var path: String = u.out_dir.path_join("%s_%03d.png" % [name, frame])
		u.check(image.save_png(path) == OK, name + " retain sample")
		image.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_BILINEAR)
	return frames if complete else {}


func _compare(name: String, main: Dictionary, tail: Dictionary, atlas: Image, row: int) -> void:
	var centre: Vector2i = CENTRES[name]
	var patch := Rect2i(centre - PATCH / 2, PATCH)
	var indices := [main[615], main[645], tail[0], tail[15], tail[45], tail[59]]
	for n in indices.size():
		atlas.blit_rect(indices[n], patch, Vector2i(n, row) * PATCH)
	var background := Rect2i(20, 15, PATCH.x, PATCH.y)
	var full := Rect2i(Vector2i.ZERO, SIZE)
	var movement := {
		"main": _mad(main[615], main[645], patch),
		"tail": _mad(tail[15], tail[45], patch),
		"still_main": _mad(main[615], main[645], background),
		"still_tail": _mad(tail[15], tail[45], background),
		"main_to_tail": _mad(main[719], tail[0], full),
		"wrap": _mad(tail[59], tail[0], full),
		"B": _mad(main[239], main[240], full),
		"C": _mad(main[479], main[480], full),
	}
	u.data[name + "_delta"] = movement
	for phase in ["main", "tail"]:
		u.check(
				movement[phase][0] > movement["still_" + phase][0],
				name + phase + " localized motion"
		)
		u.check(movement[phase][1] > 4, name + phase + " visible swing")
	for seam in ["main_to_tail", "wrap"]:
		u.check(movement[seam][0] < 5.0, name + seam + " continuous ambient")
	for cut in ["B", "C"]:
		u.check(movement[cut][0] > 10.0, name + cut + " picture cut")
	if name == "34":
		_wire("main", main, 615, 645)
		_wire("tail", tail, 15, 45)


func _wire(label: String, frames: Dictionary, a: int, b: int) -> void:
	if frames.is_empty():
		return
	var peaks: Array[int] = []
	for index: int in [a, b]:
		var profile: Array[float] = []
		for y in range(188, 204):
			var total := 0.0
			for x in range(650, 690):
				total += frames[index].get_pixel(x, y).get_luminance() * 255.0
			profile.append(snappedf(total / 40.0, 0.01))
		peaks.append(profile.find(profile.max()) + 188)
		u.data["wire_%s_%d" % [label, index]] = profile
	u.check(abs(peaks[0] - peaks[1]) >= 2, "T34 wire changes position " + label)


func _mad(a: Image, b: Image, area: Rect2i) -> Array:
	var total := 0.0
	var peak := 0.0
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var diff := (
					absf(a.get_pixel(x, y).get_luminance() - b.get_pixel(x, y).get_luminance())
					* 255.0
			)
			peak = maxf(diff, peak)
			total += diff
	return [total / area.get_area(), peak]
