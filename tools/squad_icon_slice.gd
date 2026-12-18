extends SceneTree
## SQ-UIART icon slicer (no Python imaging needed). Cuts the 4x4 magenta-background icon sheets in
## docs/art/icons/ into one transparent PNG per icon plus an atlas with UV rectangles.
##   engine-cli check run --project <project> --script <project>/tools/squad_icon_slice.gd --headless
## Writes res://ui/icons/squad/<name>.png (ICON_PX square), res://ui/icons/squad/atlas.png and
## atlas.json ({"size": [w, h], "icons": {name: {"rect": [x, y, w, h], "uv": [u0, v0, u1, v1]}}}).
## Prints SQ_ICON_SLICE_RESULT icons=N failures=M.

const ICON_PX := 128
const KEY := Color(1.0, 0.0, 1.0)
## Key distance (0..1 per channel, Euclidean) below which a pixel is fully transparent / above opaque.
const LO := 0.28
const HI := 0.55
const SHEETS := {
	"res://docs/art/icons/squad_icons_sheet_a.png": [
		"root_slash", "root_cannon", "root_charge", "root_firewall",
		"root_slam", "sudo_bolt", "sudo_kunai", "sudo_blink",
		"sudo_trap", "sudo_mark", "daemon_minigun", "daemon_rocket",
		"daemon_turret", "daemon_wall", "daemon_orbital", "patch_bolt",
	],
	"res://docs/art/icons/squad_icons_sheet_b.png": [
		"patch_hammer", "patch_shield", "patch_judgment", "patch_descent",
		"coin", "level", "crate", "skull",
		"timer", "arrow", "health", "shield",
		"burst", "jump", "interact", "objective",
	],
}
const OUT_DIR := "res://ui/icons/squad/"


func _init() -> void:
	var failures: int = 0
	var icons: Array[Dictionary] = []
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	for sheet_path in SHEETS.keys():
		var sheet := Image.load_from_file(ProjectSettings.globalize_path(sheet_path))
		if sheet == null or sheet.is_empty():
			push_error("missing sheet %s" % sheet_path)
			failures += 1
			continue
		sheet.convert(Image.FORMAT_RGBA8)
		var names: Array = SHEETS[sheet_path]
		var cw: int = sheet.get_width() / 4
		var ch: int = sheet.get_height() / 4
		for i in names.size():
			var cell := sheet.get_region(Rect2i((i % 4) * cw, (i / 4) * ch, cw, ch))
			var icon: Image = _key_and_fit(cell)
			if icon == null:
				push_error("empty cell %s" % names[i])
				failures += 1
				continue
			var out: String = OUT_DIR + String(names[i]) + ".png"
			icon.save_png(ProjectSettings.globalize_path(out))
			icons.append({"name": names[i], "image": icon})
	# Atlas: 8 columns of ICON_PX cells.
	var cols: int = 8
	var rows: int = int(ceil(float(icons.size()) / cols))
	var atlas := Image.create_empty(cols * ICON_PX, rows * ICON_PX, false, Image.FORMAT_RGBA8)
	var table: Dictionary = {}
	for i in icons.size():
		var pos := Vector2i((i % cols) * ICON_PX, (i / cols) * ICON_PX)
		atlas.blit_rect(icons[i]["image"], Rect2i(0, 0, ICON_PX, ICON_PX), pos)
		table[icons[i]["name"]] = {
			"rect": [pos.x, pos.y, ICON_PX, ICON_PX],
			"uv": [float(pos.x) / atlas.get_width(), float(pos.y) / atlas.get_height(),
				float(pos.x + ICON_PX) / atlas.get_width(), float(pos.y + ICON_PX) / atlas.get_height()],
		}
	atlas.save_png(ProjectSettings.globalize_path(OUT_DIR + "atlas.png"))
	var f := FileAccess.open(OUT_DIR + "atlas.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"size": [atlas.get_width(), atlas.get_height()], "cell": ICON_PX,
		"source": SHEETS.keys(), "icons": table}, "\t"))
	f.close()
	print("SQ_ICON_SLICE_RESULT icons=%d failures=%d" % [icons.size(), failures])
	quit(0 if failures == 0 else 1)


## Removes the magenta key (alpha from key distance, colour un-mixed from the key), crops to the
## opaque bounds, pads to a square with a small margin and scales to ICON_PX.
func _key_and_fit(cell: Image) -> Image:
	var w: int = cell.get_width()
	var h: int = cell.get_height()
	var min_p := Vector2i(w, h)
	var max_p := Vector2i(-1, -1)
	for y in h:
		for x in w:
			var c: Color = cell.get_pixel(x, y)
			var d: float = Vector3(c.r - KEY.r, c.g - KEY.g, c.b - KEY.b).length()
			var a: float = clampf((d - LO) / (HI - LO), 0.0, 1.0)
			if a <= 0.0:
				cell.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var r: float = clampf((c.r - (1.0 - a) * KEY.r) / a, 0.0, 1.0)
			var g: float = clampf((c.g - (1.0 - a) * KEY.g) / a, 0.0, 1.0)
			var b: float = clampf((c.b - (1.0 - a) * KEY.b) / a, 0.0, 1.0)
			# Residual pink fringe: pull red/blue toward green when both clearly exceed it.
			if a < 1.0 and r > g + 0.15 and b > g + 0.15:
				var m: float = maxf(g, minf(r, b) * 0.6)
				r = minf(r, m + 0.1)
				b = minf(b, m + 0.1)
			cell.set_pixel(x, y, Color(r, g, b, a))
			if a > 0.5:
				min_p = Vector2i(mini(min_p.x, x), mini(min_p.y, y))
				max_p = Vector2i(maxi(max_p.x, x), maxi(max_p.y, y))
	if max_p.x < 0:
		return null
	var bw: int = max_p.x - min_p.x + 1
	var bh: int = max_p.y - min_p.y + 1
	var side: int = int(maxi(bw, bh) * 1.08) + 2
	var square := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	var src := Rect2i(min_p, Vector2i(bw, bh)).grow(1).intersection(Rect2i(0, 0, w, h))
	square.blit_rect(cell, src, Vector2i((side - src.size.x) / 2, (side - src.size.y) / 2))
	square.resize(ICON_PX, ICON_PX, Image.INTERPOLATE_LANCZOS)
	return square
