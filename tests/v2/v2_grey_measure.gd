extends SceneTree
## D40-LIGHT readability measure: mean grey (0-255, Rec.601 luma) of whole screenshots and of their
## centre (middle half in each axis), for PNG / JPG paths given as user args (res:// or absolute).
## Prints one GREY line per image and V2_GREY_RESULT; writes $CHECK_OUT/result.json.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_grey_measure.gd --headless -- <img> [<img> ...]


func _initialize() -> void:
	var data := {}
	for path in OS.get_cmdline_user_args():
		var img := Image.load_from_file(path)
		if img == null or img.is_empty():
			data[path] = "unreadable"
			continue
		img.convert(Image.FORMAT_RGB8)
		var whole := _mean(img, Rect2i(Vector2i.ZERO, img.get_size()))
		var s := img.get_size()
		var centre := _mean(img, Rect2i(s / 4, s / 2))
		data[path.get_file()] = [snappedf(whole, 0.1), snappedf(centre, 0.1)]
		print("GREY %s mean=%.1f centre=%.1f" % [path.get_file(), whole, centre])
	var out := OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var file := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({ "ok": true, "data": data }))
		file.close()
	print("V2_GREY_RESULT images=%d" % data.size())
	quit()


func _mean(img: Image, rect: Rect2i) -> float:
	var total := 0.0
	var n := 0
	for y in range(rect.position.y, rect.end.y, 2):
		for x in range(rect.position.x, rect.end.x, 2):
			var c := img.get_pixel(x, y)
			total += (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) * 255.0
			n += 1
	return total / maxf(float(n), 1.0)
