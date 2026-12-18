extends "res://tests/seven/yard_points.gd"
## Same berth and lenses for both versions of the M3 engine. Exercise the
## public transport damage and recovery transitions with the clock paused.

const CAB_SKINS: Dictionary = {
	"Cab": ["CabShell", 2300],
	"Slit": ["CabHood", 3200],
	"LampL": ["CabHeadlight", 180],
	"LampR": ["CabHeadlight", 180],
	"Beacon": ["CabBeacon", 550],
}


func _yard_marker() -> String:
	return "YARD_CAB_RESULT"


func _rail_views_at_rest() -> void:
	var old: Node3D = _inherited.get_node("Track/Cart")
	_check_roof(_engine, old, "M3")
	for key: String in CAB_SKINS:
		_register_cab(key, old)
	u.check(_ironwork[2].mesh == _ironwork[3].mesh, "both lamps share a lens")
	u.check(_engine.get_node("Cab").is_in_group(&"field_foreground"), "shot clearance")
	for key in ["FrontSensor", "FrontSensor/Shape", "Bars", "Smoke"]:
		var current: Node3D = _engine.get_node(key)
		var past: Node3D = old.get_node(key)
		u.check(current.transform.is_equal_approx(past.transform), key + " position")
	u.check(_engine.nose_point().is_equal_approx(_engine.to_global(Vector3(0, 1.6, -3.4))), "nose")
	var hood: AABB = _ironwork[1].transform * _ironwork[1].get_aabb()
	u.check(hood.position.y > 0.19 and hood.end.y < 3.49, "rail and health bar clearance")
	u.check(hood.position.x >= -1.523 and hood.end.x <= 1.523, "inside running gear width")
	u.check(hood.position.z >= -3.51 and hood.end.z <= -1.0, "inside pilot and bulkhead")
	_engine.restore_state(58.5, false)
	var wide: Image = (
			await _yard_view(
					"mail",
					_engine,
					Vector3(0.0, 1.64, -7.5),
					Vector3(0, 1.85, -3.3),
					46.0
			)
	)
	for lamp: MeshInstance3D in [_ironwork[2], _ironwork[3]]:
		var centre := Vector3(0, 0.088, -0.044)
		var glow: Color = _projected_colour(wide, lamp.to_global(centre))
		u.check(glow.r > 0.65 and glow.g > 0.5 and glow.b < glow.r, lamp.name + " warm lens")
		var low: Color = _projected_colour(wide, lamp.to_global(Vector3(0, 0.027, -0.041)))
		u.check(low.r > 0.53 and low.g > 0.38, lamp.name + " clear of the pilot")
	(
			await _yard_view(
					"windshield",
					_engine,
					Vector3(-0.41, 2.1, -5.02),
					Vector3(0, 2.0, -3.22),
					38.0
			)
	)
	await _yard_view("access", _engine, Vector3(3.28, 1.32, -4.56), Vector3(1, 1.38, -2.99), 53.0)
	await _yard_view("canopy", _engine, Vector3(-2.85, 4.36, -5.87), Vector3(0, 2.33, -2.31), 43.0)
	(
			await _yard_view(
					"crossing",
					_engine,
					Vector3(-2.0, 1.63, -10.25),
					Vector3(0, 1.84, -3.15),
					44.0
			)
	)
	await _yard_view("distance", _engine, Vector3(0.2, 1.63, -15.6), Vector3(0, 1.75, -3.2), 46.0)
	await _beacon_state("idle", _engine.beacon_waiting)
	_engine.resume()
	await _beacon_state("moving", _engine.beacon_moving)
	_engine.take_damage(_engine.max_health)
	await _beacon_state("disabled", _engine.beacon_disabled)
	_engine._update_repair(_engine.repair_delay + 0.05)
	await _beacon_state("repairing", _engine.beacon_repairing)
	_engine._update_repair(_engine.repair_seconds + 0.05)
	u.check(_engine.state == &"moving" and is_equal_approx(_engine.health_ratio(), 1.0), "repaired")
	u.check(
			not _engine.get_node("Smoke").emitting and not _engine.get_node("Bars").visible,
			"clear"
	)
	u.check(
			_engine.get_node("Beacon").material_override == _cast_paint[4],
			"state material retained"
	)


func _register_cab(id: String, donor: Node3D) -> void:
	var part: MeshInstance3D = _engine.get_node(id)
	var prior: MeshInstance3D = donor.get_node(id)
	var group: StringName = &"scene_surface" if id == "Cab" else &"scene_surface_exempt"
	u.check(part.is_in_group(group) and prior.is_in_group(group), id + " scene group")
	u.check(part.is_visible_in_tree() and part.cast_shadow == prior.cast_shadow, id + " visibility")
	if id != "Cab":
		u.check(part.transform.is_equal_approx(prior.transform), id + " frame")
	if id in ["Cab", "Beacon"]:
		u.check(
				part.get_aabb().is_equal_approx(prior.get_aabb()),
				"%s original bounds %s → %s" % [id, prior.get_aabb(), part.get_aabb()]
		)
	var nameplate: Array = CAB_SKINS[id]
	u.check(part.mesh.resource_path == YARD_FITTINGS + nameplate[0] + ".tres", id + " shared die")
	u.check(part.mesh.get_surface_count() == 1, id + " one surface")
	u.check(part.mesh.get_faces().size() <= nameplate[1] * 3, id + " face budget")
	if id == "Slit":
		u.check(part.get_active_material(0) == YARD_PAINT, id + " enamel")
	elif id == "Cab":
		var finish: ShaderMaterial = part.get_active_material(0)
		u.check(finish.resource_path == YARD_FITTINGS + "CabFinish.tres", "windshield finish")
		for key in [&"tooth", &"knurl"]:
			u.check(
					finish.get_shader_parameter(key) == YARD_PAINT.get_shader_parameter(key),
					"atlas"
			)
	else:
		var tint: StandardMaterial3D = part.get_active_material(0)
		var previous: StandardMaterial3D = prior.get_active_material(0)
		u.check(tint.vertex_color_use_as_albedo, id + " fluted glass")
		u.check(tint.emission_enabled == previous.emission_enabled, id + " emission")
		u.check(tint.shading_mode == previous.shading_mode, id + " shading")
		u.check(
				is_equal_approx(
						tint.emission_energy_multiplier,
						previous.emission_energy_multiplier
				),
				id + " original energy"
		)
		if id == "Beacon":
			u.check(tint.resource_local_to_scene, id + " local paint")
		else:
			u.check(tint.albedo_color == previous.albedo_color, id + " original glass")
			u.check(tint.emission == previous.emission, id + " original filament")
	_ironwork.append(part)
	_cast_parts.append(part.mesh)
	_cast_paint.append(part.material_override)
	_old_parts.append(prior.mesh)
	_old_paint.append(part.material_override if id == "Beacon" else prior.get_active_material(0))


func _beacon_state(tag: String, expected: Color) -> void:
	var lamp: MeshInstance3D = _engine.get_node("Beacon")
	var glass: StandardMaterial3D = lamp.material_override
	var fault: bool = tag in ["disabled", "repairing"]
	u.check(_engine.state == StringName(tag), tag + " transition")
	u.check(glass.albedo_color.is_equal_approx(expected), tag + " carrier")
	u.check(glass.emission.is_equal_approx(expected), tag + " emission")
	u.check(_engine.get_node("Smoke").emitting == fault, tag + " smoke")
	u.check(_engine.get_node("Bars").visible == fault, tag + " health display")
	var frame: Image = (
			await _yard_view(
					tag,
					_engine,
					Vector3(0.28, 3.12, -5.51),
					Vector3(0, 2.89, -2.61),
					42.0
			)
	)
	var observed: Color = _projected_colour(frame, lamp.global_position)
	_rail_views[tag]["centre"] = observed.to_html(false)
	match tag:
		"idle":
			u.check(observed.r > observed.g + 0.10 and observed.g > observed.b + 0.1, "amber")
		"moving":
			u.check(observed.g > observed.r + 0.2 and observed.b > observed.r + 0.2, "cyan")
		"disabled":
			u.check(observed.r > observed.g + 0.35 and observed.g < 0.47, "red")
		"repairing":
			u.check(observed.b > observed.g + 0.09 and observed.g > observed.r + 0.09, "blue")
