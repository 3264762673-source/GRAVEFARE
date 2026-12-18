extends "res://tests/seven/keeper_strike.gd"
## The same six positions as the close-range strike test. The clasp is the
## first closed assembly on either side of the insignia. Its foot must
## touch the actual arch at both extremes of each motion.
## Pass images=on and optionally baseline=res://.../BeforeCrests/ for pairs.

const CASTINGS: Array[String] = [
	"Vesper",
	"Furnace",
	"DeadLetter",
	"Haulage",
	"EastTower",
	"Conductor",
]
const SOCKET: NodePath = ^"Model/MantleAnchor/Mantle"
const ROOT: String = "res://assets/client/greyline/keepers/"
const FIT: int = 190
const TRIM := { "Vesper": 158, "Furnace": 114, "DeadLetter": 140, "Haulage": 4 }
const PRIOR: int = 120
const POSES := {
	"base": Vector3.ZERO,
	"brace": Vector3(-0.28, 0.0, -0.35),
	"rush": Vector3(-0.19, 0.0, -0.46),
	"open": Vector3(0.33, 0.19, 0.13),
	"rebound": Vector3(0.07, -0.24, -0.13),
	"spent": Vector3(0.08, 0.11, -0.28),
}


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	var tier := StringName(_arg("tier", "medium"))
	game.graphics.apply(tier)
	_record = _arg("images", "off") == "on"
	var count: int = 0
	for station in range(1, 6):
		if not await _arrive(station):
			break
		u.check(game.graphics.tier == tier, "quality retained in chapter %d" % station)
		await _inspect(station - 1)
		count += 1
		if station == 5:
			await _inspect(5)
			count += 1
	u.data["tier"] = tier
	u.check(count == 6, "all six crews")
	game.open_main_menu()
	await u.frames(5)
	u.finish("KEEPER_SADDLE_RESULT")


func _inspect(index: int) -> void:
	var title: String = CASTINGS[index]
	_aim = Vector3.FORWARD
	if index == 3:
		_aim = Vector3(3.6, 0, 3).normalized()
	elif index >= 4:
		_aim = Vector3(4.4 if index == 4 else -4.4, 0, -1.8).normalized()
	(
			_guard
	) = mission._spawn_enemy(player.global_position + _aim * 4.7, &"elite", SEGMENTS[index], false)
	_guard.set_physics_process(false)
	_range_to_actor(4.7)
	await u.frames(4)
	_hurt()
	await u.frames(8)
	var mantle: MeshInstance3D = _guard.get_node(SOCKET)
	var seal: MeshInstance3D = mantle.get_node("Insignia")
	var model := seal.mesh as ArrayMesh
	var metal: ShaderMaterial = seal.material_override
	u.check(model.resource_path == ROOT + title + ".tres", title + " station")
	u.check(model.get_surface_count() == 1 and seal.cast_shadow == 0, title + " single pass")
	u.check(model.surface_get_array_index_len(0) <= 9000, title + " phone budget")
	u.check(_guard.get_node("HeadHitbox").is_in_group(&"weakpoint"), title + " mask")
	u.check(
			seal.transform == Transform3D.IDENTITY and seal.is_visible_in_tree(),
			title + " mounting"
	)
	var old: ArrayMesh
	var folder: String = _arg("baseline", "")
	if not folder.is_empty():
		old = load(folder.path_join(title + ".tres")) as ArrayMesh
		u.check(old != null and old != model, title + " independent reference")
		if old:
			_compare_marks(old, model, title)
	var frames: Array[TriangleMesh] = _supports(mantle.mesh)
	_both_feet(title, model, frames)
	for nearby: bool in [false, true]:
		var label: String = TITLES[index] + ("_ready" if nearby else "_out")
		if nearby:
			_range_to_actor(2.1)
			await u.frames(12)
			u.check(player.weapons.fire_execution_target() == _guard, title + " prompt available")
		u.check(_guard.is_executable() and _bar.visible, label + " accurate state")
		if DisplayServer.get_name() != "headless":
			await _take_pair(seal, model, old, label)
	u.check(model == seal.mesh and seal.material_override == metal, title + " restored")
	_guard.queue_free()
	await u.frames(5)


func _compare_marks(old: ArrayMesh, model: ArrayMesh, title: String) -> void:
	var prior: Array = old.surface_get_arrays(0)
	var now: Array = model.surface_get_arrays(0)
	var fr: PackedInt32Array = prior[Mesh.ARRAY_INDEX]
	var to: PackedInt32Array = now[Mesh.ARRAY_INDEX]
	var parts: int = FIT + int(TRIM.get(title, 0))
	var same: bool = to.size() == fr.size() + 6 * (parts - PRIOR)
	# The two emblems have equal index counts, even where the pennants,
	# flues or lengths of chain differ between left and right.
	for side in 2:
		var a: int = (fr.size() >> 1) * side + PRIOR * 3
		var b: int = (to.size() >> 1) * side + parts * 3
		for i in (fr.size() >> 1) - PRIOR * 3:
			var j: int = fr[a + i]
			var k: int = to[b + i]
			for layer: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV]:
				same = same and prior[layer][j] == now[layer][k]
	u.check(same, title + " unchanged forward casting and motion groups")


func _pose(p: Vector3, hinge: Vector3, weight: float) -> Vector3:
	# Match shell_hinge.gdshaderinc, including the mirrored horizontal fan.
	var side: float = signf(p.x)
	var pivot := Vector3(0.39 * side, 0.24, 0.05)
	var fan: float = -(side * hinge.x + hinge.y) * weight
	var q: Vector3 = (p - pivot).rotated(Vector3.BACK, fan)
	return pivot + q.rotated(Vector3.RIGHT, hinge.z * weight)


func _supports(arch: Mesh) -> Array[TriangleMesh]:
	var data: Array = arch.surface_get_arrays(0)
	var rest: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var result: Array[TriangleMesh] = []
	for label: String in POSES:
		var points: PackedVector3Array = rest.duplicate()
		for i in points.size():
			points[i] = _pose(rest[i], POSES[label], uv[i].y)
		var tris := PackedVector3Array()
		for i in indices:
			tris.append(points[i])
		var shell := TriangleMesh.new()
		u.check(shell.create_from_faces(tris), "arch in pose " + label)
		result.append(shell)
	return result


func _both_feet(title: String, model: Mesh, frames: Array[TriangleMesh]) -> void:
	var faces: PackedVector3Array = model.get_faces()
	for side in 2:
		var start: int = side * (faces.size() >> 1)
		var frame: int = 0
		for label: String in POSES:
			var host: TriangleMesh = frames[frame]
			var attached: bool = false
			for j in range(start, start + 108 * 3, 3):
				var a: Vector3 = _pose(faces[j], POSES[label], 1.0)
				var b: Vector3 = _pose(faces[j + 1], POSES[label], 1.0)
				var c: Vector3 = _pose(faces[j + 2], POSES[label], 1.0)
				attached = (
						not host.intersect_segment(a, b).is_empty()
						or not host.intersect_segment(b, c).is_empty()
						or not host.intersect_segment(c, a).is_empty()
				)
				if attached:
					break
			u.check(attached, "%s foot %d %s" % [title, side, label])
			frame += 1


func _take_pair(seal: MeshInstance3D, model: Mesh, old: Mesh, label: String) -> void:
	# Render the pair in the same active frame. Pausing the tree dismisses
	# the live encounter strip through the usual interruption signal.
	var samples: Array[Image] = []
	var costs: Array[Vector2i] = []
	seal.hide()
	RenderingServer.force_draw(false)
	var quiet: Vector2i = _meter_reading()
	for item: Mesh in [old, model]:
		if item:
			seal.mesh = item
			seal.show()
		RenderingServer.force_draw(false)
		costs.append(_meter_reading() - quiet)
		samples.append(root.get_texture().get_image())
	u.check(
			costs[1].x == 1 and costs[1].y * 3 == model.surface_get_array_index_len(0),
			label + " one draw"
	)
	u.check(_bar.is_visible_in_tree(), label + " encounter active after both samples")
	if old:
		u.check(costs[0].x == costs[1].x, label + " original draws")
	if _record:
		var path: String = u.out_dir.path_join(label)
		var suffix: String = "_old.png" if old else "_off.png"
		u.check(samples[0].save_png(path + suffix) == OK, label + " baseline")
		u.check(samples[1].save_png(path + ".png") == OK, label + " revision")
	var count: int = 0
	for y in range(0, samples[0].get_height(), 2):
		for x in range(0, samples[0].get_width(), 2):
			var d: Color = samples[0].get_pixel(x, y) - samples[1].get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.072:
				count += 1
	u.check(count > 4, label + " visible fitting")
	u.data[label] = { "costs": str(costs), "samples": count }
	await process_frame


func _meter_reading() -> Vector2i:
	var mode: int = Viewport.RENDER_INFO_TYPE_VISIBLE
	return Vector2i(
			root.get_render_info(mode, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			root.get_render_info(mode, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	)
