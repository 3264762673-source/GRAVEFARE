extends SceneTree
## Generate a level scene from its character map.
##   engine-cli check run --project <game> --script <game>/game/level/build_level_cli.gd --headless -- c1_m1
## Reads game/levels/<id>.txt and game/levels/c<chapter>_modules.tres, rewrites only the `Generated`
## subtree of game/levels/<ID>.tscn (created with lighting defaults when missing) and saves it.
## Note: a --script entry is compiled before autoload names exist, so game scripts that use
## autoloads (doors, secrets) are loaded at run time with load(), never referenced by class name here.

const LEVELS := {
	"c1_m1": {"scene": "res://game/levels/C1M1.tscn", "map": "res://game/levels/c1_m1.txt", "theme": "res://game/data/chapters/c1.tres", "chapter": 1, "name": "信息茧房", "par": 240.0, "next": "res://game/levels/C2M1.tscn"},
	"c2_m1": {"scene": "res://game/levels/C2M1.tscn", "map": "res://game/levels/c2_m1.txt", "theme": "res://game/data/chapters/c2.tres", "chapter": 2, "name": "终端坟场", "par": 300.0, "next": "res://game/levels/C3M1.tscn"},
	"c3_m1": {"scene": "res://game/levels/C3M1.tscn", "map": "res://game/levels/c3_m1.txt", "theme": "res://game/data/chapters/c3.tres", "chapter": 3, "name": "童话书堡", "par": 360.0, "next": "res://game/levels/C4M1.tscn"},
	# C4 needs the courtyard/tower/door pass in docs/execution/C4-LEVEL/postprocess_c4.gd after this build.
	"c4_m1": {"scene": "res://game/levels/C4M1.tscn", "map": "res://game/levels/c4_m1.txt", "theme": "res://game/data/chapters/c4.tres", "chapter": 4, "name": "废土朋克", "par": 360.0, "next": ""},
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var keys: Array = args if not args.is_empty() else ["c1_m1"]
	if keys == ["all"]:
		keys = LEVELS.keys()
	var all_ok := true
	var data := {}
	for level_key in keys:
		if not LEVELS.has(level_key):
			_finish(false, {"reason": "unknown level %s" % level_key})
			return
		var result: Dictionary = _build_one(String(level_key), LEVELS[level_key])
		data[level_key] = result
		all_ok = all_ok and bool(result.get("ok", false))
	_finish(all_ok, data)


func _build_one(level_key: String, spec: Dictionary) -> Dictionary:
	var builder: Object = load("res://game/level/level_builder.gd").new()
	if not builder.parse(FileAccess.get_file_as_string(spec.map)):
		return {"ok": false, "reason": "map is empty: %s" % spec.map}
	var theme: Resource = load(spec.theme)
	var level: GameLevel
	if ResourceLoader.exists(spec.scene):
		level = (load(spec.scene) as PackedScene).instantiate() as GameLevel
	else:
		level = _new_level(level_key, spec)
	level.set(&"chapter_theme", theme)
	level.set(&"next_level_path", String(spec.next))
	level.par_time = float(spec.par)
	level.display_name = String(spec.name)
	_apply_environment(level, theme)
	root.add_child(level)
	builder.build(level, theme.get("modules") as ModuleSet)
	_apply_lamps(level, theme)
	var packed := PackedScene.new()
	var err := packed.pack(level)
	root.remove_child(level)
	level.free()
	if err != OK:
		return {"ok": false, "reason": "pack failed %d" % err}
	err = ResourceSaver.save(packed, spec.scene)
	var report: Dictionary = builder.get("report")
	var data: Dictionary = report.duplicate()
	data["size"] = [builder.get("width"), builder.get("height")]
	data["scene"] = spec.scene
	data["ok"] = err == OK and int(data.get("nav_polygons", 0)) > 0
	return data


## A new level root with a WorldEnvironment; colours come from the chapter theme.
func _new_level(level_key: String, spec: Dictionary) -> GameLevel:
	var level := GameLevel.new()
	level.name = level_key.to_upper().replace("_", "")
	level.level_id = StringName(level_key)
	level.chapter = int(spec.chapter)
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = Environment.new()
	level.add_child(world_env)
	world_env.owner = level
	return level


## Chapter environment preset. Only written when the level is (re)generated, so a creator's later
## edits to the WorldEnvironment in the editor survive until they regenerate on purpose.
func _apply_environment(level: Node, theme: Resource) -> void:
	var world_env := level.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_env == null or world_env.environment == null:
		return
	var env := world_env.environment
	env.background_mode = Environment.BG_COLOR
	env.background_color = theme.get("background_color")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = theme.get("ambient_color")
	env.ambient_light_energy = float(theme.get("ambient_energy"))
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = float(theme.get("glow_intensity"))
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = float(theme.get("glow_hdr_threshold"))
	env.fog_enabled = false


## Chapter lamp preset on the generated ceiling lights. The module's own Glow light lives inside an
## instanced scene (changes to it are not saved by pack()), so each lamp gets an owned
## "ChapterGlow" OmniLight3D with the chapter values and the module light is switched off via an
## editable-instance override, both of which survive saving.
func _apply_lamps(level: Node, theme: Resource) -> void:
	var lights := level.get_node_or_null("Generated/Lights")
	if lights == null:
		return
	for lamp in lights.get_children():
		var glow := lamp.get_node_or_null("Glow") as OmniLight3D
		var light := OmniLight3D.new()
		light.name = "ChapterGlow"
		light.position = glow.position if glow != null else Vector3(0, -0.45, 0)
		light.light_color = theme.get("lamp_color")
		light.light_energy = float(theme.get("lamp_energy"))
		light.omni_range = float(theme.get("lamp_range"))
		light.omni_attenuation = 1.0
		lamp.add_child(light)
		light.owner = level
		if glow != null:
			level.set_editable_instance(lamp, true)
			glow.visible = false


func _finish(ok: bool, data: Dictionary) -> void:
	var out := OS.get_environment("CHECK_OUT")
	var file := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"ok": ok, "data": data}))
	file.close()
	quit()
