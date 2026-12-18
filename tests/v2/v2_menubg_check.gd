extends SceneTree
## D40-MENUBG main-menu backdrop (docs/execution/D40-MENUBG.md, target docs/art/v2_menu_target_01.png)
## from the real entry scene, rendered: the chapel set, the marine with the bolter and chainsword
## attached to its hands (weapons below the hands), the marine's screen height share, spot/omni
## lights of the backdrop under the Compatibility 32-per-view cap, the floor reflection actually
## changes the floor pixels (screenshot with and without the reflection texture), and nothing of
## the backdrop (lights, reflection viewport, set) stays in the tree after Start mission.
## Screenshots: menubg_<w>x<h>.png (menu UI on), menubg_scene_<w>x<h>.png (UI hidden),
## menubg_noreflect.png. Prints V2_MENUBG_RESULT.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_menubg_check.gd --resolution 1280x720 --label D40-MENUBG
##   ... --resolution 2560x1080 -- shots   (also 1024x768: screenshots and layout data only)

const Util = preload("res://tests/doom/check_util.gd")

var u: Util


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	# D40-MENUFIX: the cold launch shows a loading veil while the backdrop and hall stage in.
	var waited := 0
	while game.has_method(&"boot_loading") and bool(game.call(&"boot_loading")) and waited < 1200:
		await process_frame
		waited += 1
	u.data["boot_wait_frames"] = waited
	await _wait(0.8)
	var size := root.get_visible_rect().size
	var tag := "%dx%d" % [int(size.x), int(size.y)]
	var backdrop: Node3D = menus.call(&"menu_backdrop")
	u.check(backdrop != null, "backdrop attached under the menu")
	if backdrop == null:
		await _quit()
		return
	var cam: Camera3D = backdrop.get_node("Camera")
	u.check(root.get_camera_3d() == cam, "backdrop camera is current")
	u.check(backdrop.get_node_or_null("Set") != null, "chapel set is part of the backdrop")
	# Lights: the backdrop's own spot/omni lights, and every light of the level whose range touches
	# the menu camera frustum (hall lights sit 30 m below).
	var own := int(backdrop.call(&"light_count"))
	var in_view := _lights_in_view(cam, game.get("level") as Node)
	u.data["lights_backdrop"] = own
	u.data["lights_in_view"] = in_view
	u.check(in_view <= 32, "spot/omni lights in the menu view <= 32 (%d)" % in_view)
	# Marine: height share of the frame (feet to helmet top) and on the right third.
	var marine: Node3D = backdrop.get_node("Marine")
	var skel := marine.find_child("Skeleton3D", true, false) as Skeleton3D
	var head := skel.global_transform * skel.get_bone_global_pose(skel.find_bone("head_end"))
	var foot := marine.global_position
	var top := cam.unproject_position(head.origin + Vector3(0, 0.12, 0))
	var bottom := cam.unproject_position(foot)
	var share := (bottom.y - top.y) / size.y
	u.data["marine_height_share_" + tag] = snappedf(share, 0.01)
	u.data["marine_x_share_" + tag] = snappedf(top.x / size.x, 0.01)
	u.check(share > 0.6, "marine spans more than 60 percent of the frame height (%.2f)" % share)
	u.check(top.x > size.x * 0.55 and top.x < size.x * 0.92, "marine head on the right third")
	# Weapons: attached to the hand bones and hanging below the hands.
	for pair in [["BolterAttach/Grip/Bolter", "Muzzle", "RightHand"], ["SwordAttach/Grip/Chainsword", "BladeEdge", "LeftHand"]]:
		var weapon := skel.get_node_or_null(pair[0]) as Node3D
		u.check(weapon != null and weapon.is_visible_in_tree(), "%s attached" % pair[0])
		if weapon != null:
			var tip := (weapon.get_node(pair[1]) as Node3D).global_position
			var hand := (skel.global_transform * skel.get_bone_global_pose(skel.find_bone(pair[2]))).origin
			u.data[String(pair[1]) + "_below_hand_m"] = snappedf(hand.y - tip.y, 0.01)
			u.check(tip.y < hand.y - 0.2, "%s points down (%s)" % [pair[0], pair[1]])
	# Reflection: the floor pixels change when the reflection texture is removed.
	var reflection := backdrop.get_node("Reflection") as SubViewport
	u.check(reflection.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "reflection renders while the menu shows")
	var menu: Control = menus.call(&"v2_main_menu")
	u.data["shot"] = await u.screenshot("menubg_" + tag)
	menu.modulate.a = 0.0
	await _frames(3)
	var with_path := await u.screenshot("menubg_scene_" + tag)
	if not u.out_dir.is_empty():
		reflection.get_texture().get_image().save_png(u.out_dir.path_join("menubg_reflection.png"))
	if OS.get_cmdline_user_args().has("shots"):
		menu.modulate.a = 1.0
		await _quit()
		return
	var mat := (backdrop.get_node("Floor") as MeshInstance3D).get_active_material(0) as ShaderMaterial
	var tex: Variant = mat.get_shader_parameter(&"reflection_texture")
	mat.set_shader_parameter(&"reflection_texture", null)
	await _frames(3)
	var without_path := await u.screenshot("menubg_noreflect")
	mat.set_shader_parameter(&"reflection_texture", tex)
	menu.modulate.a = 1.0
	var diff := _floor_diff(with_path, without_path, cam, backdrop.get_node("Marine") as Node3D)
	u.data["reflection_floor_diff"] = diff
	u.check(diff > 4.0 and diff < 120.0, "the floor reflection changes floor pixels, not wholesale (mean diff %.1f)" % diff)
	# Start mission: the backdrop leaves the tree with its lights and reflection viewport.
	var start: Button = menus.call(&"start_mission_button")
	start.grab_focus()
	await _frames(1)
	start.pressed.emit()
	await _wait(0.8)
	u.check(not backdrop.is_inside_tree(), "backdrop removed on Start mission")
	var level := game.get("level") as Node
	var stray := 0
	if level != null:
		for node in level.find_children("*", "SubViewport", true, false):
			if node.name == &"Reflection":
				stray += 1
		stray += level.find_children("Set", "", true, false).size()
	u.check(stray == 0, "no reflection viewport or chapel set left in the level")
	await _quit()


## Mean absolute luma difference over the floor band under the marine's feet (screen pixels).
func _floor_diff(a_path: String, b_path: String, cam: Camera3D, marine: Node3D) -> float:
	if a_path.is_empty() or b_path.is_empty():
		return -1.0
	var a := Image.load_from_file(a_path)
	var b := Image.load_from_file(b_path)
	var feet := cam.unproject_position(marine.global_position)
	var y0 := clampi(int(feet.y), 0, a.get_height() - 1)
	var total := 0.0
	var n := 0
	for y in range(y0, a.get_height(), 3):
		for x in range(int(a.get_width() * 0.45), a.get_width(), 3):
			total += absf(a.get_pixel(x, y).get_luminance() - b.get_pixel(x, y).get_luminance()) * 255.0
			n += 1
	return snappedf(total / maxf(float(n), 1.0), 0.1)


func _lights_in_view(cam: Camera3D, level: Node) -> int:
	var planes := cam.get_frustum()
	var count := 0
	for node in level.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light is DirectionalLight3D or not light.is_visible_in_tree() or light.light_energy <= 0.0:
			continue
		var r := float(light.get(&"omni_range")) if light is OmniLight3D else float(light.get(&"spot_range"))
		if (
				light.distance_fade_enabled
				and cam.global_position.distance_to(light.global_position)
				> light.distance_fade_begin + light.distance_fade_length
		):
			continue
		var inside := true
		for plane in planes:
			if plane.distance_to(light.global_position) > r:
				inside = false
				break
		if inside:
			count += 1
	return count


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _wait(seconds: float) -> void:
	await create_timer(seconds, true, false, true).timeout


func _quit() -> void:
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("V2_MENUBG_RESULT")
	quit()
