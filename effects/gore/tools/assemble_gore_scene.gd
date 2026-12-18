extends SceneTree
## Builds effects/gore/GoreFX.tscn once from the prototype scenes and tuning resources.
## The saved scene is the editable source of truth; rerun only to rebuild it from scratch
## (pass "-- --force" to overwrite an existing GoreFX.tscn).
##   engine-cli check run --project <game dir> --script <game dir>/effects/gore/tools/assemble_gore_scene.gd --label FX-01 --headless

const ROOT := "res://effects/gore/"
const OUT := ROOT + "GoreFX.tscn"
const EMITTER_SLOTS := 32 ## design budget 24 plus headroom; budget is enforced in GoreFX
const GIB_SLOTS := 96
const ARC_SLOTS := 4
const SPLASH_SPRITES := 4


func _initialize() -> void:
	var out_dir: String = OS.get_environment("CHECK_OUT")
	var force: bool = OS.get_cmdline_user_args().has("--force")
	var data: Dictionary = {}
	var ok: bool = true
	if FileAccess.file_exists(OUT) and not force:
		data["skipped"] = "GoreFX.tscn exists; pass --force to rebuild"
	else:
		ok = _build(data)
	if not out_dir.is_empty():
		var f := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({"ok": ok, "data": data}, "  "))
		f.close()
	quit()


func _own(node: Node, owner_node: Node) -> void:
	node.owner = owner_node


func _build(data: Dictionary) -> bool:
	var root := Node3D.new()
	root.name = "GoreFX"
	root.set_script(load(ROOT + "gore_fx.gd"))
	# Presets and look.
	var presets: Dictionary = {
		"mist_t1": "t1_mist", "drops_t1": "t1_drops", "mist_t2": "t2_mist", "exit_spray_t2": "t2_exit",
		"wound_spurt_t2": "t2_spurt", "kill_spray_t3": "t3_spray", "kill_mist_t3": "t3_mist",
		"burst_mist_t4": "t4_mist", "burst_chunks_t4": "t4_chunks", "limb_spurt_t4": "t4_limb",
		"glitch_bits_t4": "t4_glitch"}
	for prop: String in presets.keys():
		root.set(prop, load(ROOT + "presets/%s.tres" % presets[prop]))
	var palettes: Array[GorePalette] = [load(ROOT + "palettes/chapter1.tres"), load(ROOT + "palettes/chapter2.tres")]
	root.set("chapter_palettes", palettes)
	root.set("gib_set", load(ROOT + "gib_set.tres"))
	root.set("gib_material", load(ROOT + "materials/gore_gib.tres"))
	var meshes: Array[Mesh] = [load(ROOT + "meshes/particle_cube.tres"), load(ROOT + "meshes/particle_streak.tres"), load(ROOT + "meshes/particle_chip.tres")]
	root.set("particle_meshes", meshes)
	root.set("particle_material", load(ROOT + "materials/gore_particle.tres"))
	# Pools.
	var emitter_scene: PackedScene = load(ROOT + "BloodEmitter.tscn")
	var gib_scene: PackedScene = load(ROOT + "Gib.tscn")
	var arc_scene: PackedScene = load(ROOT + "BloodArc.tscn")
	var emitters := Node3D.new()
	emitters.name = "Emitters"
	root.add_child(emitters)
	_own(emitters, root)
	for i: int in EMITTER_SLOTS:
		var e: Node = emitter_scene.instantiate()
		e.name = "Emitter%02d" % i
		emitters.add_child(e)
		_own(e, root)
	var gibs := Node3D.new()
	gibs.name = "Gibs"
	root.add_child(gibs)
	_own(gibs, root)
	for i: int in GIB_SLOTS:
		var g: Node3D = gib_scene.instantiate() as Node3D
		g.name = "Gib%02d" % i
		# Parked far below the level while unused (hidden, collision disabled, frozen).
		g.position = Vector3(float(i % 12) * 0.5, -500.0, float(i / 12) * 0.5)
		gibs.add_child(g)
		_own(g, root)
	var arcs := Node3D.new()
	arcs.name = "Arcs"
	root.add_child(arcs)
	_own(arcs, root)
	for i: int in ARC_SLOTS:
		var a: Node = arc_scene.instantiate()
		a.name = "Arc%d" % i
		arcs.add_child(a)
		_own(a, root)
	# Decals: one MultiMesh, capacity set at runtime from the budget.
	var decals := MultiMeshInstance3D.new()
	decals.name = "Decals"
	decals.set_script(load(ROOT + "blood_decals.gd"))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = load(ROOT + "meshes/decal_quad.tres")
	decals.multimesh = mm
	decals.material_override = load(ROOT + "materials/blood_decal.tres")
	decals.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(decals)
	_own(decals, root)
	# Screen splash: above the HUD (layer 1), below menus (layer 10).
	var splash := CanvasLayer.new()
	splash.name = "ScreenSplash"
	splash.layer = 2
	splash.set_script(load(ROOT + "screen_splash.gd"))
	root.add_child(splash)
	_own(splash, root)
	var screen_mat: Material = load(ROOT + "materials/screen_blood.tres")
	for i: int in SPLASH_SPRITES:
		var rect := TextureRect.new()
		rect.name = "Splash%d" % i
		rect.texture = load(ROOT + "textures/screen_splash_%d.png" % i)
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_SCALE
		rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		rect.material = screen_mat
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.visible = false
		rect.size = Vector2(300, 300)
		splash.add_child(rect)
		_own(rect, root)
	var packed := PackedScene.new()
	var err: int = packed.pack(root)
	if err != OK:
		data["error"] = "pack failed %d" % err
		return false
	err = ResourceSaver.save(packed, OUT)
	root.free()
	if err != OK:
		data["error"] = "save failed %d" % err
		return false
	data["saved"] = OUT
	return true
