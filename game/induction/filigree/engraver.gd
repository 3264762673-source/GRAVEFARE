extends Node
## Only the Field gauntlet carries these fittings. The classic, squad and
## V2 rigs still use the original models stored in their WeaponData.

const PROP := "res://assets/models/V2-BOLTER/V2-BOLTER.tscn"
const RELIEF := preload("res://game/induction/filigree/Wing.tscn")
const FITTINGS := {
	&"bolter": "LastLight",
	&"glock17": "NightPass",
	&"revolver": "SixOClock",
	&"ak74n": "Rivet",
	&"mp133": "LongHaul",
	&"dbs": "Crossing",
	&"chaingun": "Switchgear",
	&"heavy_minigun": "Firebox",
	&"plasma": "Arc",
	&"rocket": "Drifter",
	&"grenade": "Semaphore",
}
var _issued: Dictionary[StringName, PackedScene] = {}


func fitted_model(id: StringName, original: PackedScene) -> PackedScene:
	# Far Beacon keeps its animated StarDial scene and shared optical material.
	if not FITTINGS.has(id):
		return original
	# Keep only designs actually drawn by this gauntlet. Repeated swaps
	# reuse the immutable meshes while each instance owns its heat pulse.
	if not _issued.has(id):
		var model := load("res://assets/client/greyline/armory/%s.tscn" % FITTINGS[id]) as PackedScene
		if model == null:
			push_error("Missing Field assembly for %s" % id)
			return original
		_issued[id] = model
	return _issued[id]


func _ready() -> void:
	get_parent().child_entered_tree.connect(_decorate)


func _decorate(prop: Node) -> void:
	if prop.scene_file_path == PROP and not prop.has_node(^"Wing"):
		prop.ready.connect(_stamp.bind(prop), CONNECT_ONE_SHOT)


func _stamp(prop: Node) -> void:
	prop.add_child(RELIEF.instantiate())
