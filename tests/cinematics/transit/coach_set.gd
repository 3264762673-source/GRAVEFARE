extends "res://tests/cinematics/transit/unit.gd"
## Original fixed coach, including the world-space aperture.
## Snapshot one existing source pose before detaching the photographic lens.

var pane: ShaderMaterial
var optic: ShaderMaterial
var steam: ShaderMaterial


func load_coach(source_id: String, frame_number: int, keep_lens: bool) -> void:
	mount("coach")
	field.call(&"configure", source_id)
	field.call(&"sample", frame_number / 30.0)
	field.get_node("Crossing").hide()
	field.get_node("Bag").hide()
	field.get_node("Seat0").material_override.set_shader_parameter(&"shelter", 0.0)
	var mirror: SubViewport = field.get_node("Mirror")
	mirror.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var window: MeshInstance3D = field.get_node("Pane")
	pane = window.material_override.duplicate()
	pane.resource_local_to_scene = true
	window.material_override = pane
	pane.set_shader_parameter(&"outside", false)
	pane.set_shader_parameter(&"silver", 0.0)
	var filter: MeshInstance3D = field.get_node("Camera/Lens")
	filter.visible = keep_lens
	if keep_lens:
		filter.reparent(eye, false)
		optic = filter.material_override.duplicate()
		filter.material_override = optic
	eye.cull_mask = 511 & ~64
	steam = field.get_node("Dust").material_override.duplicate()
	field.get_node("Dust").material_override = steam
	marks["sample"] = source_id + " f" + str(frame_number)
	marks["pane_origin"] = str(window.global_position)
	marks["binding"] = str(field.get_node("Binding").global_position)
	marks["mirror_enabled"] = mirror.render_target_update_mode != SubViewport.UPDATE_DISABLED
	marks["actor"] = field.get_node("Crossing").visible
	marks["bag"] = field.get_node("Bag").visible
	if (
			marks["actor"]
			or marks["bag"]
			or marks["mirror_enabled"]
			or pane.get_shader_parameter(&"outside")
	):
		issues.append("Expected an unoccupied coach without reflection")
	if (
			absf(window.global_position.z - 0.014) > 0.0001
			or not field.get_node("Binding").global_position.is_zero_approx()
	):
		issues.append("Coach aperture coordinate mismatch")
	eye.make_current()
	hold()
