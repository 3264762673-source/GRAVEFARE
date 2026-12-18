extends SceneTree
## FXT-05 checks: chapter 3 (cyan / gold) and chapter 4 (orange-red / phosphor green) palettes
## for the glitch head family and gore, plus the newly mapped environment material slots.
## Runs in the real game: starts C3M1 and C4M1, verifies the director chapter, the palette the
## live glitch heads and GoreFX select, the wrapper overrides that are actually in the level, and
## captures a close-up of a glitch head in both chapters.
##   engine-cli check run --project <game> --script <game>/tests/doom/m2_c34_palettes.gd --label FXT-05 --resolution 1280x720

const Util = preload("res://tests/doom/check_util.gd")

const GLITCH_SCENES: Array[String] = [
	"res://effects/glitch_head/GlitchHead.tscn",
	"res://effects/glitch_head/ScreenGlitch.tscn",
	"res://effects/glitch_head/GlitchShards.tscn",
]
const GORE_SCENE := "res://effects/gore/GoreFX.tscn"
const GLITCH_C1 := "res://effects/glitch_head/palettes/chapter1.tres"
const GLITCH_C2 := "res://effects/glitch_head/palettes/chapter2.tres"
const GLITCH_C3 := "res://effects/glitch_head/palettes/chapter3.tres"
const GLITCH_C4 := "res://effects/glitch_head/palettes/chapter4.tres"
const GORE_C1 := "res://effects/gore/palettes/chapter1.tres"
const GORE_C2 := "res://effects/gore/palettes/chapter2.tres"
const GORE_C3 := "res://effects/gore/palettes/chapter3.tres"
const GORE_C4 := "res://effects/gore/palettes/chapter4.tres"

## Wrapper scenes changed by FXT-05 (surface_material_override route).
const WRAPPERS: Array[String] = [
	"res://assets/models/ENV-C3-DOOR-BLUE/ENV-C3-DOOR-BLUE.tscn",
	"res://assets/models/ENV-C3-DOOR-RED/ENV-C3-DOOR-RED.tscn",
	"res://assets/models/ENV-C3-DOOR/ENV-C3-DOOR.tscn",
	"res://assets/models/ENV-C3-DOORFRAME/ENV-C3-DOORFRAME.tscn",
	"res://assets/models/ENV-C3-LIGHT/ENV-C3-LIGHT.tscn",
	"res://assets/models/ENV-C3-WALL-ARCH/ENV-C3-WALL-ARCH.tscn",
	"res://assets/models/ENV-C3-WALL-CRT/ENV-C3-WALL-CRT.tscn",
	"res://assets/models/ENV-C4-DOOR-BLUE/ENV-C4-DOOR-BLUE.tscn",
	"res://assets/models/ENV-C4-DOOR-RED/ENV-C4-DOOR-RED.tscn",
	"res://assets/models/ENV-C4-DOORFRAME/ENV-C4-DOORFRAME.tscn",
	"res://assets/models/ENV-C4-LIGHT/ENV-C4-LIGHT.tscn",
	"res://assets/models/ENV-C4-WALL-CONTAINER/ENV-C4-WALL-CONTAINER.tscn",
	"res://assets/models/ENV-C4-WALL-CRT/ENV-C4-WALL-CRT.tscn",
	"res://assets/models/ENV-C4-WALL-RACK/ENV-C4-WALL-RACK.tscn",
	"res://assets/models/ENV-C4-WALL-SECRET/ENV-C4-WALL-SECRET.tscn",
	"res://assets/models/PROP-C3-CARROT-PAD/PROP-C3-CARROT-PAD.tscn",
	"res://assets/models/PROP-C3-MOON-CRT/PROP-C3-MOON-CRT.tscn",
	"res://assets/models/PROP-C4-NULL-SIGN/PROP-C4-NULL-SIGN.tscn",
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	_static_palette_checks(u)
	_static_env_checks(u)
	_static_wrapper_checks(u)
	_ext_id_uniqueness(u)
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	menus.call(&"hide_all")
	await _chapter(u, game, "res://game/levels/C3M1.tscn", 3, "c3")
	await _chapter(u, game, "res://game/levels/C4M1.tscn", 4, "c4")
	u.finish("M2_C34_PALETTES_RESULT")


func _static_palette_checks(u: Util) -> void:
	for path: String in GLITCH_SCENES:
		var node: Node = (load(path) as PackedScene).instantiate()
		var palettes: Array = node.get("palettes")
		u.check(palettes.size() == 4, "%s has four chapter palettes" % path.get_file())
		if palettes.size() == 4:
			u.check(_res_path(palettes[0]) == GLITCH_C1 and _res_path(palettes[1]) == GLITCH_C2,
					"%s keeps chapter 1/2 palette references" % path.get_file())
			u.check(_res_path(palettes[2]) == GLITCH_C3 and _res_path(palettes[3]) == GLITCH_C4,
					"%s appends chapter 3/4 palettes" % path.get_file())
		else:
			u.check(false, "%s palette list length" % path.get_file())
		node.free()

	var gore: Node = (load(GORE_SCENE) as PackedScene).instantiate()
	var gore_palettes: Array = gore.get("chapter_palettes")
	u.check(gore_palettes.size() == 4, "GoreFX has four chapter palettes")
	if gore_palettes.size() == 4:
		u.check(_res_path(gore_palettes[0]) == GORE_C1 and _res_path(gore_palettes[1]) == GORE_C2,
				"GoreFX keeps chapter 1/2 palette references")
		u.check(_res_path(gore_palettes[2]) == GORE_C3 and _res_path(gore_palettes[3]) == GORE_C4,
				"GoreFX appends chapter 3/4 palettes")
	gore.free()

	# Chapter 3 glitch head: cyan body with a gold ghost trail.
	var g3: Resource = load(GLITCH_C3)
	var g3_normal: Color = g3.get("normal")
	var g3_ghost: Color = g3.get("ghost")
	u.check(g3_normal.g > 0.75 and g3_normal.b > 0.75 and g3_normal.r < 0.7,
			"chapter 3 glitch normal is cyan")
	u.check(g3_ghost.r > 0.85 and g3_ghost.g > 0.55 and g3_ghost.b < 0.55,
			"chapter 3 glitch ghost is gold")
	u.check(float(g3.get("screen_bg")) <= 0.12, "chapter 3 screen background stays dark")

	# Chapter 4 glitch head: orange-red body with a phosphor-green ghost trail.
	var g4: Resource = load(GLITCH_C4)
	var g4_normal: Color = g4.get("normal")
	var g4_ghost: Color = g4.get("ghost")
	u.check(g4_normal.r > 0.85 and g4_normal.g < 0.5 and g4_normal.b < 0.35,
			"chapter 4 glitch normal is orange-red")
	u.check(g4_ghost.g > 0.75 and g4_ghost.r < 0.65, "chapter 4 glitch ghost is phosphor green")

	# Gore stars / flashes follow the chapter colours, blood stays red.
	var p3: Resource = load(GORE_C3)
	var p4: Resource = load(GORE_C4)
	var star3: Color = p3.get("star_edge")
	var star3_mid: Color = p3.get("star_mid")
	var star4: Color = p4.get("star_edge")
	var star4_mid: Color = p4.get("star_mid")
	var accent4: Color = p4.get("star_accent")
	u.check(star3.g > 0.7 and star3.b > 0.7 and star3.r < 0.65,
			"chapter 3 hit star rim is cyan")
	u.check(star3_mid.r > 0.9 and star3_mid.g > 0.65 and star3_mid.b < 0.75,
			"chapter 3 hit star middle is gold")
	u.check(star4.r > 0.8 and star4.g < 0.4 and star4.b < 0.3,
			"chapter 4 hit star rim is orange-red")
	u.check(star4_mid.r > 0.9 and star4_mid.g > 0.45 and star4_mid.b < 0.4,
			"chapter 4 hit star middle is orange")
	u.check(accent4.g > 0.8 and accent4.r < 0.65, "chapter 4 hit star accent is phosphor green")
	for pair: Array in [[p3, "chapter 3"], [p4, "chapter 4"]]:
		var pal: Resource = pair[0]
		var name: String = pair[1]
		var blood: Gradient = pal.get("blood_variation")
		var bright: Gradient = pal.get("blood_variation_bright")
		var end: Color = blood.sample(1.0)
		u.check(end.r > 0.8 and end.g < 0.35 and end.b < 0.35,
				"%s blood stays red" % name)
		u.check(bright.sample(1.0).r > blood.sample(0.0).r, "%s bright blood ramp is readable" % name)
		var tint: Color = pal.get("decal_tint")
		u.check(tint.r > 0.9 and tint.g > 0.85 and tint.b > 0.8,
				"%s decals are not recoloured" % name)
		u.check(float(pal.get("star_energy_scale")) <= 1.0,
				"%s star energy does not exceed the reviewed budget" % name)
		u.check(float(pal.get("flash_energy_scale")) <= 1.0,
				"%s flash energy does not exceed the reviewed budget" % name)


func _static_env_checks(u: Util) -> void:
	var env_script: Script = load("res://effects/env/env_materials.gd") as Script
	u.check(env_script != null, "environment material catalog loads")
	if env_script == null:
		return
	for slot: String in ["NEON_GOLD", "LAMP_WARM", "CRT_C3", "CRT_MOON", "CRT_GLITCH"]:
		var path: String = String(env_script.call(&"file_for", slot))
		u.check(path == "res://effects/env/materials/%s.tres" % slot.to_lower(),
				"FxEnvMaterials maps %s" % slot)
		var mat: Material = load(path) as Material if not path.is_empty() else null
		u.check(mat != null and String(mat.resource_name) == slot,
				"%s material exists and keeps its slot name" % slot)
	u.check(ResourceLoader.exists("res://effects/env/shaders/screen_art.gdshader"),
			"chapter 3 screen-art shader exists")
	u.check(ResourceLoader.exists("res://effects/env/textures/c3_crt_window.png"),
			"chapter 3 stained-glass screen texture exists")
	u.check(ResourceLoader.exists("res://effects/env/textures/c3_crt_moon.png"),
			"chapter 3 moon screen texture exists")
	var crt3: ShaderMaterial = load("res://effects/env/materials/crt_c3.tres") as ShaderMaterial
	u.check(crt3 != null and crt3.get_shader_parameter(&"art_texture") != null,
			"CRT_C3 samples the stained-glass picture")
	var moon: ShaderMaterial = load("res://effects/env/materials/crt_moon.tres") as ShaderMaterial
	u.check(moon != null and moon.get_shader_parameter(&"art_texture") != null,
			"CRT_MOON samples the moon picture")
	var glitch: ShaderMaterial = load("res://effects/env/materials/crt_glitch.tres") as ShaderMaterial
	u.check(glitch != null, "CRT_GLITCH material loads")
	if glitch != null:
		var text: Color = glitch.get_shader_parameter(&"text_color") as Color
		var accent: Color = glitch.get_shader_parameter(&"accent_color") as Color
		u.check(text.g > 0.7 and text.b > 0.7 and text.r < 0.65,
				"CRT_GLITCH text is cyan")
		u.check(accent.r > 0.85 and accent.g > 0.6 and accent.b < 0.6,
				"CRT_GLITCH accent is gold")


func _static_wrapper_checks(u: Util) -> void:
	_check_override(u, "res://assets/models/ENV-C3-WALL-CRT/ENV-C3-WALL-CRT.tscn",
			"Model/Glass", 0, "CRT_C3")
	_check_override(u, "res://assets/models/ENV-C3-WALL-CRT/ENV-C3-WALL-CRT.tscn",
			"Model/Neon", 0, "NEON_CYAN")
	_check_override(u, "res://assets/models/ENV-C3-WALL-CRT/ENV-C3-WALL-CRT.tscn",
			"Model/Screen", 0, "CRT_GLITCH")
	_check_override(u, "res://assets/models/PROP-C3-MOON-CRT/PROP-C3-MOON-CRT.tscn",
			"Model/Glass", 0, "CRT_MOON")
	_check_override(u, "res://assets/models/PROP-C3-MOON-CRT/PROP-C3-MOON-CRT.tscn",
			"Model/Neon", 0, "NEON_CYAN")
	_check_override(u, "res://assets/models/ENV-C3-DOOR/ENV-C3-DOOR.tscn",
			"Panel/Model/Neon", 0, "NEON_GOLD")
	_check_override(u, "res://assets/models/ENV-C3-DOOR-BLUE/ENV-C3-DOOR-BLUE.tscn",
			"Panel/Model/Neon", 0, "NEON_CYAN")
	_check_override(u, "res://assets/models/ENV-C3-DOOR-RED/ENV-C3-DOOR-RED.tscn",
			"Panel/Model/Neon", 0, "NEON_RED")
	_check_override(u, "res://assets/models/ENV-C3-DOORFRAME/ENV-C3-DOORFRAME.tscn",
			"Model/Body", 0, "NEON_RED")
	_check_override(u, "res://assets/models/ENV-C3-DOORFRAME/ENV-C3-DOORFRAME.tscn",
			"Model/Keypad", 0, "CRT_DENIED")
	_check_override(u, "res://assets/models/ENV-C3-LIGHT/ENV-C3-LIGHT.tscn",
			"Model/Lamp", 0, "LAMP_WARM")
	_check_override(u, "res://assets/models/ENV-C3-WALL-ARCH/ENV-C3-WALL-ARCH.tscn",
			"Model/Neon", 0, "NEON_GOLD")
	_check_override(u, "res://assets/models/PROP-C3-CARROT-PAD/PROP-C3-CARROT-PAD.tscn",
			"Model/Neon", 0, "NEON_GOLD")
	_check_override(u, "res://assets/models/ENV-C4-WALL-CRT/ENV-C4-WALL-CRT.tscn",
			"Model/Screens", 0, "CRT_C2")
	_check_override(u, "res://assets/models/ENV-C4-WALL-RACK/ENV-C4-WALL-RACK.tscn",
			"Model/Racks", 0, "CRT_C2")
	_check_override(u, "res://assets/models/ENV-C4-WALL-CONTAINER/ENV-C4-WALL-CONTAINER.tscn",
			"Model/Details", 0, "CRT_C2")
	_check_override(u, "res://assets/models/ENV-C4-WALL-SECRET/ENV-C4-WALL-SECRET.tscn",
			"Block/Model/Details", 0, "CRT_C2")
	_check_override(u, "res://assets/models/ENV-C4-DOOR-BLUE/ENV-C4-DOOR-BLUE.tscn",
			"Panel/Model/Panel", 0, "NEON_BLUE")
	_check_override(u, "res://assets/models/ENV-C4-DOOR-RED/ENV-C4-DOOR-RED.tscn",
			"Panel/Model/Panel", 0, "CRT_DENIED")
	_check_override(u, "res://assets/models/ENV-C4-DOOR-RED/ENV-C4-DOOR-RED.tscn",
			"Panel/Model/Panel", 1, "NEON_RED")
	_check_override(u, "res://assets/models/ENV-C4-DOORFRAME/ENV-C4-DOORFRAME.tscn",
			"Model/Body", 0, "CRT_C2")
	_check_override(u, "res://assets/models/ENV-C4-DOORFRAME/ENV-C4-DOORFRAME.tscn",
			"Model/Body", 1, "LAMP_AMBER")
	_check_override(u, "res://assets/models/ENV-C4-LIGHT/ENV-C4-LIGHT.tscn",
			"Model/Lamp", 0, "LAMP_AMBER")
	_check_override(u, "res://assets/models/PROP-C4-NULL-SIGN/PROP-C4-NULL-SIGN.tscn",
			"Model/Sign", 0, "NEON_RED")


func _check_override(u: Util, scene_path: String, node_path: String, surface: int,
		slot: String) -> void:
	var inst: Node = (load(scene_path) as PackedScene).instantiate()
	var mi: MeshInstance3D = inst.get_node_or_null(node_path) as MeshInstance3D
	var mat: Material = mi.get_surface_override_material(surface) if mi != null else null
	u.check(mat != null and String(mat.resource_name) == slot,
			"%s %s#%d uses %s" % [scene_path.get_file(), node_path, surface, slot])
	inst.free()


## Every edited scene keeps its ext_resource ids unique (the card's scene-editing rule).
func _ext_id_uniqueness(u: Util) -> void:
	var files: Array[String] = []
	files.append_array(GLITCH_SCENES)
	files.append(GORE_SCENE)
	files.append_array(WRAPPERS)
	var rx := RegEx.create_from_string('\\[ext_resource[^\\]]*\\bid="([^"]+)"\\]')
	for path: String in files:
		var text: String = FileAccess.get_file_as_string(path)
		var seen: Dictionary = {}
		var duplicate: String = ""
		for m: RegExMatch in rx.search_all(text):
			var id: String = m.get_string(1)
			if seen.has(id) and duplicate.is_empty():
				duplicate = id
			seen[id] = true
		u.check(duplicate.is_empty(), "%s has unique ext_resource ids" % path.get_file())


func _chapter(u: Util, game: Node, level_path: String, chapter: int, tag: String) -> void:
	game.call(&"start_level", load(level_path) as PackedScene)
	await u.frames(24)
	var level: Node3D = game.get("level") as Node3D
	var player: Node3D = game.get("player") as Node3D
	u.check(level != null and player != null, "%s level and player exist" % tag)
	if level == null or player == null:
		return
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var director: Node = game.get_node_or_null("EffectsDirector")
	u.check(director != null and int(director.get("chapter")) == chapter,
			"%s EffectsDirector chapter is %d" % [tag, chapter])
	var gore: Node = game.find_child("Gore", true, false)
	var expected_gore: String = "res://effects/gore/palettes/chapter%d.tres" % chapter
	u.check(gore != null, "%s GoreFX is in the game tree" % tag)
	if gore != null:
		var palette: Resource = gore.call(&"_palette") as Resource
		u.check(palette != null and palette.resource_path == expected_gore,
				"%s GoreFX selects chapter %d" % [tag, chapter])

	var target: Node3D = _glitch_enemy(level)
	u.check(target != null, "%s level contains an enemy with a glitch head" % tag)
	if target != null:
		var head: Node = target.get("_glitch_head") as Node
		var expected_head: String = "res://effects/glitch_head/palettes/chapter%d.tres" % chapter
		u.check(head != null and int(head.get("chapter")) == chapter,
				"%s glitch head follows chapter %d" % [tag, chapter])
		if head != null:
			var head_palette: Resource = head.call(&"current_palette") as Resource
			u.check(head_palette != null and head_palette.resource_path == expected_head,
					"%s glitch head selects chapter %d palette" % [tag, chapter])
		await _capture_glitch_head(u, level, player, target, tag, 4.0 if chapter == 3 else 2.6)
		await _hit_star_check(u, level, player, target, chapter, tag)
	var screen: Node = _screen_glitch(level)
	if screen != null:
		var screen_palettes: Array = screen.get("palettes")
		u.check(int(screen.get("chapter")) == chapter, "%s CRT face follows chapter %d" % [tag, chapter])
		u.check(screen_palettes.size() == 4, "%s CRT face has four palettes" % tag)
		if screen_palettes.size() == 4:
			u.check(_res_path(screen_palettes[chapter - 1])
					== "res://effects/glitch_head/palettes/chapter%d.tres" % chapter,
					"%s CRT face selects the chapter %d palette" % [tag, chapter])

	# Overrides baked into the wrappers are present on the instances placed in the level.
	if chapter == 3:
		_check_level_override(u, level, "PROP-C3-MOON-CRT", "Model/Glass", 0, "CRT_MOON")
		_check_level_override(u, level, "ENV-C3-DOOR", "Panel/Model/Neon", 0, "NEON_GOLD")
		_check_level_override(u, level, "ENV-C3-LIGHT", "Model/Lamp", 0, "LAMP_WARM")
	else:
		_check_level_override(u, level, "ENV-C4-WALL-CRT", "Model/Screens", 0, "CRT_C2")
		_check_level_override(u, level, "ENV-C4-WALL-RACK", "Model/Racks", 0, "CRT_C2")
		_check_level_override(u, level, "ENV-C4-LIGHT", "Model/Lamp", 0, "LAMP_AMBER")
		_check_level_override(u, level, "ENV-C4-DOOR-RED", "Panel/Model/Panel", 1, "NEON_RED")


func _glitch_enemy(level: Node3D) -> Node3D:
	for e in level.call(&"members", &"enemy"):
		var enemy: Node3D = e as Node3D
		if enemy != null and enemy.get("_glitch_head") != null:
			return enemy
	return null


func _screen_glitch(level: Node3D) -> Node:
	var script: Script = load("res://effects/glitch_head/screen_glitch.gd") as Script
	for node: Node in level.find_children("*", "", true, false):
		if node.get_script() == script:
			return node
	return null


func _capture_glitch_head(u: Util, level: Node3D, player: Node3D, target: Node3D,
		tag: String, distance: float) -> void:
	for e in level.call(&"members", &"enemy"):
		if e == target:
			continue
		var other: Node3D = e as Node3D
		other.global_position = Vector3(300, 0, 300)
		other.set("target", null)
		other.process_mode = Node.PROCESS_MODE_DISABLED
	var dir: Vector3 = _clear_dir(player, distance)
	u.check(dir != Vector3.ZERO, "%s found a clear %.1f m look direction" % [tag, distance])
	if dir == Vector3.ZERO:
		return
	target.process_mode = Node.PROCESS_MODE_DISABLED
	target.set("target", null)
	target.global_position = player.global_position + dir * distance
	target.global_position.y = player.global_position.y
	target.rotation.y = atan2(-dir.x, -dir.z) + PI
	await u.frames(3)
	var head: Node3D = target.get("_glitch_head") as Node3D
	head.call(&"set_state", &"normal")
	var eye: Vector3 = player.call(&"eye_position")
	var to: Vector3 = head.global_position - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch: float = atan2(to.y, Vector2(to.x, to.z).length())
	player.set(&"pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch
	await u.frames(6)
	u.data["shot_" + tag + "_glitch_head"] = await u.screenshot("%s_glitch_head" % tag)


## Real Glock hit on the same enemy: the pooled hit star carries the chapter palette, not the
## chapter-2 green look. Also saves the exact rendered frame that shows the star.
func _hit_star_check(u: Util, level: Node3D, player: Node3D, target: Node3D, chapter: int,
		tag: String) -> void:
	target.process_mode = Node.PROCESS_MODE_INHERIT
	target.set("target", player)
	var dir: Vector3 = _clear_dir(player, 4.0)
	if dir == Vector3.ZERO:
		u.check(false, "%s found a clear 4 m shot direction" % tag)
		return
	target.global_position = player.global_position + dir * 4.0
	target.global_position.y = player.global_position.y
	await u.frames(2)
	var eye: Vector3 = player.call(&"eye_position")
	var to: Vector3 = target.global_position + Vector3(0, 1.15, 0) - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch: float = atan2(to.y, Vector2(to.x, to.z).length())
	player.set(&"pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch
	var intent: Object = player.get("intent")
	intent.set(&"fire_pressed", true)
	var best: Dictionary = {}
	for i in 8:
		var shot: String = await u.screenshot("%s_hit_%02d" % [tag, i])
		var star: Node3D = _visible_star(level)
		if star != null and best.is_empty():
			var mat: ShaderMaterial = star.material_override as ShaderMaterial
			if mat != null:
				best = {
					"shot": shot,
					"mid": mat.get_shader_parameter(&"color_mid") as Color,
					"edge": mat.get_shader_parameter(&"color_edge") as Color,
					"outline": mat.get_shader_parameter(&"color_outline") as Color,
					"outline_share": float(mat.get_shader_parameter(&"outline_share")),
					"accent": mat.get_shader_parameter(&"color_accent") as Color,
					"accent_share": float(mat.get_shader_parameter(&"accent_share")),
					"energy": float(mat.get_shader_parameter(&"energy")),
				}
		await process_frame
	intent.set(&"fire_pressed", false)
	u.check(not best.is_empty(), "%s real hit produced a starburst" % tag)
	if best.is_empty():
		return
	u.data["shot_" + tag + "_hit_star"] = best["shot"]
	u.data[tag + "_hit_star"] = {
		"mid": str(best["mid"]), "edge": str(best["edge"]),
		"outline_share": best["outline_share"], "accent_share": best["accent_share"],
		"energy": best["energy"],
	}
	var palette: Resource = load("res://effects/gore/palettes/chapter%d.tres" % chapter)
	var star_mid: Color = palette.get("star_mid")
	var star_edge: Color = palette.get("star_edge")
	var flash_mid: Color = palette.get("flash_mid")
	var flash_edge: Color = palette.get("flash_edge")
	var mid: Color = best["mid"] as Color
	var edge: Color = best["edge"] as Color
	u.check((mid.is_equal_approx(star_mid) and edge.is_equal_approx(star_edge))
			or (mid.is_equal_approx(flash_mid) and edge.is_equal_approx(flash_edge)),
			"%s hit star uses the chapter %d palette colours" % [tag, chapter])
	u.check(float(best["outline_share"]) >= 0.1 and (best["outline"] as Color).get_luminance() < 0.3,
			"%s hit star keeps a dark chapter contour" % tag)
	u.check(float(best["accent_share"]) >= 0.1,
			"%s hit star keeps chapter accent pixels" % tag)
	u.check(float(best["energy"]) <= 2.4 * 1.05,
			"%s hit star energy stays inside the reviewed budget" % tag)


func _visible_star(level: Node3D) -> Node3D:
	var gore: Node = level.get_tree().current_scene.find_child("Gore", true, false) \
			if level.get_tree().current_scene != null else null
	if gore == null:
		return null
	var stars: Node = gore.find_child("Stars", true, false)
	if stars == null:
		return null
	for child: Node in stars.get_children():
		var star: Node3D = child as Node3D
		if star != null and star.visible and star.material_override != null:
			return star
	return null


func _clear_dir(player: Node3D, dist: float) -> Vector3:
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var eye: Vector3 = player.call(&"eye_position")
	for i in 24:
		var yaw: float = player.rotation.y + TAU * float(i) / 24.0
		var dir: Vector3 = Vector3(-sin(yaw), 0.0, -cos(yaw))
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				eye, eye + dir * (dist + 0.6), 1)
		if space.intersect_ray(query).is_empty():
			player.rotation.y = yaw
			return dir
	return Vector3.ZERO


func _check_level_override(u: Util, level: Node3D, scene_name: String, node_path: String,
		surface: int, slot: String) -> void:
	var wanted: String = "res://assets/models/%s/%s.tscn" % [scene_name, scene_name]
	for node: Node in level.find_children("*", "", true, false):
		if node.scene_file_path != wanted:
			continue
		var mi: MeshInstance3D = node.get_node_or_null(node_path) as MeshInstance3D
		var mat: Material = mi.get_surface_override_material(surface) if mi != null else null
		u.check(mat != null and String(mat.resource_name) == slot,
				"%s instance %s#%d uses %s in the real level" % [scene_name, node_path, surface, slot])
		return
	u.check(false, "%s instance exists in the real level" % scene_name)


func _res_path(value: Variant) -> String:
	var res: Resource = value as Resource
	return res.resource_path if res != null else ""
