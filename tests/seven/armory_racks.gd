extends "res://tests/seven/derelict.gd"
## Test the inherited pads after the real load stages have finished. The
## original triggers grant the item. A repeated grant still awards ammunition.

const RACK := "res://assets/client/greyline/armory/Rack/"


func _views_to_capture() -> Dictionary:
	return {1: {}, 3: {}, 5: {}}


func _result_marker() -> String:
	return "ARMORY_RACKS_RESULT"


func _record(tag: String) -> void:
	var chapter := int(tag.left(1))
	var kit: Node = player.weapons
	var pads: Array[Area3D] = []
	var totals: Dictionary = {}
	var interactive: bool = DisplayServer.get_name() != "headless"
	for item: Area3D in get_nodes_in_group(&"weapon_pickup"):
		if not level.is_ancestor_of(item):
			continue
		if item.weapon_id == &"axe":
			u.check(not item.weapon_scene.resource_path.begins_with(RACK), "original axe retained")
			continue
		pads.append(item)
	u.check(pads.size() == (9 if chapter == 1 else 3), "all firearm pads in " + tag)
	var rig: Node3D
	var lens: Camera3D
	if interactive:
		rig = load("res://tests/induction/field_visual.tscn").instantiate()
		level.add_child(rig)
		lens = rig.get_node("Camera")
		lens.make_current()
		game._set_gameplay_hud_visible(false)
	for pad: Area3D in pads:
		var id: StringName = pad.weapon_id
		var label := "%d_%s" % [chapter, id]
		var obj: Node3D = pad._shown
		var anchor: Node3D = pad.get_node("Pad/WeaponAnchor")
		u.check(obj != null and obj.is_visible_in_tree() and obj.get_parent() == anchor, "original anchor " + label)
		u.check(obj.scene_file_path.begins_with(RACK), "display mesh " + label)
		var show := obj.get_node("Exhibit") as MeshInstance3D
		u.check(show.layers == 1 and show.cast_shadow == 0, "world layer " + label)
		u.check(show.get_active_material(0).resource_path.ends_with("/armory/Display.tres"), "display glint " + label)
		var tris: int = show.mesh.get_faces().size()/3
		u.check(tris < 4200 and show.mesh.get_surface_count() == 1, "single light mesh " + label)
		var angle: float = anchor.rotation.y
		await u.frames(4)
		# u.frames counts physics ticks. A slow draw can group all four
		# before WeaponPickup._process gets its first idle update.
		await process_frame
		await process_frame
		u.check(absf(angle_difference(anchor.rotation.y, angle)) > .01, "live rotation " + label)
		u.check(pad.monitoring and not pad.get_node("Shape").disabled, "live trigger " + label)
		if interactive:
			var aim := anchor.global_position - Vector3.UP * .12
			lens.global_position = aim + Vector3(1.02, .57, 1.42)
			lens.look_at(aim)
			anchor.rotation.y = -.66
			await u.frames(3)
			await u.screenshot(label)
		var design := obj.scene_file_path.get_file()
		u.check(pad.try_collect(player) and kit.has_weapon(id), "grant " + label)
		await u.frames(3)
		u.check(not is_instance_valid(obj) and not is_instance_valid(pad), "released " + label)
		u.check(kit.select_weapon_id(id), "draw " + label)
		await u.frames(3)
		var held: Node3D = player.view_model.weapon_model
		if id == &"rail":
			u.check(design == "FarBeacon.tscn" and held.has_node("Slide/Orrery"), "floating astrolabe")
		else:
			u.check(held.scene_file_path.get_file() == design, "matching model " + label)
		u.check(held.find_children("*", "MeshInstance3D", true, false).size() >= 2, "articulated " + label)
		totals[id] = tris
	if interactive:
		player.camera.make_current()
		rig.queue_free()
		game._set_gameplay_hud_visible(true)
	u.data[tag] = totals
	var next: StringName = kit.cycle_target(1).id
	kit.cycle(1)
	await u.frames(4)
	u.check(kit.current.id == next, "cycle after pickup " + tag)
