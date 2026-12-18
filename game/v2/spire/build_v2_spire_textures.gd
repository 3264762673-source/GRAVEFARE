extends SceneTree
## M5 hive textures, generated locally (no external sources; docs/execution/D40-M5.md): seamless
## 512 px images from Godot noise, saved under assets/v2_spire/textures/.
##   v2s_flesh_albedo / _normal / _emission  purple-red hive flesh with dark veins and glowing pustules
##   v2s_creep_floor_albedo                  the hall flagstone with hive creep patches
##   v2s_creep_wall_albedo                   the hall ashlar with hive creep patches
## Run once, then import:
##   engine-cli check run --project <game> --script <game>/game/v2/spire/build_v2_spire_textures.gd

const OUT := "res://assets/v2_spire/textures/"
const SIZE := 512
const FLAGSTONE := "res://assets/v2_hall/textures/v2_flagstone_albedo.png"
const ASHLAR := "res://assets/v2_hall/textures/v2_ashlar_albedo.png"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var cells := FastNoiseLite.new()
	cells.seed = 51
	cells.noise_type = FastNoiseLite.TYPE_CELLULAR
	cells.frequency = 0.018
	cells.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	var centers := FastNoiseLite.new()
	centers.seed = 51
	centers.noise_type = FastNoiseLite.TYPE_CELLULAR
	centers.frequency = 0.018
	centers.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	var cell_value := FastNoiseLite.new()
	cell_value.seed = 51
	cell_value.noise_type = FastNoiseLite.TYPE_CELLULAR
	cell_value.frequency = 0.018
	cell_value.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	var fbm := FastNoiseLite.new()
	fbm.seed = 9
	fbm.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fbm.fractal_type = FastNoiseLite.FRACTAL_FBM
	fbm.fractal_octaves = 5
	fbm.frequency = 0.006
	var creep := FastNoiseLite.new()
	creep.seed = 23
	creep.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	creep.fractal_type = FastNoiseLite.FRACTAL_FBM
	creep.fractal_octaves = 4
	creep.frequency = 0.004
	var ci := cells.get_seamless_image(SIZE, SIZE, false, false, 0.1, true)
	var di := centers.get_seamless_image(SIZE, SIZE, false, false, 0.1, true)
	var vi := cell_value.get_seamless_image(SIZE, SIZE, false, false, 0.1, true)
	var fi := fbm.get_seamless_image(SIZE, SIZE, false, false, 0.1, true)
	var ki := creep.get_seamless_image(SIZE, SIZE, false, false, 0.1, true)
	var albedo := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	var height := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	var emission := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	var dark := Color(0.22, 0.035, 0.07)
	var pale := Color(0.58, 0.24, 0.36)
	var vein := Color(0.09, 0.015, 0.06)
	var glow := Color(0.95, 0.45, 1.0)
	for y in SIZE:
		for x in SIZE:
			var c := ci.get_pixel(x, y).r
			var d := di.get_pixel(x, y).r
			var v := vi.get_pixel(x, y).r
			var f := fi.get_pixel(x, y).r
			var base := dark.lerp(pale, smoothstep(0.2, 0.85, f * 0.7 + (1.0 - d) * 0.45))
			var vein_k := 1.0 - smoothstep(0.02, 0.14, c)
			var col := base.lerp(vein, vein_k * 0.85)
			var spot := (1.0 - smoothstep(0.05, 0.16, d)) * (1.0 if v > 0.72 else 0.0)
			col = col.lerp(glow * 0.8, spot * 0.7)
			albedo.set_pixel(x, y, col)
			var h := clampf(
					0.55 * smoothstep(0.0, 0.25, c) + 0.3 * (1.0 - d) + 0.15 * f + spot * 0.2,
					0.0,
					1.0
			)
			height.set_pixel(x, y, Color(h, h, h))
			emission.set_pixel(x, y, glow * spot)
	albedo.save_png(OUT + "v2s_flesh_albedo.png")
	emission.save_png(OUT + "v2s_flesh_emission.png")
	height.bump_map_to_normal_map(6.0)
	height.save_png(OUT + "v2s_flesh_normal.png")
	_creep(FLAGSTONE, albedo, ki, OUT + "v2s_creep_floor_albedo.png", 0.52)
	_creep(ASHLAR, albedo, ki, OUT + "v2s_creep_wall_albedo.png", 0.58)
	var out := OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var file := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({ "ok": true, "data": { "dir": OUT } }))
		file.close()
	print("V2_SPIRE_TEXTURES_RESULT ok=true")
	quit()


## Stone with hive creep: flesh where the low-frequency mask passes `threshold`, with a dark wet
## rim where the creep meets the stone.
func _creep(
		stone_path: String,
		flesh: Image,
		mask: Image,
		out_path: String,
		threshold: float
) -> void:
	var stone := Image.load_from_file(ProjectSettings.globalize_path(stone_path))
	if stone == null or stone.is_empty():
		push_error("cannot read %s" % stone_path)
		return
	if stone.is_compressed():
		stone.decompress()
	stone.convert(Image.FORMAT_RGB8)
	stone.resize(SIZE, SIZE, Image.INTERPOLATE_CUBIC)
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y in SIZE:
		for x in SIZE:
			var m := mask.get_pixel(x, y).r
			var k := smoothstep(threshold, threshold + 0.08, m)
			var rim := smoothstep(threshold - 0.06, threshold, m) * (1.0 - k)
			var s := stone.get_pixel(x, y).darkened(rim * 0.45)
			img.set_pixel(x, y, s.lerp(flesh.get_pixel(x, y), k))
	img.save_png(out_path)
