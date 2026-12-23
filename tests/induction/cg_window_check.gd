extends SceneTree
## Independent Mercer study. Never change scene, request access or load a profile.
const CheckUtil = preload("res://tests/doom/check_util.gd")
const COACH := "res://game/greyline/coach/"
const LOCKS := {
	"Bay": "1c22098fc4bc00d70524b123af9403ec0e2757b2e9fb60b22b99df9dd1e83492",
	"Bench": "5ed4c949692d98b17b468b8e6a490be31e81f410ef5e95d1db94924402b8b97f",
	"Reach": "a3a70278f13a2bf5ae38669e8d5aa1ce0869cd833477e685469cf56386eabf75",
	"Satchel": "96eecb5b8719e420f69ae120c41fbd1f0f2d3d102461ab66c860be40d7a340d5",
	"Strap": "252ff0b571ce7cef6e613fc453abebb6e63f25d7601e46e9dca2b316ae8df817",
}
var u := CheckUtil.new(self)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_source()
	u.finish("CG_WINDOW_RESULT")


func _v(p: Vector3) -> Array:
	return [p.x, p.y, p.z]


func _source() -> void:
	var pieces: Dictionary = {}
	for label: String in ["Reach", "Bench", "Strap", "Satchel", "Bay"]:
		var file := COACH + label + ".res"
		var mesh := load(file) as ArrayMesh
		u.check(mesh != null, label + " original mesh")
		var a := mesh.surface_get_arrays(0)
		var pts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var tags: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
		var tri: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var summary := {
			"sha256": FileAccess.get_sha256(file),
			"vertices": pts.size(),
			"indices": tri.size(),
		}
		pieces[label] = summary
		u.check(summary["sha256"] == LOCKS[label], label + " authored F09 source")
		if label == "Reach":
			var count: int = 0
			for tag in tags:
				if tag.y == 14.0:
					count += 1
			u.check(count == 600, "All four curled fingers, including their separate tips")
		if label == "Strap":
			var a0 := (pts[tri[0]] + pts[tri[14]]) * 0.5
			var a1 := (pts[tri[1120]] + pts[tri[1129]]) * 0.5
			u.check(a0.distance_to(Vector3(-0.190, 0.194, 0)) < 0.000002, "Left real lug")
			u.check(a1.distance_to(Vector3(0.193, 0.196, 0.001)) < 0.000002, "Right real lug")
	u.data["input"] = pieces
	var kit: Node = load("res://game/greyline/through/ThroughOrders.tscn").instantiate()
	var rig := kit.get_node("Stage/Marine/Model/Armature/Skeleton3D") as Skeleton3D
	for label: String in ["Head", "Spine01"]:
		var fit := rig.get_bone_global_rest(rig.find_bone(label))
		var n: Node = rig
		while n != kit:
			if n is Node3D:
				fit = (n as Node3D).transform * fit
			n = n.get_parent()
		u.data[label] = [_v(fit.basis.x), _v(fit.basis.y), _v(fit.basis.z), _v(fit.origin)]
	kit.free()
