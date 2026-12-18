extends Node
## Level-local replacement surfaces on the existing pooled physics pieces.
## Only the visible mesh and its material change. The trajectory, number of
## bodies, collision proxies, landing events and lifetime stay with GoreFX.

@export var carapace: Mesh
@export var talon: Mesh
@export var spur: Mesh
@export var scales: Array[Mesh]
@export var hunter: Material
@export var spitter: Material
@export var bloater: Material
@export var elite: Material

var _director: EffectsDirector
var _skins: Dictionary[Mesh, Mesh] = {}
var _original_mesh: Dictionary[MeshInstance3D, Mesh] = {}
var _original_material: Dictionary[MeshInstance3D, Material] = {}


func _ready() -> void:
	_director = EffectsDirector.find(self)
	if _director == null:
		return
	var gore: GoreFX = _director.get_node_or_null("Gore") as GoreFX
	if gore == null or gore.gib_set == null:
		return
	var source: GoreGibSet = gore.gib_set
	_skins[source.torso_mesh] = carapace
	_skins[source.arm_mesh] = talon
	_skins[source.leg_mesh] = spur
	for i: int in mini(source.chunk_count(), scales.size()):
		_skins[source.chunk_meshes[i]] = scales[i]
	_director.register_provider(&"fragment_skin", _dress)


func _dress(view: MeshInstance3D, hit: HitInfo) -> void:
	var shell: Mesh = _skins.get(view.mesh)
	if shell == null:
		return
	var kind: StringName = &"xeno"
	if hit != null and is_instance_valid(hit.target):
		kind = hit.target.get_meta(&"kind", &"xeno")
	var surface: Material = hunter
	match kind:
		&"spitter":
			surface = spitter
		&"bloater":
			surface = bloater
		&"elite":
			surface = elite
	# GoreFX puts the current chapter's original mesh and material back on
	# every launch. Save the latest pair even when a busy pool reuses a piece.
	_original_mesh[view] = view.mesh
	_original_material[view] = view.material_override
	view.mesh = shell
	view.material_override = surface


func _exit_tree() -> void:
	if is_instance_valid(_director):
		_director.unregister_provider(&"fragment_skin", _dress)
	# Parked bodies keep references, so restore those as well as live ones.
	for view: MeshInstance3D in _original_mesh:
		if is_instance_valid(view):
			view.mesh = _original_mesh[view]
			view.material_override = _original_material[view]
	_original_mesh.clear()
	_original_material.clear()
	_skins.clear()
