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


static func model_path(id: StringName) -> String:
	return "res://assets/client/greyline/armory/%s.tscn" % FITTINGS[id]


func fitted_model(id: StringName, original: PackedScene) -> PackedScene:
	# Far Beacon keeps its animated StarDial scene and shared optical material.
	if not FITTINGS.has(id):
		return original
	# Repeated swaps reuse the immutable meshes while each instance owns its heat pulse.
	if not _issued.has(id):
		var model := load(model_path(id)) as PackedScene
		if model == null:
			push_error("Missing Field assembly for %s" % id)
			return original
		_issued[id] = model
	return _issued[id]


static func chapter_models(chapter: int) -> Array[StringName]:
	var ids: Array[StringName] = []
	for id: StringName in FITTINGS:
		# The rotary gun comes from the yard and bridge pads. The heavy
		# minigun belongs to the old hall. Keep standalone previews complete.
		if chapter > 0 and (id == &"heavy_minigun" or (id == &"chaingun" and chapter not in [3, 5])):
			continue
		ids.append(id)
	return ids


## Load the first-person versions too. Racks use different meshes. Retain
## the packed scenes on this grip across swaps and discard the sample nodes.
func prepare_models(view: SubViewport, chapter: int = 0) -> void:
	for id: StringName in chapter_models(chapter):
		if not is_instance_valid(view) or not is_inside_tree():
			return
		var model := fitted_model(id, null)
		if model != null:
			var sample := model.instantiate()
			view.collect(sample)
			sample.free()
		await get_tree().process_frame


func _ready() -> void:
	get_parent().child_entered_tree.connect(_decorate)


func _decorate(prop: Node) -> void:
	if prop.scene_file_path == PROP and not prop.has_node(^"Wing"):
		prop.ready.connect(_stamp.bind(prop), CONNECT_ONE_SHOT)


func _stamp(prop: Node) -> void:
	prop.add_child(RELIEF.instantiate())
