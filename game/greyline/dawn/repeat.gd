@tool
extends MultiMeshInstance3D
## Editable radial and linear castings. One draw per iron or glass finish.
## The mesh and count are authored in the scene and local to this machine.

@export var radius: float = 0.0
@export var pitch: Vector3 = Vector3.ZERO
@export var phase: float = 0.0
@export var sweep: float = 360.0
@export var twist: float = 0.0
## Reserve one slot for the final instance so a pane can open independently.
@export var last_slot: int = -1


func _ready() -> void:
	if not multimesh:
		return
	var count: int = multimesh.instance_count
	# The dummy renderer has no GPU buffer to read back during automatic
	# resource duplication. Allocate the per-machine transforms once, using
	# only the authored mesh and counts. Never inherit another train's state.
	if not Engine.is_editor_hint():
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = multimesh.mesh
		batch.instance_count = count
		batch.visible_instance_count = multimesh.visible_instance_count
		multimesh = batch
	for index in count:
		var slot: int = index
		if last_slot >= 0 and last_slot < count:
			if index == last_slot:
				slot = count - 1
			elif index == count - 1:
				slot = last_slot
		var angle: float = deg_to_rad(phase + sweep * float(slot) / float(count))
		var frame := Basis(Vector3.BACK, angle if radius > 0.0 else 0.0)
		var origin: Vector3 = frame * Vector3.UP * radius + pitch * slot
		var basis_here: Basis = frame * Basis(Vector3.BACK, deg_to_rad(twist))
		multimesh.set_instance_transform(index, Transform3D(basis_here, origin))
