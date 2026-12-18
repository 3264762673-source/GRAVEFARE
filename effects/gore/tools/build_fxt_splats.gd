extends SceneTree
## FXT-01: redraws only effects/gore/textures/blood_splats.png in the flat "cartoon" style
## (Hole Punch Cocktail reference): big flat red blots, a dark outline pixel ring and a pale
## highlight on the upper-left rim. Same 4 x 2 layout of 32 px cells as FX-01, so the decal
## system and its budget are unchanged:
##   0-3 round blots, 4 directional spray toward +U, 5 droplet cone toward +U,
##   6 wall drip toward +U, 7 pool.
## Does not touch meshes, presets or palettes (FX-01's build_gore_assets.gd still owns those).
##   engine-cli check run --project <game> --script <game>/effects/gore/tools/build_fxt_splats.gd --label FXT-01 --headless

const CELL := 32
const SEED := 1106014
const OUT := "res://effects/gore/textures/blood_splats.png"

# sRGB. Flat fill, darker shade, outline, highlight.
const FILL := Color8(0xB4, 0x0C, 0x16)
const SHADE := Color8(0x7A, 0x06, 0x0E)
const OUTLINE := Color8(0x2A, 0x02, 0x05)
const HIGHLIGHT := Color8(0xF2, 0x6A, 0x6E)

var _rng := RandomNumberGenerator.new()


class Field:
	var w: int
	var h: int
	var v: PackedFloat32Array

	func _init(width: int, height: int) -> void:
		w = width
		h = height
		v.resize(width * height)

	func ball(cx: float, cy: float, r: float) -> void:
		var reach: int = int(ceil(r * 3.0))
		for y: int in range(maxi(0, int(cy) - reach), mini(h, int(cy) + reach + 1)):
			for x: int in range(maxi(0, int(cx) - reach), mini(w, int(cx) + reach + 1)):
				var dx: float = float(x) + 0.5 - cx
				var dy: float = float(y) + 0.5 - cy
				var d2: float = dx * dx + dy * dy
				# Compact falloff (zero beyond 2r) so many lobes do not merge into a square.
				var k: float = maxf(0.0, 1.0 - d2 / (4.0 * r * r))
				v[y * w + x] += 4.0 * k * k * k

	func inside(x: int, y: int) -> bool:
		if x < 1 or y < 1 or x >= w - 1 or y >= h - 1:
			return false
		return v[y * w + x] >= 2.6


func _initialize() -> void:
	_rng.seed = SEED
	var img := Image.create(CELL * 4, CELL * 2, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for cell: int in 8:
		var f := Field.new(CELL, CELL)
		var c: float = CELL * 0.5
		match cell:
			0: # big round blot with lobes
				f.ball(c, c, 8.5)
				for i: int in 5:
					var a: float = _rng.randf() * TAU
					f.ball(c + cos(a) * 6.5, c + sin(a) * 6.5, _rng.randf_range(4.0, 5.5))
				for i: int in 5:
					var a: float = _rng.randf() * TAU
					f.ball(c + cos(a) * 12.5, c + sin(a) * 12.5, _rng.randf_range(1.4, 2.4))
			1: # star blot with thick arms
				f.ball(c, c, 7.0)
				for i: int in 6:
					var a: float = float(i) / 6.0 * TAU + _rng.randf_range(-0.3, 0.3)
					var length: float = _rng.randf_range(10.0, 13.5)
					for s: int in 4:
						var t: float = float(s + 1) / 4.0
						f.ball(c + cos(a) * length * t, c + sin(a) * length * t, lerpf(3.6, 1.8, t))
			2: # two big merged blobs + a few chunks
				f.ball(c - 4.0, c + 1.0, 7.0)
				f.ball(c + 5.0, c - 2.0, 6.0)
				for i: int in 4:
					var a: float = _rng.randf() * TAU
					f.ball(c + cos(a) * 12.0, c + sin(a) * 12.0, _rng.randf_range(1.8, 2.8))
			3: # splash: flat disc with a ring of big drops
				f.ball(c, c, 8.0)
				for i: int in 9:
					var a: float = float(i) / 9.0 * TAU + _rng.randf_range(-0.2, 0.2)
					f.ball(c + cos(a) * 12.0, c + sin(a) * 12.0, _rng.randf_range(1.6, 2.6))
			4: # directional spray toward +U: wide fan of flat blots
				f.ball(7.0, c, 6.5)
				for s: int in 5:
					var t: float = float(s + 1) / 5.0
					f.ball(7.0 + t * 17.0, c + _rng.randf_range(-2.0, 2.0), lerpf(5.0, 2.4, t))
				for i: int in 7:
					var a: float = _rng.randf_range(-0.6, 0.6)
					var d: float = _rng.randf_range(10.0, 23.0)
					f.ball(7.0 + cos(a) * d, c + sin(a) * d, _rng.randf_range(1.6, 2.8))
			5: # cone of large droplets toward +U
				f.ball(6.0, c, 5.0)
				for i: int in 12:
					var a: float = _rng.randf_range(-0.55, 0.55)
					var d: float = _rng.randf_range(5.0, 24.0)
					f.ball(6.0 + cos(a) * d, c + sin(a) * d, _rng.randf_range(1.8, 3.2) * (1.0 - d / 40.0))
			6: # wall drip: big blot with thick runs toward +U
				f.ball(8.0, c, 7.5)
				for i: int in 3:
					var y0: float = c + _rng.randf_range(-6.0, 6.0)
					var length: float = _rng.randf_range(10.0, 18.0)
					var steps: int = int(length / 1.8)
					for s: int in steps:
						f.ball(10.0 + float(s) * 1.8, y0, 1.7)
					f.ball(10.0 + length, y0, 2.6)
			7: # pool: wide flat lobed puddle
				f.ball(c, c, 10.0)
				for i: int in 7:
					var a: float = _rng.randf() * TAU
					f.ball(c + cos(a) * 7.0, c + sin(a) * 7.0, _rng.randf_range(5.0, 7.0))
		_paint(img, (cell % 4) * CELL, (cell / 4) * CELL, f, cell == 7)
	var err: int = img.save_png(ProjectSettings.globalize_path(OUT))
	var out: String = OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var fa := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		fa.store_string(JSON.stringify({"ok": err == OK, "data": {"written": OUT, "err": err}}))
	print("FXT01_SPLATS_RESULT err=%d" % err)
	quit()


## Flat fill with a 1 px dark outline, a pale highlight where the up-left neighbour is outside,
## and a darker shade where the down-right neighbour is outside (paper-cut look).
func _paint(img: Image, ox: int, oy: int, f: Field, pool: bool) -> void:
	for y: int in f.h:
		for x: int in f.w:
			if not f.inside(x, y):
				continue
			var edge: bool = not (f.inside(x - 1, y) and f.inside(x + 1, y) and f.inside(x, y - 1) and f.inside(x, y + 1))
			var col: Color = FILL
			if edge:
				col = OUTLINE
			elif not f.inside(x - 2, y) or not f.inside(x, y - 2):
				col = HIGHLIGHT
			elif not f.inside(x + 2, y) or not f.inside(x, y + 2):
				col = SHADE
			elif pool and _rng.randf() < 0.02:
				col = HIGHLIGHT
			img.set_pixel(ox + x, oy + y, col)
