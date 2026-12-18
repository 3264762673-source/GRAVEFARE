extends SceneTree
## Build the pressure-release flipbook offline with "-- bake_cinder".
## Sixteen independently advected cells. R = luminous interior, G = rolling
## front, B = backlit rim, A = density. No packed snapshots or imported art.

const OUTPUT := "res://effects/grey_blast/cinder/Boil.res"
const SIDE := 48
const SHEET := 4
const COUNT := SHEET * SHEET
const EXTENT := SIDE * SHEET

var _noise := FastNoiseLite.new()
var _checks: int
var _errors: int


func _initialize() -> void:
	_noise.seed = 1042017
	_noise.frequency = 1.0
	_noise.fractal_octaves = 3
	_noise.fractal_gain = 0.51
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	var expected := Image.create(EXTENT, EXTENT, false, Image.FORMAT_RGBA8)
	for frame: int in COUNT:
		_bake(expected, frame)
	if OS.get_cmdline_user_args().has("bake_cinder"):
		var book: ImageTexture = ImageTexture.create_from_image(expected)
		var error: Error = ResourceSaver.save(book, OUTPUT, ResourceSaver.FLAG_COMPRESS)
		_check(error == OK, "compressed texture saved")
	var texture: Texture2D = ResourceLoader.load(OUTPUT, "", ResourceLoader.CACHE_MODE_IGNORE)
	_check(texture != null, "flipbook present")
	if texture != null:
		var data: Image = texture.get_image()
		_check(data != null and data.get_size() == Vector2i(EXTENT, EXTENT), "atlas size")
		if data != null and data.get_size() == expected.get_size():
			_check(not data.has_mipmaps(), "no filtered neighbour frames")
			_inspect(expected, data)
	print("CINDER_ATLAS_RESULT checks=%d failures=%d" % [_checks, _errors])
	quit(int(_errors > 0))


func _check(value: bool, what: String) -> void:
	_checks += 1
	if not value:
		push_error(what)
		_errors += 1


func _origin(index: int) -> Vector2i:
	return Vector2i(index % SHEET, floori(float(index) / SHEET)) * SIDE


func _bake(out: Image, index: int) -> void:
	var lower: Vector2i = _origin(index)
	var life: float = float(index) / (COUNT - 1)
	var turn: float = life * 2.62
	# The crown opens away from a pocket of darker air at the centre.
	# Split the main billow into a fan of smaller lobes as it rises.
	var lobes: Array[Vector3] = []
	for i: int in 9:
		var a: float = TAU * float(i) / 9.0
		var twist: float = turn * (0.2 + 0.17 * cos(3.0 * a))
		var span: float = 0.29 + 0.17 * life + 0.092 * sin(5.0 * a + turn)
		var p: Vector2 = Vector2.from_angle(a + twist) * span
		var width: float = 0.34 + 0.065 * cos(a * 3.0 - turn) - 0.089 * life
		lobes.append(Vector3(p.x, p.y, width))
	for y: int in range(2, SIDE - 2):
		for x: int in range(2, SIDE - 2):
			var uv := (Vector2(x, y) + Vector2(0.5, 0.5)) * (2.0 / SIDE) - Vector2.ONE
			var r2: float = uv.length_squared()
			if r2 >= 0.84:
				continue
			var grain: float = _noise.get_noise_3d(uv.x * 4.55, uv.y * 4.55 - life, life * 1.7)
			var q: Vector2 = uv.rotated((1.0 - r2) * (turn * 0.42 + grain * 0.49))
			q.y += grain * 0.097 - life * 0.052
			var field: float = 0.0
			for bulb: Vector3 in lobes:
				var d: float = q.distance_squared_to(Vector2(bulb.x, bulb.y)) / (bulb.z * bulb.z)
				field += maxf(0.0, 1.0 - d * 0.46) ** 2
			var slit: float = absf(q.x - 0.09 * sin(5.2 * q.y + turn)) + grain * 0.08
			var crack: float = smoothstep(0.03, 0.16 + life * 0.08, slit)
			field *= 0.27 + 0.73 * crack
			field += grain * 0.31
			var edge: float = 1.0 - smoothstep(0.51, 0.82, r2)
			var opacity: float = smoothstep(0.032, 0.91, field) * edge
			if opacity <= 0.003:
				continue
			var rim: float = 1.0 - smoothstep(0.0, 0.42, absf(field - 0.56))
			var core: float = smoothstep(0.18, 1.39, field)
			var face: float = clampf(0.46 + 0.51 * grain + uv.y * 0.37, 0.0, 1.0)
			out.set_pixelv(lower + Vector2i(x, y), Color(core, face, rim, opacity))


func _inspect(expected: Image, data: Image) -> void:
	var worst: float = 0.0
	var changes: Array[float] = []
	var area: Array[float] = []
	for i: int in COUNT:
		var origin: Vector2i = _origin(i)
		var previous: Vector2i = _origin(maxi(0, i - 1))
		var mass: float = 0.0
		var border: float = 0.0
		var difference: float = 0.0
		for y: int in SIDE:
			for x: int in SIDE:
				var tile := Vector2i(x, y)
				var pixel: float = data.get_pixelv(origin + tile).a
				mass += pixel
				if x < 2 or y < 2 or x >= SIDE - 2 or y >= SIDE - 2:
					border = maxf(pixel, border)
				worst = maxf(worst, absf(pixel - expected.get_pixelv(origin + tile).a))
				difference += absf(pixel - data.get_pixelv(previous + tile).a)
		area.append(mass / (SIDE * SIDE))
		if i > 0:
			changes.append(difference / (SIDE * SIDE))
		_check(border == 0.0, "two-pixel clear gutter " + str(i))
	_check(worst < 0.012, "repeatable frame density")
	_check(area.min() > 0.045 and area.max() < 0.50, "bounded cloud coverage")
	_check(changes.min() > 0.012 and changes.max() < 0.16, "moving profiles, no full-frame pops")
	print("CINDER_ATLAS area=", area, " variation=", changes)
