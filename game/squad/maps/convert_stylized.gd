extends SceneTree
## SQ-MAT one-off converter (safe to re-run): rewrites the saved map material .tres files in place
## (same paths, mesh .res files keep referencing them) with the stylised materials from
## common/stylized_materials.gd. Does not touch terrain meshes, scenes or navigation.
##   engine-cli check run --project <p> --script <p>/game/squad/maps/convert_stylized.gd -- texture
##   engine-cli check import --project <p>
##   engine-cli check run --project <p> --script <p>/game/squad/maps/convert_stylized.gd -- convert
##   engine-cli check run --project <p> --script <p>/game/squad/maps/convert_stylized.gd -- props
## Prints SQ_MAT_CONVERT_RESULT converted=N grounds=G kept=K failures=F.
## `props` writes, for the 8 PROP-SQ-* run props, an emission mask derived from the model's own
## albedo (its cyan energy slots -> white) and a toon_body ShaderMaterial `<ID>_toon.tres` that
## glows through that mask (the GLBs have no emissive channel).

const SM := preload("res://game/squad/maps/common/stylized_materials.gd")
const TAGS := preload("res://game/squad/maps/common/surface_tags.gd")
const PROP_IDS: Array[String] = ["CHEST", "CHEST-LARGE", "COIN", "JUMPPAD", "SHRINE-CHANCE",
		"SHRINE-COMBAT", "SUPPLY", "TELEPORT"]
const TOON_SHADER := "res://effects/squad/toon/toon_body.gdshader"
const PROP_GLOW := Color(0.3, 0.9, 1.0)
const DIRS: Array[String] = [
	"res://game/squad/maps/map01_neon/materials",
	"res://game/squad/maps/map02_dataport/materials",
	"res://game/squad/maps/map03_garden/materials",
	"res://game/squad/maps/map04_junkyard/materials",
	"res://game/squad/maps/arena_core/materials",
]


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var mode: String = args[0] if args.size() > 0 else "convert"
	if mode == "texture":
		SM.make_painted_base()
		print("SQ_MAT_CONVERT_RESULT texture=1 failures=0")
		quit(0)
		return
	if mode == "props":
		_props()
		return
	if mode == "tag":
		_tag_scenes()
		return
	if mode == "prop_materials":
		var n: int = write_prop_materials()
		print("SQ_MAT_CONVERT_RESULT prop_materials=%d failures=%d" % [n, PROP_IDS.size() - n])
		quit(0)
		return
	var converted: int = 0
	var grounds: int = 0
	var kept: int = 0
	var failures: Array[String] = []
	for dir: String in DIRS:
		for f: String in DirAccess.get_files_at(dir):
			if not f.ends_with(".tres"):
				continue
			var path: String = dir.path_join(f)
			var res: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
			var out: Resource = null
			if res is StandardMaterial3D:
				var styl: Material = SM.stylize(res as StandardMaterial3D, path)
				if styl == res:
					kept += 1
					continue
				out = styl
				converted += 1
			elif res is ShaderMaterial and (res as ShaderMaterial).shader != null \
					and (res as ShaderMaterial).shader.resource_path == SM.GROUND_SHADER:
				out = SM.stylize_ground(res as ShaderMaterial, path)
				grounds += 1
			elif res is ShaderMaterial and (res as ShaderMaterial).shader != null \
					and (res as ShaderMaterial).shader.resource_path == SM.SURFACE_SHADER:
				# Already converted: re-apply the current per-map mood only.
				SM.apply_mood(res as ShaderMaterial, path, SM.is_terrain(f.get_basename()))
				out = res
				converted += 1
			else:
				kept += 1
				continue
			out.take_over_path(path)
			var err: Error = ResourceSaver.save(out, path)
			if err != OK:
				failures.append("%s: save error %d" % [path, err])
			else:
				print("converted ", path)
	print("SQ_MAT_CONVERT_RESULT converted=%d grounds=%d kept=%d failures=%d" % [converted, grounds,
			kept, failures.size()])
	for f: String in failures:
		print("FAIL ", f)
	quit(0 if failures.is_empty() else 1)


func _props() -> void:
	var made: int = 0
	for id: String in PROP_IDS:
		var dir: String = "res://assets/models/PROP-SQ-%s" % id
		var albedo_path: String = "%s/PROP-SQ-%s_0.jpg" % [dir, id]
		var src: Image = Image.load_from_file(ProjectSettings.globalize_path(albedo_path))
		if src == null or src.is_empty():
			print("FAIL no albedo ", albedo_path)
			continue
		src.convert(Image.FORMAT_RGB8)
		var mask := Image.create(src.get_width(), src.get_height(), false, Image.FORMAT_RGB8)
		var lit: int = 0
		for y in src.get_height():
			for x in src.get_width():
				var c: Color = src.get_pixel(x, y)
				# Cyan energy slots: hue 170-215 deg, saturated and bright.
				var m: float = smoothstep(0.42, 0.62, c.s) * smoothstep(0.55, 0.8, c.v) \
						* (1.0 if c.h > 0.47 and c.h < 0.6 else 0.0)
				if m > 0.5:
					lit += 1
				mask.set_pixel(x, y, Color(m, m, m))
		var emit_path: String = "%s/PROP-SQ-%s_emit.png" % [dir, id]
		mask.save_png(ProjectSettings.globalize_path(emit_path))
		print("mask ", id, " lit=", float(lit) / float(src.get_width() * src.get_height()))
		made += 1
	print("SQ_MAT_CONVERT_RESULT props_masks=%d failures=%d" % [made, PROP_IDS.size() - made])
	quit(0)


## Second pass after import: toon_body materials that read the imported masks.
static func write_prop_materials() -> int:
	var n: int = 0
	for id: String in PROP_IDS:
		var dir: String = "res://assets/models/PROP-SQ-%s" % id
		var m := ShaderMaterial.new()
		m.resource_name = "PROP-SQ-%s_toon" % id
		m.shader = load(TOON_SHADER) as Shader
		m.set_shader_parameter("albedo_texture", load("%s/PROP-SQ-%s_0.jpg" % [dir, id]))
		m.set_shader_parameter("emission_texture", load("%s/PROP-SQ-%s_emit.png" % [dir, id]))
		m.set_shader_parameter("emission_color", PROP_GLOW)
		# Coins come by the dozen and are tiny: brighter so they still read; others moderate.
		m.set_shader_parameter("emission_energy", 3.0 if id == "COIN" else 1.8)
		m.set_shader_parameter("shadow_tint", Color(0.5, 0.5, 0.78))
		m.set_shader_parameter("shadow_fill", 0.42)
		m.set_shader_parameter("rim_color", Color(1.0, 0.88, 0.66))
		m.set_shader_parameter("rim_amount", 0.6)
		m.set_shader_parameter("spec_amount", 0.25)
		var path: String = "%s/PROP-SQ-%s_toon.tres" % [dir, id]
		if ResourceSaver.save(m, path) == OK:
			n += 1
	return n


## Re-saves every map scene (root, Background, chunks, common props) with surface-gate tags.
func _tag_scenes() -> void:
	var files: Array[String] = []
	for dir: String in ["res://game/squad/maps/map01_neon", "res://game/squad/maps/map02_dataport",
			"res://game/squad/maps/map03_garden", "res://game/squad/maps/map04_junkyard",
			"res://game/squad/maps/arena_core", "res://game/squad/maps/common/props"]:
		for sub: String in [dir, dir + "/chunks"]:
			for f: String in DirAccess.get_files_at(sub):
				if f.ends_with(".tscn"):
					files.append(sub.path_join(f))
	var failures: int = 0
	var total: Dictionary = {"surface": 0, "exempt": 0}
	for path: String in files:
		var packed: PackedScene = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
		var node: Node = packed.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
		var r: Dictionary = TAGS.tag_scene(node)
		total["surface"] = int(total["surface"]) + int(r["surface"])
		total["exempt"] = int(total["exempt"]) + int(r["exempt"])
		for u: String in r["untextured"]:
			print("UNTEXTURED ", path, " ", u)
		var out := PackedScene.new()
		if out.pack(node) != OK or ResourceSaver.save(out, path) != OK:
			failures += 1
			print("FAIL save ", path)
		node.free()
	print("SQ_MAT_CONVERT_RESULT tagged_scenes=%d surface=%d exempt=%d failures=%d" % [files.size(),
			int(total["surface"]), int(total["exempt"]), failures])
	quit(0 if failures == 0 else 1)
