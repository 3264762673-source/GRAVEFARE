extends "res://tests/seven/keeper.gd"
## Check each station in a fresh mission. Exercise a touch shot, an articulated
## attack and a normal defeat. An overkill would intentionally skip the body.

const CASTINGS: Array[String] = [
	"Vesper",
	"Furnace",
	"DeadLetter",
	"Haulage",
	"EastTower",
	"Conductor",
]
const SPOTS: Array[Vector3] = [
	Vector3(0, 0, -4.7),
	Vector3(0, 0, -4.7),
	Vector3(0, 0, -4.7),
	Vector3(3.6, 0, 3),
	Vector3(4.4, 0, -1.8),
	Vector3(-4.4, 0, -1.8),
]
const SEAT: NodePath = ^"Model/MantleAnchor/Mantle"
const ROOT: String = "res://assets/client/greyline/keepers/"

var _deceased: Node3D
var _checked: Dictionary = {}


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	for station in range(1, 6):
		if not await _arrive(station):
			break
		await _check_one(station - 1)
		if station == 5:
			await _check_one(5)
	u.check(_checked.size() == 6, "all six castings went through a live attack and a fall")
	u.data["castings"] = _checked
	game.open_main_menu()
	await u.frames(4)
	u.check(not _bar.is_visible_in_tree(), "no bar survives a change of scene")
	u.finish("KEEPER_CASTINGS_RESULT")


func _check_one(index: int) -> void:
	var title: String = CASTINGS[index]
	var position: Vector3 = player.global_position + SPOTS[index]
	var guard: Node3D = mission._spawn_enemy(position, &"elite", SEGMENTS[index], false)
	var seat: MeshInstance3D = guard.get_node(SEAT)
	var seal: MeshInstance3D = seat.get_node("Insignia")
	var bronze: ShaderMaterial = seal.material_override
	var scales: ShaderMaterial = seat.get_node("Breakwater").material_override
	var mesh: ArrayMesh = seal.mesh
	_deceased = null
	guard.corpse_launched.connect(_record_fall)
	u.check(mesh.resource_path == ROOT + title + ".tres", title + " station")
	u.check(mesh.get_surface_count() == 1, title + " single surface")
	var faces: int = roundi(mesh.surface_get_array_index_len(0) / 3.0)
	u.check(faces > 0 and faces <= 3000, title + " phone budget")
	u.check(seal.is_in_group(&"no_hit_flash") and seal.is_visible_in_tree(), title + " lit metal")
	u.check(
			seal.find_children("*", "CollisionObject3D", true, false).is_empty(),
			title + " cosmetic"
	)
	u.check(bronze.resource_local_to_scene and bronze != scales, title + " independent material")
	u.check(guard.get_node("HeadHitbox").is_in_group(&"weakpoint"), title + " active mask")
	_face(guard.get_node("TorsoHitbox").global_position)
	await u.frames(3)
	_face(guard.get_node("TorsoHitbox").global_position)
	_press(&"fire")
	for frame in 20:
		await process_frame
		if guard.health < guard.data.max_health:
			break
	u.check(guard.health < guard.data.max_health and _bar.visible, title + " live shot")
	guard.force_attack(&"sweep" if index % 2 else &"charge")
	var moved: bool = false
	var trailed: bool = false
	var synced: bool = true
	var warning: bool = false
	for frame in 110:
		await process_frame
		var hinge: Vector4 = _joint(bronze, &"hinge")
		var wake: Vector4 = _joint(bronze, &"wake")
		moved = moved or hinge.length_squared() > 0.0001
		trailed = trailed or wake.length_squared() > 0.000001
		synced = synced and _matches(hinge, scales, &"hinge") and _matches(wake, scales, &"wake")
		warning = warning or hinge.w > 0.2
		if warning and moved and trailed:
			break
	u.check(synced and moved and warning and trailed, title + " motion follows the mantle")
	_finish_cleanly(guard)
	for frame in 20:
		await process_frame
		if is_instance_valid(_deceased):
			break
	u.check(is_instance_valid(_deceased), title + " ordinary defeat launched a body")
	if not is_instance_valid(_deceased):
		return
	var fallen_seat: MeshInstance3D = _deceased.get_node(SEAT)
	var spent: MeshInstance3D = fallen_seat.get_node("Insignia")
	var cold: ShaderMaterial = spent.material_override
	var base: ShaderMaterial = fallen_seat.get_node("Breakwater").material_override
	u.check(spent.mesh == mesh and spent.is_visible_in_tree(), title + " same crest after impact")
	u.check(cold != bronze and cold.resource_local_to_scene, title + " fresh fallen material")
	var folded: bool = false
	for frame in 18:
		await process_frame
		var sag: Vector4 = _joint(cold, &"hinge")
		folded = folded or sag.x < -0.03
		synced = synced and _matches(sag, base, &"hinge")
	u.check(folded and synced, title + " crest and shell settle together")
	_checked[title] = { "triangles": faces, "settled": folded, "synchronized": synced }
	await u.frames(12)


func _joint(material: ShaderMaterial, key: StringName) -> Vector4:
	# The dummy renderer returns null for a still-unwritten zero default.
	var sample: Variant = material.get_shader_parameter(key)
	return Vector4.ZERO if sample == null else sample


func _matches(value: Vector4, material: ShaderMaterial, key: StringName) -> bool:
	var other: Vector4 = _joint(material, key)
	return value.is_equal_approx(other)


func _finish_cleanly(guard: Node3D) -> void:
	var hit: Object = (load("res://game/core/hit_info.gd") as Script).new()
	hit.attacker = player
	hit.target = guard
	hit.damage = guard.health + 1.0
	hit.weapon_id = &"bolter"
	hit.direction = Vector3.FORWARD
	hit.position = guard.get_node("TorsoHitbox").global_position
	(load("res://game/core/combat_rules.gd") as Script).call(&"resolve", hit)


func _record_fall(body: Node3D) -> void:
	_deceased = body
