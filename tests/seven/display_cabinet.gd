extends "res://tests/seven/rolling_contact.gd"
## Rendered checks for all five live halls. Optional "before=path.gdshader"
## accepts the previous hall projection for same-lens comparisons.

const EXPECTED: Array[Vector4i] = [
	Vector4i(10, 5, 0, 0),
	Vector4i(0, 3, 4, 2),
	Vector4i(3, 4, 6, 0),
	Vector4i(0, 3, 4, 2),
	Vector4i(3, 4, 6, 0),
]

var _former_glass: ShaderMaterial
var _retired: Array[WeakRef] = []
var _pictures: Dictionary = {}
var _visits: Dictionary = {}


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Use a rendered viewport for field display coverage.")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	_save_pairs = OS.get_cmdline_user_args().has("images")
	for option: String in OS.get_cmdline_user_args():
		if option.begins_with("before="):
			var location: String = option.trim_prefix("before=")
			if FileAccess.file_exists(location):
				_former_glass = ShaderMaterial.new()
				_former_glass.shader = Shader.new()
				_former_glass.shader.code = FileAccess.get_file_as_string(location)
			u.check(_former_glass != null, "requested reference available")
	u.data["tier"] = game.graphics.tier
	u.data["size"] = str(root.size)
	for station in range(1, 6):
		if not await _arrive(station):
			break
		await _aisle(station)
	u.check(_visits.size() == 5 and _retired.size() == 59, "all field props")
	# The menu intentionally retains a paused level. Replace it first so
	# the fifth hall has been unloaded as well as the preceding four.
	game.start_induction(1)
	await u.frames(6)
	u.check(game.field_chapter() == 1, "replaced final hall")
	var clear: bool = true
	for witness in _retired:
		clear = clear and witness.get_ref() == null
	u.check(clear, "no orphaned displays")
	game.open_main_menu()
	await u.frames(3)
	u.data["visits"] = _visits
	u.data["pictures"] = _pictures
	u.finish("FIELD_CABINET_RESULT")


func _aisle(station: int) -> void:
	# The last fixtures in the registry and terminus appear after the
	# skip button. Do not make them visible until the load stager does.
	var stager: Node = level.get_node_or_null("LoadStager")
	if stager != null and stager.has_method("is_done"):
		for frame in 180:
			if stager.is_done():
				break
			await process_frame
		u.check(stager.is_done(), "M%d staged presentation ready" % station)
	var rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(rig)
	_lens = rig.get_node("Camera")
	_lens.make_current()
	game._set_gameplay_hud_visible(false)
	var fittings: Node = level.get_node("FieldQuality/DisplayBatches")
	var originals: StringName = game.graphics.tier
	var low: bool = originals == &"low"
	var group: Array[Node] = []
	if station == 1:
		group.append_array(level.get_node("Arsenal").get_children())
		group.append_array(level.get_node("Supplies").get_children())
	else:
		group.append_array(level.get_node("Pickups").get_children())
	var tally := Vector4i.ZERO
	var poses: Dictionary[Node3D, Transform3D] = {}
	var views: Dictionary[String, Area3D] = {}
	for item: Node in group:
		if not item is Area3D:
			continue
		var actor: Area3D = item as Area3D
		var part: Node3D = _display(actor)
		var title: String = "M%d %s" % [station, actor.name]
		u.check(part != null and part.is_visible_in_tree(), title + " mounted")
		if part == null:
			continue
		_retired.append(weakref(part))
		var dial: bool = part.name == &"Meridian"
		var pivot: Node3D = actor.get_node("Pad/WeaponAnchor" if dial else "Model")
		poses[pivot] = pivot.transform
		var lamps: Array[Node] = actor.find_children("*", "OmniLight3D", true, false)
		u.check(lamps.size() == 1, title + " original pool")
		u.check(actor.monitoring and not actor.get_node("Shape").disabled, title + " live trigger")
		match part.name:
			&"Meridian":
				tally.x += 1
				u.check(not actor.get_node("Pad/Model").visible, title + " original dial hidden")
				var shot: int = tally.x
				if (
						(station == 1 and (shot == 1 or shot == 6))
						or (station == 3 or station == 5) and shot == 1
				):
					views["M%d_dial_%d" % [station, shot]] = actor
			&"Votive":
				tally.y += 1
				if station == 2 and tally.y == 1:
					views["M2_red"] = actor
			&"SignalCase":
				tally.z += 1
				u.check(_visible_parts(part) == (1 if low else 2), title + " metal and lid")
				if (station == 2 or station == 5) and tally.z == 1:
					views["M%d_case" % station] = actor
			&"CopperWard":
				tally.w += 1
				if tally.w == 1:
					views["M%d_ward" % station] = actor
		if not dial and part.name != &"CopperWard":
			u.check(not actor.get_node("Model/Model").visible, title + " original hidden")
	u.check(tally == EXPECTED[station - 1], "M%d inventory %s" % [station, tally])
	_visits[station] = { "quantity": str(tally), "batches": fittings.batches.size() }
	await u.frames(4)
	var moving: int = 0
	for pivot: Node3D in poses:
		moving += int(not poses[pivot].is_equal_approx(pivot.transform))
	u.check(moving == group.size(), "M%d original pivots %d/%d" % [station, moving, group.size()])
	paused = true
	for title: String in views:
		await _detail(views[title], title, station, low)
	paused = false
	var other: StringName = &"medium" if low else &"low"
	for tier: StringName in [other, originals]:
		game.graphics.apply(tier)
		await u.frames(3)
		var picked: bool = true
		for origin: MeshInstance3D in fittings.sources:
			picked = picked and origin.visible == (tier != &"low")
		for batch: MeshInstance3D in fittings.batches:
			picked = picked and batch.visible == (tier == &"low")
		u.check(picked and not fittings.batches.is_empty(), "M%d tier %s" % [station, tier])
	var counts: Array[int] = [13, 6, 9, 4, 9]
	var baked: Array[int] = [9, 0, 3, 0, 3]
	u.check(fittings.baked_displays == baked[station - 1], "M%d single-surface exhibits" % station)
	u.check(fittings.batches.size() + fittings.baked_displays == counts[station - 1], "M%d display groups" % station)
	_visits[station]["baked"] = fittings.baked_displays
	player.camera.make_current()
	game._set_gameplay_hud_visible(true)
	rig.queue_free()
	await u.frames(2)


func _display(item: Area3D) -> Node3D:
	for path: NodePath in [
		^"Pad/Meridian",
		^"Model/SignalCase",
		^"Model/Votive",
		^"Model/CopperWard",
	]:
		if item.has_node(path):
			return item.get_node(path) as Node3D
	return null


func _visible_parts(node: Node3D) -> int:
	var active: int = 0
	for piece: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		if piece.is_visible_in_tree():
			active += piece.mesh.get_surface_count()
	return active


func _detail(actor: Area3D, label: String, station: int, low: bool) -> void:
	var piece: Node3D = _display(actor)
	var live: Array[Node3D] = [piece]
	var old: Array[Node3D] = []
	var batcher: Node = load("res://game/greyline/quality/display_batches.gd").new()
	var dial: bool = piece.name == &"Meridian"
	var pivot: Node3D = actor.get_node("Pad/WeaponAnchor" if dial else "Model")
	var target: Vector3 = pivot.global_position
	var offset: Vector3
	var original: Node3D
	if dial:
		var current: Node3D = pivot.get_child(0)
		original = actor.weapon_scene.instantiate()
		original.transform = current.transform
		pivot.add_child(original)
		if station == 1:
			var coat: Material = _former_glass
			if coat == null:
				coat = level.get_node("FieldRelics").projection
			for source: MeshInstance3D in original.find_children(
					"*",
					"MeshInstance3D",
					true,
					false
			):
				source.material_override = coat
				source.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if low:
				batcher._merge(original, coat)
			live.clear()
		else:
			old.append(actor.get_node("Pad/Model"))
		live.append(current)
		old.append(original)
		offset = Vector3(1.53, 0.53, 0.69)
		target.y -= 0.13
	elif piece.name == &"CopperWard":
		for path: NodePath in [^"Model/PlateA", ^"Model/PlateB", ^"Model/PlateC"]:
			old.append(actor.get_node(path))
		offset = Vector3(0.49, 0.27, 1.05)
	else:
		var inherited: Node3D = actor.get_node("Model/Model")
		old.append(inherited)
		if low and piece.name == &"SignalCase":
			batcher._merge(inherited)
		(
				offset
		) = Vector3(0.18, 0.21, 0.51) if piece.name == &"SignalCase" else Vector3(0.38, 0.27, 0.67)
	for source: MeshInstance3D in batcher.sources:
		source.hide()
	_lens.look_at_from_position(target + pivot.global_basis * offset, target)
	_lens.fov = 43.0
	_lens.reset_physics_interpolation()
	_lens.force_update_transform()
	await process_frame
	var camera: Transform3D = _lens.global_transform
	var pose: Transform3D = pivot.global_transform
	var before: Image = _swap(live, old)
	var calls: int = _draw_calls()
	var budget: Vector2i = _draw_profile()
	var blank: Image = _swap(old, [])
	var after: Image = _swap([], live)
	var extra: int = _draw_calls() - calls
	var cost: Vector2i = _draw_profile() - budget
	u.check(
			camera.is_equal_approx(_lens.global_transform)
			and pose.is_equal_approx(pivot.global_transform),
			label + " frozen transform"
	)
	u.check(extra <= 0, label + " original draw budget %d" % extra)
	var coverage: Array = _coverage(blank, after)
	var reference: Array = _coverage(blank, before)
	u.check(coverage[0] > 120 and reference[0] > 120, label + " visible from play space")
	_pictures[label] = {
		"before": reference,
		"after": coverage,
		"extra": extra,
		"faces": cost.x,
		"shadows": cost.y,
	}
	if _save_pairs:
		before.save_jpg(u.out_dir.path_join(label + "_before.jpg"), 0.97)
		after.save_jpg(u.out_dir.path_join(label + "_after.jpg"), 0.97)
	for source: MeshInstance3D in batcher.sources:
		source.show()
	for batch: MeshInstance3D in batcher.batches:
		batch.free()
	batcher.free()
	if original != null:
		original.free()


func _swap(disable: Array[Node3D], enable: Array[Node3D]) -> Image:
	for node in disable:
		node.hide()
	for node in enable:
		node.show()
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)
	return root.get_texture().get_image()


func _coverage(blank: Image, visible: Image) -> Array:
	var n: int = 0
	var total: float = 0.0
	var square: float = 0.0
	for y in range(0, blank.get_height(), 2):
		for x in range(0, blank.get_width(), 2):
			var c: Color = visible.get_pixel(x, y)
			var d: Color = blank.get_pixel(x, y) - c
			if absf(d.r) + absf(d.g) + absf(d.b) < 0.111:
				continue
			var intensity: float = c.get_luminance()
			total += intensity
			square += intensity * intensity
			n += 1
	var mean: float = total / maxi(1, n)
	return [n, mean, sqrt(maxf(square / maxi(1, n) - mean * mean, 0.0))]
