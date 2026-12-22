extends Node
## Preserve pickup signals, trigger volumes, display anchors and the map's
## load groups. The two inserts leave the tree with their respective bases.

@export var bases: NodePath
@export var vessels: NodePath
@export var meridian: PackedScene
@export var votive: PackedScene
@export var projection: ShaderMaterial
@export var base_color: Color = Color("75dcd6")
@export_range(0.0, 1.0) var base_energy: float = 0.44


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_dress(get_node(bases), ^"Pad", meridian, true)
	_dress(get_node(vessels), ^"Model", votive, false)


func _dress(container: Node, mount: NodePath, prop: PackedScene, pedestal: bool) -> void:
	if prop == null:
		return
	for item: Node in container.get_children():
		var holder: Node3D = item.get_node_or_null(mount) as Node3D
		if holder == null:
			continue
		var old: Node3D = holder.get_node_or_null("Model") as Node3D
		if old == null or not old.visible:
			continue
		old.hide()
		holder.add_child(prop.instantiate())
		if pedestal:
			var pool: OmniLight3D = holder.get_node_or_null("Glow") as OmniLight3D
			if pool != null:
				pool.light_color = base_color
				pool.light_energy = base_energy
			var mount_point: Node3D = holder.get_node_or_null("WeaponAnchor") as Node3D
			if mount_point != null and projection != null:
				for model: MeshInstance3D in mount_point.find_children("*", "MeshInstance3D", true, false):
					# Fitted display meshes have their own enamel and edge glow.
					if not model.has_meta(&"railway_exhibit"):
						model.material_override = projection
					model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
