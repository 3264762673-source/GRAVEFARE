extends SceneTree
## CG-GEO. Survey original sets in their own coordinate systems. Detached
## missions never enter the tree, receive input or write a save.
## engine-cli check run --project ... --script .../tests/induction/cg_reference.gd
## --label cg-geo-v001 --headless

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

var u := CheckUtil.new(self)
var record: Dictionary = {}
var sources: Dictionary = {}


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
		if not node.scene_file_path.is_empty():
			facts["scene"] = node.scene_file_path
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
				u.check(n.scene_file_path == MARINE, actor + " uses authored marine wrapper")
				row[actor + "_head_fittings"] = _count(n, HEAD)
				var rig := n.get_node(RIG) as Skeleton3D
				row[actor + "_bones"] = rig.get_bone_count()
				var model := n.get_node("Model") as Node3D
				u.check(model.basis.determinant() > 0.0, actor + " not mirrored")
				sources[model.scene_file_path] = FileAccess.get_sha256(model.scene_file_path)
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
