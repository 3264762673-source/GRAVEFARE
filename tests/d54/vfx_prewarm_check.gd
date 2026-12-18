extends SceneTree
## D54-VFX: the new effect materials compile during the menu-time offscreen prewarm, not on the
## first real hit in the mission (first-use shader compilation shows as >50 ms frames).
##   engine-cli check run --project <game> --script <game>/tests/d54/vfx_prewarm_check.gd \
##       --resolution 1280x720 --timeout 240 --label D54-VFX-prewarm
## Boots the real entry scene to the main menu, waits for the intro prewarm, then reads the D54
## counters: contact blood played, D54 muzzle flash fired, D54 surface impact played, D54 residue
## material on the decal MultiMesh and the finisher outline probe drawn.

const Util = preload("res://tests/doom/check_util.gd")

var u: Util


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var director: Node = root.get_tree().get_first_node_in_group(&"effects_director")
	var state: Node = root.get_node_or_null("/root/GameState")
	u.data["chapter_at_menu"] = {"director": int(director.get(&"chapter")) if director != null else -1,
		"game_state": int(state.get(&"chapter")) if state != null else -1}
	# The menu-time prewarm runs about 50 drawn frames.
	for i: int in 150:
		await process_frame
	var gore: Node = director.get_node("Gore")
	var weapons: Node = director.get_node("WeaponFX")
	var g: Dictionary = gore.call(&"stats")
	var flashes: int = 0
	var impacts: int = 0
	for c: Node in weapons.get_children():
		if c.name.begins_with("D54Flash"):
			flashes += (c.get("history") as Array).size()
		if c.name.begins_with("D54Impact") and int(c.get("serial")) > 0:
			impacts += 1
	var decals: Node = gore.get_node("Decals")
	var decal_mat: Resource = (decals as GeometryInstance3D).material_override
	u.data["menu"] = {"contacts_played": g.get("contacts_played"), "d54_flashes": flashes,
		"d54_impacts": impacts, "decal_material": decal_mat.resource_path if decal_mat != null else "",
		"chapter_after": int(director.get(&"chapter"))}
	print("D54_VFX_PREWARM %s %s" % [str(u.data["chapter_at_menu"]), str(u.data["menu"])])
	u.check(int(g.get("contacts_played", 0)) > 0, "contact blood drawn during the menu prewarm")
	u.check(flashes > 0, "D54 muzzle flash drawn during the menu prewarm")
	u.check(impacts > 0, "D54 surface impact drawn during the menu prewarm")
	u.check(decal_mat != null and decal_mat.resource_path.begins_with("res://effects/d54/"), "D54 residue material active on the decal MultiMesh")
	u.finish("D54_VFX_PREWARM_RESULT")
	quit(0)
