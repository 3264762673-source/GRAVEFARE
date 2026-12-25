extends RefCounted
## Shared helpers for BRAINROT.EXE checks (tests/doom/). Checks extend SceneTree, so they reach
## game classes only through load() at run time (a --script entry compiles before autoloads exist).

var tree: SceneTree
var out_dir: String = OS.get_environment("CHECK_OUT")
var data: Dictionary = {}
var failures: Array[String] = []
var passes: int = 0


func _init(scene_tree: SceneTree) -> void:
	tree = scene_tree


func check(condition: bool, label: String) -> void:
	if condition:
		passes += 1
	else:
		failures.append(label)
		push_error("CHECK FAILED: " + label)


## Enter through the configured launch scene. Mobile attaches GameRoot after
## the first loading draws and asynchronous resource reads, not at a fixed frame.
## With `through_menu` the main menu's real start path picks the protagonist and the first map
## (the same call the menu buttons make; it bypasses the click itself).
func enter_main(through_menu: bool = true, protagonist: StringName = &"root") -> Node:
	if DisplayServer.get_name() == "headless":
		tree.root.size = Vector2i(1280, 720)
	var entry: String = ProjectSettings.get_setting("application/run/main_scene")
	var deadline: int = Time.get_ticks_msec() + 60000
	if tree.change_scene_to_file(entry) != OK:
		check(false, "could not open " + entry)
		tree.quit(1)
		return null
	while tree.current_scene == null and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	for i in 3:
		await tree.process_frame
	var game := game_root()
	while game == null and Time.get_ticks_msec() < deadline:
		await tree.process_frame
		game = game_root()
	if game == null:
		check(false, "campaign root missing after launch")
		tree.quit(1)
		return null
	if through_menu:
		var menus: Node = game.get_node("MenuLayer/Menus")
		data["menu_shown_at_launch"] = bool(menus.call(&"main_menu_visible"))
		menus.call(&"choose_and_start", protagonist)
		for i in 3:
			await tree.process_frame
	return tree.current_scene


func game_root() -> Node:
	return tree.current_scene.get_node_or_null("GameRoot") if tree.current_scene else null


func frames(count: int) -> void:
	for i in count:
		await tree.physics_frame


func screenshot(shot_name: String) -> String:
	if DisplayServer.get_name() == "headless":
		return ""
	await RenderingServer.frame_post_draw
	var path := out_dir.path_join("%s.png" % shot_name)
	tree.root.get_viewport().get_texture().get_image().save_png(path)
	return path


func finish(marker: String) -> void:
	data["passes"] = passes
	data["failures"] = failures
	var ok := failures.is_empty()
	var file := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"ok": ok, "data": data}))
	file.close()
	print("%s checks=%d failures=%d" % [marker, passes + failures.size(), failures.size()])
	tree.quit(0 if ok else 1)
