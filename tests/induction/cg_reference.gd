extends SceneTree
## CG-GEO. Survey original sets in their own coordinate systems. Detached
## missions never enter the tree, receive input or write a save.
## engine-cli check run --project ... --script .../tests/induction/cg_reference.gd
## --label cg-geo-v001 --fps 30 --resolution 1280x720 -- width=2560
## Use --headless in place of the display flags for coordinates alone.

const CheckUtil = preload("res://tests/doom/check_util.gd")
const SETS: Dictionary[String, String] = {
	"coach": "res://game/greyline/coach/LastSeat.tscn",
	"foundry": "res://game/greyline/foundry/FieldFoundry.tscn",
	"archive": "res://game/greyline/archive/FieldReliquary.tscn",
	"dawn": "res://game/greyline/dawn/FieldDawn.tscn",
	"director": "res://game/greyline/through/ThroughOrders.tscn",
	"bank": "res://game/induction/FrontLine.tscn",
}
const RIG := "Model/Armature/Skeleton3D"
const MARINE := "res://assets/models/V2-MARINE/V2-MARINE.tscn"
const GLOVE := "res://game/seven/harness/HandRig.tscn"
const HEAD := "res://game/seven/helm/Head.tscn"

const TILE := Vector2i(512, 288)
const SCALE := 36.0 / 50.0
const ASPECT := 16.0 / 9.0
const POSE := 3.9

var u := CheckUtil.new(self)
var record: Dictionary = {}
var sources: Dictionary = {}
var gate: SubViewport
var lens: Camera3D
var podium: Node3D
var panel: Image
var frames: Array[Dictionary] = []
var extras: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	seed(54)
	for key: String in SETS:
		var path: String = SETS[key]
		var scene := load(path) as PackedScene
		u.check(scene != null, "Missing source " + path)
		if scene == null:
			continue
		var stage: Node = scene.instantiate()
		sources[path] = FileAccess.get_sha256(path)
		var row: Dictionary = {}
		record[key] = row
		_survey(stage, key, row)
		u.check(not stage.is_inside_tree(), key + " survey remained detached")
		# FrontLine allocates the spray at construction. Its normal _ready
		# parents that mesh. A detached inventory never reaches _ready.
		if key == "bank":
			var spray := stage.get("_plume") as MeshInstance3D
			if is_instance_valid(spray) and not spray.get_parent():
				spray.free()
		stage.free()
	u.data["sets"] = record
	u.data["sources"] = sources
	u.data["units"] = "metres, +Y up, camera -Z. Detached root before runtime or shader motion."
	if u.failures.is_empty():
		if DisplayServer.get_name() == "headless":
			podium = Node3D.new()
			root.add_child(podium)
			var shore := _pose_bank()
			shore.free()
			podium.free()
		else:
			await _plates()
	u.finish("CG_REFERENCE_RESULT")


func _v(p: Vector3) -> Array:
	return [p.x, p.y, p.z]


func _pose(stage: Node, node: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	while node != stage:
		if node is Node3D:
			t = (node as Node3D).transform * t
		node = node.get_parent()
	return t


func _marks(stage: Node, row: Dictionary, paths: Array[String]) -> void:
	var marks: Dictionary = {}
	row["marks"] = marks
	for path: String in paths:
		var node := stage.get_node_or_null(path) as Node3D
		u.check(node != null, stage.name + " lacks " + path)
		if not node:
			continue
		var t := _pose(stage, node)
		var facts: Dictionary = {
			"xyz": _v(t.origin),
			"minus_z": _v(-t.basis.z.normalized()),
			"scale": _v(t.basis.get_scale()),
			"visible_local": node.visible,
		}
		if node is MeshInstance3D and node.mesh:
			var box: AABB = t * node.get_aabb()
			facts["box_min"] = _v(box.position)
			facts["box_max"] = _v(box.end)
			facts["mesh"] = node.mesh.resource_path
			_hash_source(node.mesh.resource_path)
		if not node.scene_file_path.is_empty():
			facts["scene"] = node.scene_file_path
			_hash_source(node.scene_file_path)
		marks[path] = facts


func _survey(stage: Node, key: String, row: Dictionary) -> void:
	match key:
		"coach":
			_marks(
					stage,
					row,
					[
						"Seat0",
						"Seat1",
						"Seat2",
						"Bay0",
						"Saloon",
						"Straphangers",
						"FrontLeft",
						"FrontRight",
						"RearLeft",
						"RearRight",
						"Pane",
						"Bag",
						"Bag/Shoulder",
						"Hand",
						"Seventh",
					]
			)
			var bag := stage.get_node("Bag") as MeshInstance3D
			var glass := stage.get_node("Pane") as MeshInstance3D
			var handle: Vector3 = (
					stage
					.get_script()
					.get_script_constant_map()
					.get("HANDLE_REST", Vector3.ZERO)
			)
			var strap := stage.get_node("Bag/Shoulder") as MeshInstance3D
			var sash: AABB = _pose(stage, strap) * strap.get_aabb()
			row["strap_below_handle_m"] = handle.y - sash.end.y
			row["handle_mark"] = _v(handle)
			row["handle_bag_local"] = _v(bag.transform.affine_inverse() * handle)
			(
					row["rear_door_centre_x"]
			) = (
					0.5
					* (
							stage.get_node("RearLeft").position.x
							+ stage.get_node("RearRight").position.x
					)
			)
			u.check(glass.position.z < bag.position.z, "Bag on interior side")
			u.check(handle.y > bag.position.y, "Handle marked above bag origin")
			u.check(
					stage
					.find_children("*", "MeshInstance3D", true, false)
					.filter(
							func(m: MeshInstance3D) -> bool: return m.mesh == bag.mesh
					)
					.size()
					== 1,
					"One satchel"
			)
		"foundry":
			_marks(stage, row, ["Machines/Valve_high", "Machines/Valve_low", "Machines/Exit"])
			var by_name := RegEx.create_from_string(
					"(?i)train|coach|carriage|window|passenger|seat|boardpoint"
			)
			var candidates: Array[String] = []
			for n in stage.find_children("*", "Node", true, false):
				if by_name.search(str(n.name) + " " + n.scene_file_path) != null:
					candidates.append(str(stage.get_path_to(n)))
			row["naming_clues"] = candidates
			row["instanced_coaches"] = _count(stage, SETS["coach"])
		"archive":
			_marks(
					stage,
					row,
					[
						"Landmark/Statue/ArchiveReader",
						"Machines/RelicCore/Crystal/Cylinder",
						"Machines/CarriedCore/Cylinder",
						"Machines/LiftCar",
						"ArchiveDrive",
						"ArchiveDrive/Wheel",
						"ArchiveDrive/Pinion",
						"ArchiveDrive/Needle",
					]
			)
		"dawn":
			_marks(
					stage,
					row,
					[
						"Generated/Anchors/PlayerSpawn",
						"Interact/WingBrake",
						"Interact/CoreSocket",
						"Interact/BridgeLever",
						"Bridge",
						"DawnMarks/Gallery",
						"DawnMarks/Order52",
						"DawnMarks/Ramp",
						"DawnMarks/WingBend",
						"DawnMarks/EastTurn",
						"Checkpoints/CP_Bridge",
						"Track/Cart",
						"Track/Cart/BoardPoint",
						"Track/Cart/SeatRail/LeftRail",
						"Track/Cart/SeatRail/RightRail",
						"Track/Cart/SeatRail/Step",
						"Track/Cart/SeatRail/RailReply",
						"RailSet",
					]
			)
			var mission: Node = stage.get_node("Mission")
			for value: String in ["bridge_seconds", "assisted_seconds", "board_hold"]:
				row[value] = mission.get(value)
			row["instanced_coaches"] = _count(stage, SETS["coach"])
			_bearing(stage, row)
			var rail := stage.get_node("RailSet") as Node3D
			u.check(
					not rail.visible and not stage.get_node("Track/Cart").is_ancestor_of(rail),
					"Separate cabin frame, not a visible boarding door"
			)
		"director":
			var rig := "Stage/Marine/" + RIG
			_marks(
					stage,
					row,
					[
						"Stage/Marine",
						rig + "/char1",
						rig + "/Helm/Head",
						rig + "/Plate/Chest",
						rig + "/Plate/Pennant",
						rig + "/Harness",
						rig + "/HandAct",
					]
			)
			u.check(_count(stage, HEAD) >= 1, "Separate near helmet in ThroughOrders")
		"bank":
			_marks(
					stage,
					row,
					[
						"Ward",
						"Ward/Model",
						"Finn",
						"Finn/Model",
						"SevenGun",
						"SevenGun/Grip",
						"SevenGun/Support",
						"SevenGun/Muzzle",
						"Rifle",
						"KnockStudy/Wrist/Palm",
					]
			)
			for actor: String in ["Ward", "Finn"]:
				var n := stage.get_node(actor) as Node3D
				row[actor + "_marine_wrapper"] = n.scene_file_path == MARINE
				row[actor + "_head_fittings"] = _count(n, HEAD)
				var rig := n.get_node(RIG) as Skeleton3D
				row[actor + "_bones"] = rig.get_bone_count()
				var model := n.get_node("Model") as Node3D
				u.check(model.basis.determinant() > 0.0, actor + " not mirrored")
				_hash_source(model.scene_file_path)
			u.check(
					stage.get_node("KnockStudy/Wrist/Palm").scene_file_path == GLOVE,
					"Production glove"
			)


func _count(stage: Node, scene: String) -> int:
	var total: int = 0
	for n: Node in stage.find_children("*", "Node", true, false):
		if n.scene_file_path == scene:
			total += 1
	return total


func _bearing(stage: Node, row: Dictionary) -> void:
	var mark := _pose(stage, stage.get_node("DawnMarks/Order52"))
	var lever := _pose(stage, stage.get_node("Interact/BridgeLever"))
	var board := _pose(stage, stage.get_node("Track/Cart/BoardPoint"))
	var target := board.origin - mark.origin
	var ahead := lever.origin - mark.origin
	target.y = 0.0
	ahead.y = 0.0
	row["from_order52"] = {
		"target": "BoardPoint, no visibility claim",
		"flat_distance_m": target.length(),
		"lever_distance_m": ahead.length(),
		"mark_yaw_deg": rad_to_deg(mark.basis.get_euler().y),
		"left_from_lever_aim_deg": rad_to_deg(ahead.signed_angle_to(target, Vector3.UP)),
		"left_from_marker_deg": rad_to_deg((-mark.basis.z).signed_angle_to(target, Vector3.UP)),
	}


func _plates() -> void:
	var width: int = 1920
	for option: String in OS.get_cmdline_user_args():
		if option.begins_with("width="):
			width = option.get_slice("=", 1).to_int()
	u.check(width >= 1280 and width <= 4096 and width % 16 == 0, "16:9 inspection dimensions")
	if not u.failures.is_empty():
		return
	panel = Image.create(TILE.x * 4, TILE.y * 4, false, Image.FORMAT_RGB8)
	gate = SubViewport.new()
	gate.own_world_3d = true
	gate.size = Vector2i(width, roundi(width / ASPECT))
	gate.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	gate.msaa_3d = Viewport.MSAA_4X
	root.add_child(gate)
	podium = Node3D.new()
	gate.add_child(podium)
	var studio := WorldEnvironment.new()
	var bg := Environment.new()
	bg.background_mode = Environment.BG_COLOR
	bg.background_color = Color("747474")
	bg.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	bg.ambient_light_color = Color.WHITE
	bg.ambient_light_energy = 0.65
	# Give polished metals a neutral horizon without changing the flat
	# background or touching an authored material.
	var bounce := ProceduralSkyMaterial.new()
	bounce.sky_top_color = Color("dddddd")
	bounce.sky_horizon_color = Color("757575")
	bounce.ground_bottom_color = Color("292929")
	bounce.ground_horizon_color = Color("505050")
	bg.sky = Sky.new()
	bg.sky.sky_material = bounce
	bg.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	studio.environment = bg
	gate.add_child(studio)
	lens = Camera3D.new()
	lens.keep_aspect = Camera3D.KEEP_WIDTH
	lens.fov = rad_to_deg(2.0 * atan(SCALE * 0.5))
	lens.near = 0.01
	gate.add_child(lens)
	lens.make_current()
	for turn: Vector3 in [Vector3(-31, -37, 0), Vector3(-17, 140, 0)]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = turn
		sun.light_energy = 1.45 if turn.y < 0.0 else 0.75
		lens.add_child(sun)
	(
			u.data["plate_spec"]
	) = {
		"width": width,
		"height": gate.size.y,
		"gate_mm": [36, 20.25],
		"lens_mm": 50,
		"horizontal_fov": lens.fov,
		"ticks": 10,
		"ruler_plane": "through aim, normal parallel to lens axis",
		"renderer": RenderingServer.get_current_rendering_method(),
	}
	await _bank()
	await _helmet()
	await _coach()
	await _archive()
	u.check(frames.size() == 16, "All 16 original reference views")
	u.check(panel.save_png(u.out_dir.path_join("overview.png")) == OK, "Overview")
	u.data["frames"] = frames
	u.check(extras.size() == 2, "Two supplementary gun angles")
	u.data["extra_views"] = extras
	gate.free()
	await process_frame


func _sample(chart: Node3D, pos: Vector3, size: Vector3, paint: Color, metal: float = -1.0) -> void:
	var stamp := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = paint
	if metal < 0.0:
		var box := BoxMesh.new()
		box.size = size
		stamp.mesh = box
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		var sphere := SphereMesh.new()
		sphere.radius = size.x * 0.5
		sphere.height = size.x
		stamp.mesh = sphere
		mat.metallic = metal
		mat.roughness = 0.065 if metal > 0.0 else 0.93
	stamp.material_override = mat
	stamp.position = pos
	chart.add_child(stamp)


# Only the new left-hand grip view fills the right margin with the bracer
# and the shoulder. Keep the physical targets in the exact focal plane
# between the left ruler and muzzle. Preserve every other plate registration.
func _patch_column(id: String) -> float:
	return -0.56 if id == "SevenGun_grip" else 0.735


func _chart(d: float, h: float, ruler: float, id: String) -> Node3D:
	var chart := Node3D.new()
	lens.add_child(chart)
	chart.position.z = -d
	var edge := h * 0.735
	var reference := h * _patch_column(id)
	_sample(chart, Vector3(-edge, 0, 0), Vector3(0.004 * h, ruler, 0.0002 * h), Color.WHITE)
	for tick in 11:
		var length := h * (0.048 if tick % 5 == 0 else 0.025)
		_sample(
				chart,
				Vector3(-edge + 0.5 * length, ruler * (tick * 0.1 - 0.5), 0),
				Vector3(length, h * 0.003, h * 0.00025),
				Color.WHITE
		)
	for k in 3:
		_sample(
				chart,
				Vector3(reference, h * (0.24 - 0.065 * k), 0),
				Vector3(h * 0.135, h * 0.065, h * 0.0002),
				[Color.WHITE, Color("767676"), Color("121212")][k]
		)
	for n in 2:
		_sample(
				chart,
				Vector3(reference, h * (0.008 - 0.155 * n), 0),
				Vector3.ONE * h * 0.126,
				Color("ededed") if n == 0 else Color("838383"),
				1.0 if n == 0 else 0.0
		)
	return chart


func _shoot(
		id: String,
		centre: Vector3,
		side: Vector3,
		height: float,
		ruler: float,
		supplementary: bool = false
) -> void:
	var d := height * ASPECT / SCALE
	lens.global_position = centre + side.normalized() * d
	lens.look_at(centre)
	var chart := _chart(d, height, ruler, id)
	await process_frame
	await RenderingServer.frame_post_draw
	await process_frame
	await RenderingServer.frame_post_draw
	var top := lens.unproject_position(chart.to_global(Vector3(-height * 0.735, 0.5 * ruler, 0)))
	var base := lens.unproject_position(chart.to_global(Vector3(-height * 0.735, -0.5 * ruler, 0)))
	var pixels := top.distance_to(base)
	u.check(
			absf(pixels - ruler * gate.size.y / height) < 0.05,
			id + " ruler projects in focus plane"
	)
	var image := gate.get_texture().get_image()
	_readback(id, image)
	var path := u.out_dir.path_join(id + ".png")
	u.check(image.get_size() == gate.size and image.save_png(path) == OK, id + " full plate")
	var slot := frames.size()
	var catalog := extras if supplementary else frames
	catalog.append(
			{
				"name": id,
				"eye": _v(lens.global_position),
				"aim": _v(centre),
				"plane_h_m": height,
				"ruler_m": ruler,
				"ruler_px": pixels,
				"sha256": FileAccess.get_sha256(path),
			}
	)
	if supplementary:
		chart.free()
		return
	image.convert(Image.FORMAT_RGB8)
	image.resize(TILE.x, TILE.y, Image.INTERPOLATE_LANCZOS)
	panel.blit_rect(
			image,
			Rect2i(Vector2i.ZERO, TILE),
			Vector2i(slot % 4, floori(slot * 0.25)) * TILE
	)
	chart.free()


func _only(stage: Node3D, names: Array[String]) -> void:
	for n in stage.get_children():
		if n is Node3D:
			n.visible = String(n.name) in names


func _pose_bank() -> Node3D:
	var shore: Node3D = load(SETS["bank"]).instantiate()
	podium.add_child(shore)
	shore.call(&"sample", POSE, false, shore.call(&"crane", POSE))
	var casts: Dictionary = {}
	for actor: String in ["Ward", "Finn"]:
		var weapon := "SevenGun" if actor == "Ward" else "Rifle"
		casts[actor] = _details(shore.get_node(actor) as Node3D, shore.get_node(weapon) as Node3D)
	u.data["pose_at_3_90_s"] = casts
	return shore


func _bank() -> void:
	var shore := _pose_bank()
	for id: String in ["Ward", "Finn"]:
		var prop := "SevenGun" if id == "Ward" else "Rifle"
		var body := shore.get_node(id) as Node3D
		var gun := shore.get_node(prop) as Node3D
		_only(shore, [id, prop])
		var axes := body.global_basis.orthonormalized()
		var look := body.global_position + Vector3.UP * 1.08
		await _shoot(id + "_front", look, -axes.z, 2.72, 1.0)
		if id == "Ward":
			await _shoot("Ward_back", look, axes.z, 2.72, 1.0)
			await _shoot("Ward_left", look, -axes.x, 2.72, 1.0)
			await _shoot("Ward_right", look, axes.x, 2.72, 1.0)
			await _shoot("Ward_three_quarter", look, axes.x - axes.z, 2.72, 1.0)
			var grip := gun.get_node("Grip") as Node3D
			var support := gun.get_node("Support") as Node3D
			(
					await _shoot(
							"SevenGun_grip",
							grip.global_position.lerp(support.global_position, 0.45),
							gun.global_basis * Vector3(-1, -0.28, -0.40),
							1.18,
							0.5
					)
			)
			# Keep the underside of the actual two-handed pose and its isolated
			# weapon separate from the main sixteen-frame review panel.
			var midpoint := grip.global_position.lerp(support.global_position, 0.42)
			(
					await _shoot(
							"SevenGun_below",
							midpoint,
							gun.global_basis * Vector3(0.62, -1.52, -1.0),
							1.19,
							0.5,
							true
					)
			)
			_only(shore, [prop])
			(
					await _shoot(
							"SevenGun_only",
							midpoint,
							gun.global_basis * Vector3(1.0, 0.095, -0.07),
							0.90,
							0.5,
							true
					)
			)
	shore.call(&"sample", 53.680, false, Transform3D.IDENTITY)
	_only(shore, ["KnockStudy"])
	var study := shore.get_node("KnockStudy") as Node3D
	u.check(study.get_node("Wrist/Palm/Glove").is_visible_in_tree(), "Visible sampled glove")
	_only(study, ["Wrist"])
	(
			await _shoot(
					"KnockStudy_glove",
					study.to_global(Vector3(-0.083, 0.095, 0.024)),
					study.global_basis * Vector3(0.54, 0.22, 0.52),
					0.455,
					0.2
			)
	)
	shore.free()


func _helmet() -> void:
	var orders: Node3D = load(SETS["director"]).instantiate()
	var marine := orders.get_node("Stage/Marine") as Node3D
	var bones := marine.get_node(RIG) as Skeleton3D
	var fitting := bones.get_node("Helm/Head") as Node3D
	var bind := (
			_pose(orders, bones)
			* bones.get_bone_global_rest(bones.find_bone("Head"))
			* fitting.transform
	)
	var forward := -_pose(orders, marine).basis.z
	fitting.get_parent().remove_child(fitting)
	orders.free()
	podium.add_child(fitting)
	fitting.transform = bind
	var enamel := fitting.get_node("Enamel") as MeshInstance3D
	var bounds := enamel.global_transform * enamel.get_aabb()
	u.data["near_helmet_bind_box"] = [_v(bounds.position), _v(bounds.end)]
	(
			await _shoot(
					"Stage_helmet",
					bounds.get_center(),
					forward + Vector3(0.4, 0.1, 0),
					bounds.size.y * 1.63,
					0.20
			)
	)
	fitting.free()


func _coach() -> void:
	var coach: Node3D = load(SETS["coach"]).instantiate()
	podium.add_child(coach)
	for name in ["Bag", "Seat0", "Bay0", "RearLeft"]:
		var piece := coach.get_node(name) as MeshInstance3D
		var centre := piece.to_global(piece.get_aabb().get_center())
		var dir := Vector3(0.30, 0.19, 1)
		var height := 0.59
		var ruler := 0.2
		var parts: Array[String] = [name]
		match name:
			"Seat0":
				height = 1.50
				ruler = 1.0
			"Bay0":
				height = 3.10
				dir = Vector3.BACK
				ruler = 1.0
			"RearLeft":
				parts.append("RearRight")
				centre.x = 3.17
				height = 2.68
				dir = Vector3.BACK
				ruler = 1.0
		_only(coach, parts)
		var eye := centre + dir.normalized() * height * ASPECT / SCALE
		for tag in ["Saloon", "Bag/Shoulder", "Seat0", "Straphangers"]:
			var mat := (coach.get_node(tag) as MeshInstance3D).material_override as ShaderMaterial
			mat.set_shader_parameter(&"mount", coach.global_transform.affine_inverse())
			mat.set_shader_parameter(&"eye", coach.to_local(eye))
			mat.set_shader_parameter(&"current", 1.0)
		await _shoot("LastSeat_" + name, centre, dir, height, ruler)
	coach.free()


func _archive() -> void:
	var site: Node3D = load(SETS["archive"]).instantiate()
	for name in [
		"ArchiveDrive/Wheel",
		"ArchiveDrive/Pinion",
		"Machines/RelicCore/Crystal/Cylinder",
	]:
		var piece := site.get_node(name) as Node3D
		var t := _pose(site, piece)
		piece.owner = null
		piece.get_parent().remove_child(piece)
		podium.add_child(piece)
		piece.transform = t
		var diameter := 1.1
		if piece is MeshInstance3D:
			diameter = piece.get_aabb().size.y * 1.33
		(
				await _shoot(
						"Archive_" + String(piece.name),
						t.origin,
						t.basis * Vector3(0.31, 0.17, 1),
						diameter,
						0.5 if diameter > 1.0 else 0.2
				)
		)
		piece.free()
	site.free()


func _details(body: Node3D, gun: Node3D) -> Dictionary:
	var facts: Dictionary = {}
	u.check(
			body.is_visible_in_tree() and gun.is_visible_in_tree(),
			String(body.name) + " shown before isolation"
	)
	facts["gun_scale"] = _v(gun.global_basis.get_scale())
	facts["gun_scene"] = gun.scene_file_path
	_hash_source(gun.scene_file_path)
	facts["gun_muzzle_local"] = _v((gun.get_node("Muzzle") as Node3D).position)
	var bones := body.get_node(RIG) as Skeleton3D
	var skin := _skin(body, bones, facts)
	u.check(skin != null, String(body.name) + " visible body bound to actor skeleton")
	if skin == null:
		return facts
	var paint := skin.get_active_material(0) as StandardMaterial3D
	var has_band := paint != null and paint.detail_enabled and paint.detail_mask != null
	facts["has_detail_mask"] = has_band
	facts["band_mask"] = paint.detail_mask.resource_path if has_band else ""
	if has_band and paint.detail_albedo:
		facts["detail_RGB_at_0_0"] = paint.detail_albedo.get_image().get_pixel(0, 0).to_html(false)
		_hash_source(paint.detail_mask.resource_path)
	facts["mesh"] = skin.mesh.resource_path
	facts["mesh_path"] = str(body.get_path_to(skin))
	facts["skin_scale"] = _v(skin.global_basis.get_scale())
	facts["bones_scale"] = _v(bones.global_basis.get_scale())
	facts["gun_forward"] = _v(-gun.global_basis.z.normalized())
	facts["actor_forward"] = _v(-body.global_basis.z.normalized())
	facts["actor_position"] = _v(body.global_position)
	u.check(
			skin.global_basis.determinant() > 0.0 and gun.global_basis.determinant() > 0.0,
			String(body.name) + " proper handedness"
	)
	var landmarks: Dictionary = {}
	for tag: String in ["Grip", "Support", "ShellEject", "Muzzle", "Magazine", "ChargingHandle"]:
		var socket := gun.get_node(tag) as Node3D
		landmarks[tag] = _v(socket.global_position)
	for index in bones.get_bone_count():
		var name := String(bones.get_bone_name(index))
		var location := bones.global_transform * bones.get_bone_global_pose(index).origin
		landmarks[name] = _v(location)
		if name in ["RightHand", "LeftHand"]:
			var contact := gun.get_node("Grip" if name == "RightHand" else "Support") as Node3D
			facts[name + "_to_socket_m"] = location.distance_to(contact.global_position)
	facts["world_m"] = landmarks
	facts["weighted_vertices"] = _extents(bones, skin)
	return facts


# Bind-space vertices follow the production skin. Lowest boot samples are
# geometric minima by strongest bone, not assertions of ground contact.
func _extents(bones: Skeleton3D, piece: MeshInstance3D) -> Dictionary:
	var skin := piece.skin
	u.check(skin != null, "Visible marine skin")
	if skin == null:
		return {}
	var transforms: Array[Transform3D] = []
	var names: Array[String] = []
	for i in skin.get_bind_count():
		var label := skin.get_bind_name(i)
		var bone := bones.find_bone(label) if not label.is_empty() else skin.get_bind_bone(i)
		if bone < 0:
			u.check(false, "Unresolved skin bind " + String(label))
			return {}
		transforms.append(
				bones.get_bone_global_pose(bone) * skin.get_bind_pose(i)
		)
		names.append(String(bones.get_bone_name(bone)))
	var to_world := bones.global_transform
	var count: int = 0
	var soles: Dictionary[String, Vector3] = {}
	var box := AABB()
	for k in piece.mesh.get_surface_count():
		var arrays := piece.mesh.surface_get_arrays(k)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var stride := roundi(float(indices.size()) / vertices.size())
		for i in vertices.size():
			var pos := Vector3.ZERO
			var strongest: float = 0.0
			var match_name: String = ""
			for j in stride:
				var at := i * stride + j
				var value: float = weights[at]
				if value == 0.0:
					continue
				var bind: int = indices[at]
				pos += (transforms[bind] * vertices[i]) * value
				if value > strongest:
					strongest = value
					match_name = names[bind]
			# Apply the world translation once, after local skinning.
			pos = to_world * pos
			if count == 0:
				box.position = pos
			else:
				box = box.expand(pos)
			count += 1
			if "Foot" in match_name or "Toe" in match_name:
				var side: String = "left" if "Left" in match_name else "right"
				if not soles.has(side) or pos.y < soles[side].y:
					soles[side] = pos
	var points: Dictionary = {}
	for label: String in soles:
		points[label] = _v(soles[label])
	u.check(points.size() == 2 and count > 0, "Two boot soles measured")
	u.check(box.size.y > 1.5 and box.size.y < 2.6, "Marine extents in metres")
	return {
		"count": count,
		"box_min": _v(box.position),
		"box_max": _v(box.end),
		"height_m": box.size.y,
		"sole_minima": points,
	}


# Swatches and ruler are real mesh samples. Verify their projected image,
# independently of the analytic lens check and before the review downsample.
func _readback(id: String, pic: Image) -> void:
	var h := pic.get_height()
	var x := pic.get_width() * 0.5
	var reference := roundi(x + h * _patch_column(id))
	var white := pic.get_pixel(reference, roundi(h * 0.26))
	var grey := pic.get_pixel(reference, roundi(h * 0.325))
	var black := pic.get_pixel(reference, roundi(h * 0.39))
	var rule := pic.get_pixel(roundi(x - h * 0.735), roundi(h * 0.5))
	u.check(
			white.get_luminance() > 0.95
			and grey.get_luminance() > 0.39
			and grey.get_luminance() < 0.55
			and black.get_luminance() < 0.12,
			id + " white, grey and black samples"
	)
	u.check(rule.get_luminance() > 0.95, id + " visible ruler at centre tick")
	var distinct: int = 0
	for i in range(2, 19):
		for j in range(5, 16):
			var c := pic.get_pixel(roundi(x + (j - 10) * 0.075 * h), roundi(i * 0.05 * h))
			if absf(c.get_luminance() - 0.455) > 0.04:
				distinct += 1
	u.check(distinct >= 10, id + " subject present")


func _hash_source(resource_path: String) -> void:
	var path := resource_path.get_slice("::", 0)
	if path.begins_with("res://") and not sources.has(path) and FileAccess.file_exists(path):
		sources[path] = FileAccess.get_sha256(path)


# The bank can change wardrobe. Follow the actual visible actor skin and
# record attached helmets, harness pieces and dress meshes independently.
func _skin(body: Node3D, bones: Skeleton3D, facts: Dictionary) -> MeshInstance3D:
	var chosen: MeshInstance3D
	var high: int = -1
	var visuals: Array[Dictionary] = []
	var fittings: Dictionary = {}
	for part in body.find_children("*", "Node", true, false):
		var path := String(body.get_path_to(part))
		if not part.scene_file_path.is_empty():
			fittings[path] = part.scene_file_path
			_hash_source(part.scene_file_path)
		if not part is MeshInstance3D:
			continue
		var piece := part as MeshInstance3D
		if not piece.mesh or piece.mesh.get_surface_count() == 0:
			continue
		var mat := piece.get_active_material(0)
		var paint := mat.resource_path if mat else ""
		_hash_source(paint)
		_hash_source(piece.mesh.resource_path)
		var bound := piece.skin != null and piece.get_node_or_null(piece.skeleton) == bones
		var drawn := piece.is_visible_in_tree()
		visuals.append(
				{
					"path": path,
					"mesh": piece.mesh.resource_path,
					"material": paint,
					"drawn": drawn,
					"body_skin": bound,
				}
		)
		if bound and drawn and piece.skin.get_bind_count() > high:
			chosen = piece
			high = piece.skin.get_bind_count()
	facts["attached_scenes"] = fittings
	facts["visuals"] = visuals
	return chosen
