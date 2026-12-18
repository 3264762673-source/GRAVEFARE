extends "res://tests/seven/keeper.gd"
## Compare frozen frames in the shipped halls. Cart contact is measured
## against the actual upper rail triangles, including the sharp turns.

const SUBJECTS: Array[StringName] = [&"xeno", &"elite", &"spitter", &"bloater", &"elite"]
const STRIDES: Array[StringName] = [&"chase", &"walk", &"walk", &"run", &"walk"]
const FRAMES: Array[String] = ["stone", "incline", "yard", "registry", "dawn"]
const TREAD: float = 0.42

var _save_pairs: bool
var _lens: Camera3D
var _poses: Dictionary = {}
var _rolling: Dictionary = {}
var _comparisons: Dictionary = {}
var _side_view: int = 0


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Rendered viewport required for MultiMesh poses and shadow comparisons.")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	_save_pairs = OS.get_cmdline_user_args().has("images")
	u.data["tier"] = game.graphics.tier
	for station in range(1, 6):
		if not await _arrive(station):
			break
		await _inspect_station(station)
	u.check(_poses.size() == 5, "five actual enemy rigs")
	u.check(_rolling.size() == 2, "both railways sampled")
	u.data["poses"] = _poses
	u.data["cart"] = _rolling
	u.data["comparisons"] = _comparisons
	game.open_main_menu()
	await u.frames(4)
	u.finish("ROLLING_CONTACT_RESULT")


func _inspect_station(station: int) -> void:
	var rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(rig)
	_lens = rig.get_node("Camera")
	_lens.make_current()
	game._set_gameplay_hud_visible(false)
	var mark: Vector3 = player.global_position + Vector3(0, 0, -4.7)
	match station:
		1:
			mark = Vector3(30.0, 0.0, 35.0)
		2:
			# Centre of EntryRampDown, at half height.
			mark = Vector3(20.0, 1.0, 41.3)
		4:
			mark = player.global_position + Vector3(3.6, 0.0, 3.0)
		5:
			mark = player.global_position + Vector3(4.4, 0.0, -1.8)
	await _on_foot(station - 1, mark)
	if station == 3 or station == 5:
		await _on_rails(station)
	paused = false
	player.camera.make_current()
	game._set_gameplay_hud_visible(true)
	rig.queue_free()
	await u.frames(2)


func _on_foot(index: int, mark: Vector3) -> void:
	var tag: String = FRAMES[index]
	var actor: Node3D = mission._spawn_enemy(mark, SUBJECTS[index], SEGMENTS[index], false)
	actor.set_physics_process(false)
	var aim: Vector3 = mark + Vector3(-1.15, 2.0, 3.22)
	if index >= 3:
		aim = mark + Vector3(-2.48, 1.94, -1.04)
	_lens.fov = 41.0
	_lens.look_at_from_position(aim, mark + Vector3.UP * 0.30)
	_lens.reset_physics_interpolation()
	actor.look_at(Vector3(aim.x, mark.y, aim.z))
	actor.reset_physics_interpolation()
	await u.frames(3)
	paused = true
	var shadow: MeshInstance3D = actor.get_node("Contact")
	var anim: AnimationPlayer = actor.get_node("Model/AnimationPlayer")
	var mat: ShaderMaterial = shadow.material_override
	var action: StringName = STRIDES[index]
	u.check(anim.has_animation(action), tag + " available stride")
	u.check(shadow._left_ankle >= 0 and shadow._right_ankle >= 0, tag + " ankle joints")
	var labels: Array[String] = []
	var first: Vector4
	var first_heel: Vector4
	var toe_motion: float = 0.0
	var heel_motion: float = 0.0
	var roll: float = 0.0
	var planted: float = INF
	var synced: bool = true
	var length: float = anim.get_animation(action).length
	for tick in range(12):
		anim.play(action)
		anim.seek(length * tick / 12.0, true)
		anim.pause()
		await u.frames(2)
		var toe: Vector4 = shadow._last
		var heel: Vector4 = shadow._last_heels
		var front: Vector2 = shadow._last_lift
		var rear: Vector2 = shadow._last_roll
		if tick == 0:
			first = toe
			first_heel = heel
		toe_motion = maxf(toe_motion, first.distance_to(toe))
		heel_motion = maxf(heel_motion, first_heel.distance_to(heel))
		roll = maxf(roll, front.distance_to(rear))
		planted = minf(planted, minf(absf(front.x), absf(front.y)))
		synced = synced and toe.is_equal_approx(mat.get_shader_parameter(&"feet"))
		synced = synced and heel.is_equal_approx(mat.get_shader_parameter(&"heels"))
		synced = synced and front.is_equal_approx(mat.get_shader_parameter(&"height"))
		synced = synced and rear.is_equal_approx(mat.get_shader_parameter(&"heel_height"))
		if tick in [2, 7]:
			var label: String = "%s_%d" % [tag, tick]
			var samples: int = await _compare_pair(shadow, label)
			if samples > 10:
				labels.append(label)
	u.check(toe_motion > 0.10 and heel_motion > 0.10, tag + " both endpoints follow the stride")
	u.check(roll > 0.01 and planted < 0.14, tag + " distinct heel lift and toe planting")
	u.check(synced, tag + " skin and material agree")
	u.check(labels.size() == 2, tag + " both moving steps darken the floor")
	_poses[tag] = {
		"sole": toe_motion,
		"heel": heel_motion,
		"angle_lift": roll,
		"nearest": planted,
		"frames": labels,
	}
	if index == 0:
		# No receiver remains within the volume one metre above the pavement.
		actor.get_node("Model").hide()
		shadow.position.y += 1.0
		var stray: int = await _compare_pair(shadow, "clearance", false)
		u.check(stray == 0, "no floating stain on the storey below")
	actor.queue_free()
	paused = false
	await u.frames(3)


func _compare_pair(part: GeometryInstance3D, label: String, keep: bool = true) -> int:
	await process_frame
	var camera: Transform3D = _lens.global_transform
	var pose: Transform3D = part.global_transform
	part.hide()
	RenderingServer.force_draw(false)
	var clear: Image = root.get_texture().get_image()
	var calls: int = _draw_calls()
	part.show()
	RenderingServer.force_draw(false)
	var solid: Image = root.get_texture().get_image()
	var extra: int = _draw_calls() - calls
	u.check(extra >= 0 and extra <= 1, label + " one draw at most")
	u.check(camera.is_equal_approx(_lens.global_transform), label + " camera stable")
	u.check(pose.is_equal_approx(part.global_transform), label + " same support transform")
	var changes: int = 0
	var brightened: int = 0
	var strongest: float = 0.0
	for y in range(0, solid.get_height(), 2):
		for x in range(0, solid.get_width(), 2):
			var drop: float = clear.get_pixel(x, y).g - solid.get_pixel(x, y).g
			changes += int(drop > 0.012)
			brightened += int(drop < -0.012)
			strongest = maxf(strongest, drop)
	u.check(brightened == 0, label + " no new highlight")
	(
			_comparisons[label]
	) = { "dark": changes, "bright": brightened, "drop": strongest, "calls": extra }
	if keep and _save_pairs:
		u.check(clear.save_jpg(u.out_dir.path_join(label + "_off.jpg"), 0.96) == OK, label + " off")
		u.check(solid.save_jpg(u.out_dir.path_join(label + "_on.jpg"), 0.96) == OK, label + " on")
	return changes


func _draw_calls() -> int:
	return root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	)


func _on_rails(station: int) -> void:
	var cart: AnimatableBody3D = level.get_node("Track/Cart")
	var gear: Node3D = cart.get_node("RunningGear")
	var drums: MultiMeshInstance3D = gear.get_node("Drums")
	var shadow: MeshInstance3D = gear.get_node("TrackContact")
	var old: Node3D = cart.get_node("Wheels")
	var title: String = "M%d" % station
	var donor: Node3D = load("res://game/d54/common/TransportCart.tscn").instantiate()
	_check_roof(cart, donor, title)
	var batch: MultiMesh = drums.multimesh
	u.check(batch.resource_local_to_scene and batch.instance_count == 8, title + " eight drums")
	u.check(not old.is_visible_in_tree() and drums.is_visible_in_tree(), title + " replacement")
	u.check(gear.find_children("*", "CollisionObject3D", true, false).is_empty(), title + " visual")
	var triangles: int = roundi(batch.mesh.get_faces().size() * batch.instance_count / 3.0)
	u.check(triangles > 0 and triangles <= 6560, title + " tread budget")
	var rails: MeshInstance3D = level.get_node("Track/Bed/Rails")
	var tops: PackedVector3Array = _crowns(rails)
	u.check(tops.size() > 100, title + " baked steel rail crowns")
	var marks: Array[float] = [5.0, 42.0, 58.5, 92.5]
	if station == 5:
		marks = [13.0, 37.0, 42.0, 49.0, 6.0, 26.0, 21.0, 31.0]
		tops.append_array(_bridge_crowns())
	var saved_calls: int = 0
	var hits: int = 0
	for spot in marks.size():
		cart.halt()
		cart.snap_to(marks[spot])
		await u.frames(3)
		paused = true
		var tag: String = "%s_rail%d" % [title, spot]
		var rolling: bool = true
		var turn := Basis(Vector3.RIGHT, -cart.progress_m / TREAD)
		for wheel in batch.instance_count:
			var pivot: Transform3D = batch.get_instance_transform(wheel)
			var base := Basis(Vector3.UP, -PI * 0.5 if wheel < 4 else PI * 0.5)
			var prior: Node3D = old.get_node("W%d" % wheel)
			rolling = rolling and (turn * base).is_equal_approx(pivot.basis)
			(
					rolling
			) = (
					rolling
					and drums.to_global(pivot.origin).distance_to(prior.global_position) < 0.0002
			)
		u.check(rolling, tag + " axle position and roll after a checkpoint snap")
		var loaded: int = _supported(tops, cart.global_transform.affine_inverse(), batch)
		hits += loaded
		u.check(loaded == 8, tag + " every tread crosses the actual rail head")
		if spot in [0, 2, 4, 5]:
			var view := Vector3(-4.4, 0.85, 3.6)
			if spot == 5:
				view = Vector3(-2.24, 0.82, 3.4)
			_lens.fov = 58.0
			_lens.look_at_from_position(
					cart.to_global(view),
					cart.to_global(Vector3(-0.65, 0.22, 0))
			)
			_lens.reset_physics_interpolation()
			var pixels: int = await _compare_pair(shadow, tag)
			if spot == 4:
				# At the approach the boarding ramp completely obscures the wheels.
				u.check(pixels == 0, tag + " ramp blocks wheel shadows")
			else:
				u.check(pixels > 20, tag + " visible wheel contact")
				_compare_frame(cart, donor, tag)
			if spot == 0:
				var after: int = _draw_calls()
				gear.hide()
				old.show()
				RenderingServer.force_draw(false)
				saved_calls = _draw_calls() - after
				old.hide()
				gear.show()
				u.check(saved_calls >= 0, title + " no higher total draw count")
				_lens.look_at_from_position(
						cart.to_global(Vector3(-4.6, 3.32, 4.52)),
						cart.to_global(Vector3(0, 1.05, 0.15))
				)
				_lens.reset_physics_interpolation()
				_lens.force_update_transform()
				await process_frame
				_compare_frame(cart, donor, title + "_deck")
		paused = false
	donor.free()
	cart.restore_state(8.0, true)
	await u.frames(2)
	var initial: Transform3D = batch.get_instance_transform(0)
	var start: float = cart.progress_m
	for frame in 180:
		await physics_frame
		if cart.progress_m - start >= 0.48:
			break
	var travel: float = cart.progress_m - start
	var expected := Basis(Vector3.RIGHT, -travel / TREAD)
	var rolled: Transform3D = batch.get_instance_transform(0)
	u.check(travel > 0.4, title + " natural progress")
	u.check((expected * initial.basis).is_equal_approx(rolled.basis), title + " live rotation")
	_rolling[title] = {
		"travel": travel,
		"supported": hits,
		"saved_calls": saved_calls,
		"triangles": triangles,
	}


func _bridge_crowns() -> PackedVector3Array:
	var bridge: Node3D = level.get_node("Bridge")
	var leaf: Node3D = bridge.get_node("Leaf")
	var tracks: MeshInstance3D = leaf.get_node("RunningRails")
	var tip := Vector3(0.72, 0.22, -9.976)
	u.check(tracks.to_global(tip).y > 9.9, "rail raised with the gate")
	bridge.snap_open()
	u.check(tracks.to_global(tip).distance_to(Vector3(0.72, 0.22, -33.976)) < 0.001, "level tip")
	var tops: PackedVector3Array = _crowns(tracks)
	u.check(tops.size() == 12, "two continuous crowned rails on the moving leaf")
	leaf.snap_open()
	u.check(tracks.to_global(tip).y < -5.9, "rails fall clear with the deck")
	leaf.snap_closed()
	u.check(tracks.is_visible_in_tree() and tracks.cast_shadow == 0, "single bridge fitting")
	return tops


func _crowns(rails: MeshInstance3D) -> PackedVector3Array:
	var vertices: PackedVector3Array = rails.mesh.get_faces()
	var out := PackedVector3Array()
	for i in range(0, vertices.size(), 3):
		var a: Vector3 = rails.to_global(vertices[i])
		var b: Vector3 = rails.to_global(vertices[i + 1])
		var c: Vector3 = rails.to_global(vertices[i + 2])
		if minf(a.y, minf(b.y, c.y)) > 0.219:
			out.append_array(PackedVector3Array([a, b, c]))
	return out


func _supported(tops: PackedVector3Array, inverse: Transform3D, batch: MultiMesh) -> int:
	var local: PackedVector3Array = inverse * tops
	var points: PackedVector3Array = batch.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var count: int = 0
	for wheel in batch.instance_count:
		var sole: Vector4 = _lowest_edge(points, batch.get_instance_transform(wheel))
		for edge in local.size():
			var a: Vector3 = local[edge]
			var b: Vector3 = local[edge - 2 if edge % 3 == 2 else edge + 1]
			if absf(a.z - b.z) < 0.00001:
				continue
			var blend: float = (sole.w - a.z) / (b.z - a.z)
			if blend < 0.0 or blend > 1.0:
				continue
			var at: Vector3 = a.lerp(b, blend)
			if at.x >= sole.x and at.x <= sole.y and absf(at.y - sole.z) < 0.0025:
				count += 1
				break
	return count


## The lowest facet edge shifts slightly along Z as the drum turns.
## Read the seated span and true height from the rolled mesh.
func _lowest_edge(points: PackedVector3Array, pivot: Transform3D) -> Vector4:
	var edge := Vector4(0.0, 0.0, INF, 0.0)
	for point in points:
		var at: Vector3 = pivot * point
		if at.y < edge.z - 0.00001:
			edge = Vector4(at.x, at.x, at.y, at.z)
		elif absf(at.y - edge.z) < 0.00001:
			edge.x = minf(edge.x, at.x)
			edge.y = maxf(edge.y, at.x)
	return edge


## Compare the two upper faces with a detached reference. The original
## collision shapes, floor height and roof line must not move.
func _check_roof(cart: Node3D, donor: Node3D, title: String) -> void:
	var frame: MeshInstance3D = cart.get_node("Chassis")
	var prior_frame: MeshInstance3D = donor.get_node("Chassis")
	u.check(
			frame.cast_shadow == prior_frame.cast_shadow and frame.cast_shadow != 0,
			title + " caster"
	)
	u.check(frame.custom_aabb == AABB(), title + " native mesh bounds")
	var web: PackedVector3Array = frame.transform * frame.mesh.get_faces()
	var top: float = -INF
	var gap: float = INF
	for point in web:
		top = maxf(top, point.y)
	u.check(frame.mesh.get_surface_count() == 1 and web.size() < 7500, title + " single casting")
	for id in ["BodyShape", "CabShape", "CoffinShape"]:
		var body: CollisionShape3D = cart.get_node(id)
		var prior: CollisionShape3D = donor.get_node(id)
		var size: Vector3 = (body.shape as BoxShape3D).size
		var previous: Vector3 = (prior.shape as BoxShape3D).size
		u.check(body.transform == prior.transform and size == previous, title + " " + id)
	for id in ["Cab", "Deck"]:
		var cladding: MeshInstance3D = cart.get_node(id)
		var old: MeshInstance3D = donor.get_node(id)
		var box: AABB = cladding.transform * cladding.get_aabb()
		var prior: AABB = old.transform * old.get_aabb()
		u.check(box.end.is_equal_approx(prior.end), title + " flush top and ends of " + id)
		u.check(box.position.y <= top and box.position.y >= top - 0.002, title + " sealed " + id)
	# Distance to every lower edge in the wheel plane. The narrow centre
	# beam lies behind the wheel and has no tread to obstruct.
	for i in range(0, web.size(), 3):
		var a: Vector3 = web[i]
		var b: Vector3 = web[i + 1]
		var c: Vector3 = web[i + 2]
		if maxf(absf(a.x), maxf(absf(b.x), absf(c.x))) < 0.29:
			continue
		var u0 := Vector2(a.z, a.y)
		var u1 := Vector2(b.z, b.y)
		var u2 := Vector2(c.z, c.y)
		for wheel in 4:
			var at := Vector2((wheel - 1.5) * 1.6, TREAD)
			var p: Vector2 = Geometry2D.get_closest_point_to_segment(at, u0, u1)
			var q: Vector2 = Geometry2D.get_closest_point_to_segment(at, u1, u2)
			var r: Vector2 = Geometry2D.get_closest_point_to_segment(at, u2, u0)
			gap = minf(gap, at.distance_to(p))
			gap = minf(gap, minf(at.distance_to(q), at.distance_to(r)))
	u.check(gap - TREAD > 0.023, title + " room for the flanges at every angle")
	u.data[title + "_arch_mm"] = snappedf((gap - TREAD) * 1000.0, 0.01)


## The lens, rollers, light, deck position and animation time are fixed.
## Restore each visual node before resuming play.
func _compare_frame(cart: Node3D, donor: Node3D, tag: String) -> void:
	var frame: MeshInstance3D = cart.get_node("Chassis")
	var old: MeshInstance3D = donor.get_node("Chassis")
	var cast: Mesh = frame.mesh
	var iron: Material = frame.material_override
	var pose: Transform3D = _lens.global_transform
	var parts: Array[Transform3D] = []
	var names: Array[String] = ["Cab", "Deck"]
	for id in names:
		var body: MeshInstance3D = cart.get_node(id)
		parts.append(body.transform)
		body.transform = donor.get_node(id).transform
		body.reset_physics_interpolation()
		body.force_update_transform()
	frame.mesh = old.mesh
	frame.material_override = old.get_active_material(0)
	RenderingServer.force_draw(false)
	var before_first: int = _draw_calls()
	RenderingServer.force_draw(false)
	var before: Image = root.get_texture().get_image()
	var calls: int = _draw_calls()
	var profile: Vector2i = _draw_profile()
	for i in names.size():
		var body: MeshInstance3D = cart.get_node(names[i])
		body.transform = parts[i]
		body.reset_physics_interpolation()
		body.force_update_transform()
	frame.mesh = cast
	frame.material_override = iron
	RenderingServer.force_draw(false)
	var first_extra: int = _draw_calls() - before_first
	RenderingServer.force_draw(false)
	var after: Image = root.get_texture().get_image()
	var extra: int = _draw_calls() - calls
	var cost: Vector2i = _draw_profile() - profile
	u.check(extra <= 0 and pose == _lens.global_transform, tag + " stable view, no extra draw")
	if tag.ends_with("_rail0"):
		_side_view = hash(after.get_data())
	elif tag.ends_with("_deck"):
		u.check(hash(after.get_data()) != _side_view, tag + " elevated view reached renderer")
	var changed: int = 0
	for y in range(0, after.get_height(), 2):
		for x in range(0, after.get_width(), 2):
			if absf(before.get_pixel(x, y).g - after.get_pixel(x, y).g) > 0.02:
				changed += 1
	u.check(changed > 50, tag + " visible casting")
	u.data[tag + "_casting"] = {
		"extra": extra,
		"changes": changed,
		"first_extra": first_extra,
		"primitives": cost.x,
		"shadows": cost.y,
	}
	if _save_pairs:
		u.check(before.save_jpg(u.out_dir.path_join(tag + "_box.jpg"), 0.96) == OK, tag + " box")
		u.check(after.save_jpg(u.out_dir.path_join(tag + "_cast.jpg"), 0.96) == OK, tag + " cast")


func _draw_profile() -> Vector2i:
	var faces: int = root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME
	)
	var shadows: int = root.get_render_info(
			Viewport.RENDER_INFO_TYPE_SHADOW,
			Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	)
	return Vector2i(faces, shadows)
