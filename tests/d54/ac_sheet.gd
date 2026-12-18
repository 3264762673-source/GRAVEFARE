extends SceneTree
## D54-AC: before/after contact sheet. Each row is one shot name; left column the baseline
## image, right column the D-54 image, each scaled to 640x360, with a 6 px gap. Images come from
## two directories passed as arguments; the sheet is saved as JPEG (quality 0.85) when `out` ends
## in .jpg, otherwise PNG.
##   $GODOT_BIN --headless --path <game> --script res://tests/d54/ac_sheet.gd -- \
##       out=<sheet.png> before=<dir>/<prefix> after=<dir>/<prefix> names=a,b,c
## For every name it loads `<before>a.png` and `<after>a.png`. Prints D54_AC_SHEET_RESULT.

const CELL := Vector2i(640, 360)
const GAP := 6


func _initialize() -> void:
	var args := {}
	for a: String in OS.get_cmdline_user_args():
		var i := a.find("=")
		if i > 0:
			args[a.substr(0, i)] = a.substr(i + 1)
	var names: PackedStringArray = String(args.get("names", "")).split(",", false)
	var sheet := Image.create(CELL.x * 2 + GAP, (CELL.y + GAP) * names.size(), false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.1, 0.1, 0.1))
	var placed := 0
	for r in names.size():
		for c in 2:
			var path := "%s%s.png" % [String(args.get("before" if c == 0 else "after", "")), names[r]]
			var img := Image.load_from_file(path)
			if img == null:
				print("D54_AC_SHEET missing %s" % path)
				continue
			img.convert(Image.FORMAT_RGB8)
			img.resize(CELL.x, CELL.y, Image.INTERPOLATE_BILINEAR)
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, CELL), Vector2i(c * (CELL.x + GAP), r * (CELL.y + GAP)))
			placed += 1
	var out := String(args.get("out", "sheet.png"))
	var err := sheet.save_jpg(out, 0.85) if out.ends_with(".jpg") else sheet.save_png(out)
	print("D54_AC_SHEET_RESULT placed=%d expected=%d err=%d out=%s" % [placed, names.size() * 2, err, out])
	quit(0 if err == OK and placed == names.size() * 2 else 1)
