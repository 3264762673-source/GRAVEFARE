extends SceneTree
## Offline only. Rebuild with Godot --headless --script after changing a
## source texture. Matching tile addresses are in mobile_finish.gdshader.in.
## Each tile has sixteen wrapped border pixels, aligned to ETC2 blocks.

const ROOT := "res://assets/"
const HALL := ROOT + "v2_hall/textures/v2_"
const OUT := ROOT + "client/greyline/mobile/WorksAtlas.png"
const SIZE := 512
const BORDER := 16
const INNER := SIZE - 2 * BORDER
const BRICK := ROOT + "v2_reliquary/library/brick/"
const CONCRETE := ROOT + "v2_bastion/library/concrete/"
const STRIPE := ROOT + "models/ENV-C4-DOORFRAME/ENV-C4-DOORFRAME_c4_hazard_albedo.png"


func _load_map(path: String) -> Image:
	var image := Image.load_from_file(ProjectSettings.globalize_path(path))
	assert(image != null and not image.is_empty(), path)
	image.resize(INNER, INNER, Image.INTERPOLATE_LANCZOS)
	return image


func _initialize() -> void:
	var output := Image.create(SIZE * 4, SIZE * 4, false, Image.FORMAT_RGB8)
	var scale_map: Image = load(ROOT + "client/greyline/breakage/Scale.res").get_image()
	if scale_map.is_compressed():
		if scale_map.decompress() != OK:
			quit(1)
			return
	scale_map.resize(INNER, INNER, Image.INTERPOLATE_LANCZOS)
	var damp := _load_map(HALL + "wet_mask.png")
	var sets := [HALL + "iron_", HALL + "flagstone_", HALL + "ashlar_", BRICK,
			HALL + "flagstone_", CONCRETE, HALL + "iron_"]
	for slot in sets.size():
		var prefix: String = sets[slot]
		var jpg := prefix.ends_with("/")
		var colour := _load_map(STRIPE if slot == 4 else prefix + ("color.jpg" if jpg else "albedo.png"))
		var relief := _load_map(prefix + ("normal.jpg" if jpg else "normal.png"))
		var grain := _load_map(prefix + ("roughness.jpg" if jpg else "roughness.png"))
		var origin := Vector2i(slot % 4, slot / 4) * SIZE
		for y in SIZE:
			var v := posmod(y - BORDER, INNER)
			for x in SIZE:
				var u := posmod(x - BORDER, INNER)
				var sample := colour.get_pixel(u, v)
				var normal := relief.get_pixel(u, v)
				var rough := grain.get_pixel(u, v).r
				var scale := scale_map.get_pixel(u, v)
				var chips := scale_map.get_pixel(u * 3 % INNER, v * 3 % INNER)
				var streak := scale_map.get_pixel(u * 5 % INNER, v).g
				var wet := smoothstep(0.43, 0.68, damp.get_pixel(u, v).r + 0.11 * scale.g)
				var loss := smoothstep(0.43, 0.72, 0.48 * scale.r + 0.28 * chips.r + 0.24 * streak + 0.34 * scale.b)
				var crack := smoothstep(0.15, 0.76, scale.b)
				var rust := Color(0.48, 0.203, 0.078) * (0.63 + 0.71 * chips.a)
				match slot:
					0, 6:
						var plate := Color(0.47, 0.48, 0.50) + sample * 1.12
						if slot == 6:
							var edge := mini(mini(u, v), mini(INNER - 1 - u, INNER - 1 - v))
							plate *= 0.48 if edge <= 1 else (1.24 if edge <= 4 else 1.0)
						sample = plate.lerp(rust, loss * 0.89)
						rough = 0.30 + 0.26 * rough + 0.33 * loss
					1, 4, 5:
						var silt := Color(0.28, 0.165, 0.084) * (0.51 + 0.78 * chips.a)
						sample = sample.lerp(silt, loss * (0.92 if slot == 4 else 0.48))
						sample *= (0.87 + 0.27 * scale.a) * (1.0 - 0.31 * wet)
						rough = lerpf(0.61 + 0.28 * rough, 0.16, wet)
					2, 3:
						var lime := Color(0.58, 0.52, 0.406) * (0.55 + 0.69 * chips.a)
						sample = sample.lerp(lime, loss * 0.43)
						sample *= (0.79 + 0.34 * scale.a) * (1.0 - 0.34 * streak)
						rough = 0.45 + 0.47 * rough

				sample *= 1.0 - 0.58 * crack
				var at := origin + Vector2i(x, y)
				output.set_pixelv(at, sample)
				output.set_pixel(at.x, at.y + SIZE * 2, Color(normal.r, normal.g, rough))
	_bake_weather(output, scale_map, damp)
	if output.save_png(OUT) != OK:
		quit(1)
		return
	print("MOBILE_ATLAS ", output.get_size())
	quit()


## Reserve the last two cells for decoupled 16 m weather masks. The
## masonry bond can repeat at 1.5 m without repeating the damage with it.
func _bake_weather(output: Image, scale_map: Image, damp: Image) -> void:
	for y in SIZE:
		var v := posmod(y - BORDER, INNER)
		for x in SIZE:
			var u := posmod(x - BORDER, INNER)
			var cut := scale_map.get_pixel(u * 3 % INNER, v * 3 % INNER)
			var patch := scale_map.get_pixel((u + 163) % INNER, (v + 163) % INNER)
			var flake := scale_map.get_pixel(u * 14 % INNER, v * 14 % INNER)
			var streak := damp.get_pixel(u * 8 % INNER, v).r
			var rust := smoothstep(.29, .71, .44 * cut.r + .46 * patch.r + .10 * cut.a)
			var weep := smoothstep(.34, .76, .68 * cut.g + .32 * patch.g)
			var fracture := cut.b * smoothstep(.21, .57, patch.r)
			var chip := smoothstep(.39, .54, .42 * rust + .21 * cut.a + .21 * flake.r + .16 * flake.a + .31 * fracture)
			var flow := smoothstep(.47, .76, streak + .19 * (weep - .35) + .13 * (flake.g - .5))
			var crust := smoothstep(.58, .86, rust + .17 * (cut.a - .5))
			var loss := smoothstep(.47, .69, .56 * rust + .26 * weep + .18 * cut.a + .25 * fracture)
			output.set_pixel(3 * SIZE + x, SIZE + y, Color(chip, flow, crust))
			output.set_pixel(3 * SIZE + x, 3 * SIZE + y, Color(loss, cut.a, fracture))
