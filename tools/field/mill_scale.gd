extends SceneTree
## Bake a seamless *data* texture once, never during play. RGB holds continuous
## spalling, vertical runoff and a branching fracture field. Alpha is fine grit.
## godot --headless --script res://tools/field/mill_scale.gd [-- check]
const FILE := "res://assets/client/greyline/breakage/Scale.res"
const SIDE := 512
var rng := RandomNumberGenerator.new()
var pixels := PackedByteArray()


func _initialize() -> void:
	rng.seed = 713
	pixels.resize(SIDE * SIDE * 4)
	var crust := _field(7, 0.032, 5)
	var coarse := _field(61, 0.009, 4)
	var powder := _field(39, 0.235, 3)
	var seep := _field(104, 0.08, 4)
	for y in SIDE:
		for x in SIDE:
			var i := y * SIDE + x
			var grain := powder[i] - 128.0
			var shape := (crust[i] - 128.0) * 1.08 + (coarse[i] - 128.0) * 0.64
			var u := posmod(x + roundi(shape * 0.022), SIDE)
			var v := int(y / 8.0)
			# Two out-of-phase strips. Keep the top and bottom edges periodic.
			var line := lerpf(seep[v * SIDE + u], seep[(v + 104) * SIDE + u],
					smoothstep(0.2, 0.8, absf(float(y) * 2.0 / SIDE - 1.0)))
			var t := smoothstep(0.31, 0.49, float(y) / SIDE) - smoothstep(0.73, 1.0, float(y) / SIDE)
			var lengthwise := seep[(posmod(y + SIDE / 2, SIDE) >> 3) * SIDE + u]
			line = lerpf(lengthwise, line, t)
			pixels[4 * i] = clampi(roundi(128.0 + shape + 0.56 * grain), 0, 255)
			pixels[4 * i + 1] = clampi(roundi(128.0 + (line - 128.0) * 1.6 + shape * 0.18), 0, 255)
			pixels[4 * i + 3] = clampi(roundi(128.0 + 1.18 * grain + rng.randf_range(-36, 36)), 0, 255)
	for origin: Vector2 in [Vector2(127, 78), Vector2(383, 239), Vector2(160, 364)]:
		var a := rng.randf() * TAU
		for arm in 3:
			_crack(origin, a + arm * 2.094 + rng.randf_range(-0.47, 0.47),
					rng.randf_range(106, 240), rng.randf_range(1.05, 2.15), 2)
	var img := Image.create_from_data(SIDE, SIDE, false, Image.FORMAT_RGBA8, pixels)
	img.generate_mipmaps()
	if "check" not in OS.get_cmdline_user_args():
		var data := PortableCompressedTexture2D.new()
		data.keep_compressed_buffer = true
		data.create_from_image(img, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
		if ResourceSaver.save(data, FILE, ResourceSaver.FLAG_COMPRESS) != OK:
			quit(1)
			return
	var asset := ResourceLoader.load(FILE, "Texture2D", ResourceLoader.CACHE_MODE_IGNORE) as Texture2D
	var ok := asset != null and asset.get_image().get_data() == img.get_data()
	print("MILL_SCALE_RESULT checks=1 failures=", int(not ok))
	quit(int(not ok))


func _field(key: int, frequency: float, octaves: int) -> PackedByteArray:
	var noise := FastNoiseLite.new()
	noise.seed = key
	noise.frequency = frequency
	noise.fractal_octaves = octaves
	return noise.get_seamless_image(SIDE, SIDE, false, false, 0.24).get_data()


func _crack(at: Vector2, heading: float, remaining: float, width: float, depth: int) -> void:
	var reach := remaining
	var a := heading
	var next := rng.randf_range(0.3, 0.68) * reach
	while remaining > 1.0:
		a = lerp_angle(a, heading, 0.28) + rng.randf_range(-0.74, 0.74)
		var step := minf(remaining, rng.randf_range(3.0, 14.0))
		var end := at + Vector2.from_angle(a) * step
		var r := width * remaining / reach * rng.randf_range(0.65, 1.26) + 0.22
		var rect := Rect2(at, Vector2.ZERO).expand(end).grow(r + 3.0)
		for y in range(floori(rect.position.y), ceili(rect.end.y)):
			for x in range(floori(rect.position.x), ceili(rect.end.x)):
				var p := Vector2(x, y)
				var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, at, end))
				var i := 4 * (posmod(y, SIDE) * SIDE + posmod(x, SIDE))
				var splinter := 0.65 + pixels[i + 3] / 334.0
				var groove := 1.0 - smoothstep(r * 0.52, r * 1.09 + 0.66, d * splinter)
				var lip := 1.0 - smoothstep(0.0, r + 2.9, d)
				pixels[i + 2] = maxi(pixels[i + 2], roundi(203.0 * groove + 52.0 * lip))
		remaining -= step
		at = end
		if depth > 0 and remaining < next:
			var side := 1.0 if rng.randf() < 0.5 else -1.0
			_crack(at, a + side * rng.randf_range(0.69, 1.43), reach * 0.4, r * 0.7, depth - 1)
			next -= reach * 0.36
