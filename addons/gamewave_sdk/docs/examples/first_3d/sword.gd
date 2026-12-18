extends RefCounted

## Trusted local factory: every call creates a fresh, unparented weapon root.
static func create() -> Node3D:
	var sword := Node3D.new()
	sword.name = "Sword"
	sword.position = Vector3(0, -0.13, 0.025)
	# The root offsets the grip from the wrist into the block palm. The blade extends along local +Z.
	_add_part(sword, Vector3(0.10, 0.10, 0.32), Vector3.ZERO, Color("654321"))
	_add_part(sword, Vector3(0.46, 0.10, 0.10), Vector3(0, 0, 0.20), Color("d9aa38"))
	_add_part(sword, Vector3(0.14, 0.06, 0.95), Vector3(0, 0, 0.72), Color("d5e5ef"))
	return sword

static func _add_part(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> void:
	var part := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	part.mesh = mesh
	part.position = at
	parent.add_child(part)
