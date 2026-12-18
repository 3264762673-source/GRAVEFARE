extends SceneTree
## Check the four authored actors without entering the game or switching
## scenes. SceneState also works with a headless renderer and streamed sets.

const ART: String = "res://assets/models/Spanwatch/"
const COAT: ShaderMaterial = preload("res://game/seven/helm/Porcelain.tres")
const SCENES: Array[String] = [
	"game/v2/menu/MenuBackdrop",
	"game/induction/FieldCloseup",
	"game/induction/Orders",
	"game/seven/arrival/Commute",
]
const COLOURS: Array[String] = ["174649", "494050", "e4d9bf", "ffb465", "77e8f4"]
const MESHES: Array[String] = [
	"Head",
	"Gorget",
	"Bridge",
	"Rivet",
	"Glove",
	"Fittings",
	"ReachFittings",
	"Stamp",
]

var checks: int = 0
var failures: int = 0


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		print("SPANWATCH_FAILED ", label)
		failures += 1


func _initialize() -> void:
	for file: String in SCENES:
		var scene: PackedScene = load("res://" + file + ".tscn")
		_check(scene != null, "load " + file)
		if scene != null:
			_stage(scene.get_state(), file)
	var counts: Dictionary[String, int] = {}
	for id: String in MESHES:
		_measure(id, counts)
	for pigment: String in COLOURS:
		_check(counts.get(pigment, 0) > 20, pigment)
	var stamp: PackedScene = load("res://game/induction/filigree/Wing.tscn")
	var relief: MeshInstance3D = stamp.instantiate()
	_check(relief.mesh.resource_path == ART + "Stamp.res", "first-person mark")
	_check(relief.layers == 2 and relief.cast_shadow == 0, "view-only relief")
	relief.free()
	var rivet: ArrayMesh = load(ART + "Rivet.res")
	var stage: PackedScene = load("res://effects/seven_signal/Answer.tscn")
	var signal_node: Node3D = stage.instantiate()
	var motor: MeshInstance3D = signal_node.get_node("Plate/Shutters")
	var local: Vector3 = motor.transform.affine_inverse() * rivet.get_aabb().get_center()
	_check(_xy(local).length() < 0.6, "lamp in socket")
	_check(absf(local.z) < 2.5, "lamp depth")
	_clearance(rivet, motor)
	signal_node.free()
	print("SPANWATCH_RESULT checks=", checks, " failures=", failures)
	quit(int(failures != 0))


func _xy(point: Vector3) -> Vector2:
	return Vector2(point.x, point.y)


func _clearance(rivet: ArrayMesh, motor: MeshInstance3D) -> void:
	# The signal shader only rotates in local XY, so the gap is invariant
	# across every phase. Check the edges as well as the vane corners.
	var lamp: float = 0.0
	var aperture: float = INF
	var to_frame: Transform3D = motor.transform.affine_inverse()
	var points: PackedVector3Array = rivet.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for vertex: Vector3 in points:
		var p: Vector3 = to_frame * vertex
		lamp = maxf(lamp, _xy(p).length())
	var edges: PackedVector3Array = motor.mesh.get_faces()
	for i: int in edges.size():
		var a: Vector3 = edges[i]
		var b: Vector3 = edges[i + 1 if i % 3 < 2 else i - 2]
		var v: Vector2 = _xy(a)
		var w: Vector2 = _xy(b)
		var t: float = clampf(-v.dot(w - v) / maxf((w - v).length_squared(), 1e-8), 0, 1)
		aperture = minf(aperture, v.lerp(w, t).length())
	_check(is_finite(aperture) and aperture > lamp, "radio aperture clears the glass")
	print("SPANWATCH_GAP lamp=", lamp, " aperture=", aperture)


func _stage(state: SceneState, file: String) -> void:
	var coat: bool = false
	var lamp: bool = false
	var bridge: bool = false
	for i: int in state.get_node_count():
		var path: String = str(state.get_node_path(i))
		if path.ends_with("Skeleton3D/Plate/Chest"):
			var panel: PackedScene = state.get_node_instance(i)
			bridge = panel != null and panel.resource_path == "res://game/seven/helm/Chest.tscn"
		for j: int in state.get_node_property_count(i):
			var field: StringName = state.get_node_property_name(i, j)
			if path.ends_with("Skeleton3D/char1") and field == &"surface_material_override/0":
				coat = state.get_node_property_value(i, j) == COAT
			if path.ends_with("Skeleton3D/Plate/Belltower") and field == &"mesh":
				var mesh: Mesh = state.get_node_property_value(i, j)
				lamp = mesh != null and mesh.resource_path == ART + "Rivet.res"
	_check(coat, "shared body finish " + file)
	_check(lamp, "live pin " + file)
	_check(bridge, "rolled plate " + file)


func _measure(id: String, counts: Dictionary[String, int]) -> void:
	var mesh: ArrayMesh = load(ART + id + ".res")
	_check(mesh.get_surface_count() == 1, "opaque batch " + id)
	var data: Array = mesh.surface_get_arrays(0)
	var paint: PackedColorArray = data[Mesh.ARRAY_COLOR]
	var old: int = 0
	for colour: Color in paint:
		var rgb: String = colour.to_html(false)
		if rgb == "803f37" or rgb == "ffdf98":
			old += 1
		counts[rgb] = counts.get(rgb, 0) + 1
	_check(old == 0, "original fittings not mixed with new " + id)
	_check(paint.size() == mesh.surface_get_array_len(0), "complete paint " + id)
	var triangles: int = mesh.surface_get_array_index_len(0) / 3
	print("SPANWATCH_MESH ", id, " triangles=", triangles)
	if id == "Stamp":
		_check(triangles <= 420, "raised stamp budget")
	if id == "Rivet":
		_check(mesh.get_aabb().size.x < 6.2, "light stays inside the two spans")
		_check(mesh.get_aabb().get_center().x < -2.0, "offset from the sternum")
	if id == "Bridge":
		_check(mesh.get_aabb().size.x > 40.0, "full roll")
		_check(triangles < 5000, "bridge articulation budget")
