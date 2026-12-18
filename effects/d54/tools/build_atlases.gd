extends SceneTree
## D54-VFX: builds the runtime texture atlases in effects/d54/textures/ from the generated source
## sheets in effects/d54/source/ (each source is a 2x2 grid of separate items on transparency).
## Run (no rendering needed):
##   engine-cli check run --project <wt> --script <wt>/effects/d54/tools/build_atlases.gd --headless
## Prints per-cell statistics (coverage, mean colour, centroid, long axis) so the layout can be
## checked without opening the images, then D54_ATLAS_RESULT checks=N failures=M.

const SRC := "res://effects/d54/source/"
const DST := "res://effects/d54/textures/"

var _checks: int = 0
var _fails: Array[String] = []


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DST))
	# Directional blood spray flipbook: keep the frame registration (origin at left-centre).
	_grid("blood_splash_seq_src.png", "blood_splash_seq.png", 256, &"keep")
	# Four splash silhouettes, cropped and centred (random-rotation contact burst).
	_grid("blood_splash_src.png", "blood_splash_var.png", 256, &"centre")
	_grid("blood_drops_src.png", "blood_drops.png", 128, &"centre")
	_grid("blood_mist_src.png", "blood_mist.png", 256, &"centre")
	_grid("muzzle_flash_src.png", "muzzle_side.png", 256, &"root_left")
	_grid("muzzle_front_src.png", "muzzle_front.png", 256, &"centre")
	_grid("impact_sparks_src.png", "impact_fx.png", 256, &"centre")
	_decal_atlas()
	_chevron()
	print("D54_ATLAS_RESULT checks=%d failures=%d %s" % [_checks, _fails.size(), str(_fails)])
	quit(0 if _fails.is_empty() else 1)


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_fails.append(label)


func _load(file: String) -> Image:
	var img := Image.load_from_file(ProjectSettings.globalize_path(SRC + file))
	if img == null or img.is_empty():
		_check(false, "load " + file)
		return null
	img.convert(Image.FORMAT_RGBA8)
	return img


## Quadrant q (0..3, row-major) of a 2x2 sheet.
func _quadrant(img: Image, q: int) -> Image:
	var w: int = img.get_width() / 2
	var h: int = img.get_height() / 2
	return img.get_region(Rect2i((q % 2) * w, (q / 2) * h, w, h))


## Opaque bounding box (alpha > threshold) measured on a 128 px proxy, scaled back.
func _bbox(cell: Image, threshold: float = 0.06) -> Rect2i:
	var proxy: Image = cell.duplicate() as Image
	proxy.resize(128, 128, Image.INTERPOLATE_BILINEAR)
	var minx: int = 128
	var miny: int = 128
	var maxx: int = -1
	var maxy: int = -1
	for y: int in 128:
		for x: int in 128:
			if proxy.get_pixel(x, y).a > threshold:
				minx = mini(minx, x)
				miny = mini(miny, y)
				maxx = maxi(maxx, x)
				maxy = maxi(maxy, y)
	if maxx < 0:
		return Rect2i(0, 0, cell.get_width(), cell.get_height())
	var sx: float = float(cell.get_width()) / 128.0
	var sy: float = float(cell.get_height()) / 128.0
	var r := Rect2i(int(minx * sx), int(miny * sy), int((maxx - minx + 1) * sx), int((maxy - miny + 1) * sy))
	return r.grow(int(4 * sx)).intersection(Rect2i(0, 0, cell.get_width(), cell.get_height()))


## Coverage, mean colour of opaque pixels, alpha centroid (0..1) and the long axis on a proxy.
func _stats(cell: Image) -> Dictionary:
	var proxy: Image = cell.duplicate() as Image
	proxy.resize(64, 64, Image.INTERPOLATE_BILINEAR)
	var n: int = 0
	var rgb := Vector3.ZERO
	var m := 0.0
	var cx := 0.0
	var cy := 0.0
	var xx := 0.0
	var yy := 0.0
	for y: int in 64:
		for x: int in 64:
			var c: Color = proxy.get_pixel(x, y)
			if c.a > 0.25:
				n += 1
				rgb += Vector3(c.r, c.g, c.b)
			m += c.a
			cx += c.a * x
			cy += c.a * y
			xx += c.a * x * x
			yy += c.a * y * y
	if m <= 0.0:
		return {"coverage": 0.0}
	cx /= m
	cy /= m
	var vx: float = xx / m - cx * cx
	var vy: float = yy / m - cy * cy
	var mean: Vector3 = rgb / maxf(float(n), 1.0)
	return {
		"coverage": snappedf(float(n) / 4096.0, 0.001),
		"rgb": [snappedf(mean.x, 0.01), snappedf(mean.y, 0.01), snappedf(mean.z, 0.01)],
		"centroid": [snappedf(cx / 64.0, 0.01), snappedf(cy / 64.0, 0.01)],
		"long_axis": "x" if vx >= vy else "y",
		"edge_alpha": snappedf(_edge_alpha(proxy), 0.01),
	}


func _edge_alpha(img: Image) -> float:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var best: float = 0.0
	for i: int in w:
		best = maxf(best, maxf(img.get_pixel(i, 0).a, img.get_pixel(i, h - 1).a))
	for j: int in h:
		best = maxf(best, maxf(img.get_pixel(0, j).a, img.get_pixel(w - 1, j).a))
	return best


## Softens the last `px` pixels of every edge so a cell never bleeds a hard line.
func _edge_fade(cell: Image, px: int) -> void:
	var w: int = cell.get_width()
	var h: int = cell.get_height()
	for y: int in h:
		for x: int in w:
			var d: int = mini(mini(x, w - 1 - x), mini(y, h - 1 - y))
			if d >= px:
				continue
			var c: Color = cell.get_pixel(x, y)
			c.a *= float(d) / float(px)
			cell.set_pixel(x, y, c)


## Fits `src` into a size x size transparent cell. mode: centre (aspect kept, centred), root_left
## (left-aligned, vertically centred: the muzzle root sits on the cell's left edge).
func _fit(src: Image, size: int, mode: StringName) -> Image:
	var out := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	var margin: int = int(size * 0.04)
	var room: int = size - margin * 2
	var k: float = minf(float(room) / float(src.get_width()), float(room) / float(src.get_height()))
	var w: int = maxi(1, int(src.get_width() * k))
	var h: int = maxi(1, int(src.get_height() * k))
	var scaled: Image = src.duplicate() as Image
	scaled.resize(w, h, Image.INTERPOLATE_LANCZOS)
	var ox: int = margin if mode == &"root_left" else (size - w) / 2
	var oy: int = (size - h) / 2
	out.blit_rect(scaled, Rect2i(0, 0, w, h), Vector2i(ox, oy))
	return out


func _grid(src_file: String, dst_file: String, cell: int, mode: StringName) -> void:
	var img: Image = _load(src_file)
	if img == null:
		return
	var atlas := Image.create_empty(cell * 2, cell * 2, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(0, 0, 0, 0))
	for i: int in 4:
		var q: Image = _quadrant(img, i)
		var st: Dictionary = _stats(q)
		var out: Image
		if mode == &"keep":
			out = q.duplicate() as Image
			out.resize(cell, cell, Image.INTERPOLATE_LANCZOS)
		else:
			var bb: Rect2i = _bbox(q)
			_check(bb.size.x > 8 and bb.size.y > 8, "%s cell %d has content" % [src_file, i])
			out = _fit(q.get_region(bb), cell, mode)
		_edge_fade(out, maxi(2, cell / 32))
		atlas.blit_rect(out, Rect2i(0, 0, cell, cell), Vector2i((i % 2) * cell, (i / 2) * cell))
		_check(float(st.get("coverage", 0.0)) > 0.005, "%s cell %d coverage" % [src_file, i])
		print("CELL %s[%d] src=%s out=%s" % [src_file, i, JSON.stringify(st), JSON.stringify(_stats(out))])
	var err: Error = atlas.save_png(ProjectSettings.globalize_path(DST + dst_file))
	_check(err == OK, "save " + dst_file)


## Surface residue atlas, 4 x 2 cells of 256 px (same layout as effects/gore blood_splats.png so
## GoreDecals keeps its cell numbers): 0-3 round stains, 4-5 directional sprays (long axis along
## +U), 6 drip (runs along +U), 7 pool.
func _decal_atlas() -> void:
	var stains: Image = _load("blood_decals_round_src.png")
	var sprays: Image = _load("blood_splash_src.png")
	var drops: Image = _load("blood_drops_src.png")
	if stains == null or sprays == null or drops == null:
		return
	var size: int = 256
	var atlas := Image.create_empty(size * 4, size * 2, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(0, 0, 0, 0))
	var cells: Array[Image] = []
	for q: int in 4:
		var s: Image = _quadrant(stains, q)
		cells.append(s.get_region(_bbox(s)))
	for q: int in [0, 2]:
		var s: Image = _quadrant(sprays, q)
		var c: Image = s.get_region(_bbox(s))
		if String(_stats(c).get("long_axis", "x")) == "y":
			c.rotate_90(CLOCKWISE)
		cells.append(c)
	# Drip: the elongated drop, long axis along +U.
	var d: Image = _quadrant(drops, 1)
	var dc: Image = d.get_region(_bbox(d))
	if String(_stats(dc).get("long_axis", "x")) == "y":
		dc.rotate_90(CLOCKWISE)
	cells.append(dc)
	var pool: Image = _quadrant(stains, 3)
	cells.append(pool.get_region(_bbox(pool)))
	for i: int in cells.size():
		var out: Image = _fit(cells[i], size, &"centre")
		_edge_fade(out, 6)
		atlas.blit_rect(out, Rect2i(0, 0, size, size), Vector2i((i % 4) * size, (i / 4) * size))
		print("DECAL[%d] %s" % [i, JSON.stringify(_stats(out))])
	var err: Error = atlas.save_png(ProjectSettings.globalize_path(DST + "blood_decals.png"))
	_check(err == OK, "save blood_decals.png")


## Hazard chevron tile (white stencil on transparency), 256 px; alpha also follows luminance so a
## grey fringe never reads as a solid band.
func _chevron() -> void:
	var img: Image = _load("hazard_chevron_src.png")
	if img == null:
		return
	print("CHEVRON src %s" % JSON.stringify(_stats(img)))
	img.resize(256, 256, Image.INTERPOLATE_LANCZOS)
	for y: int in 256:
		for x: int in 256:
			var c: Color = img.get_pixel(x, y)
			var lum: float = (c.r + c.g + c.b) / 3.0
			img.set_pixel(x, y, Color(1, 1, 1, c.a * smoothstep(0.35, 0.8, lum)))
	print("CHEVRON out %s" % JSON.stringify(_stats(img)))
	var err: Error = img.save_png(ProjectSettings.globalize_path(DST + "hazard_chevron.png"))
	_check(err == OK, "save hazard_chevron.png")
