extends "res://tests/seven/weight.gd"
## Drive real equipment clocks on the isolated Field player. No substitute
## fire events, artificial barrel rotations or ammunition rule changes.

const CASES := {
	&"bolter": ["LastLight", "Wing", "ChargingHandle", "Magazine", "HeatStrip"],
	&"glock17": ["NightPass", "Slide", "Magazine"],
	&"revolver": ["SixOClock", "Cylinder", "Slide", "Yoke"],
	&"ak74n": ["Rivet", "ChargingHandle", "Magazine"],
	&"mp133": ["LongHaul", "Pump"],
	&"dbs": ["Crossing", "Breech", "Breech/ShellLeft", "Breech/ShellRight", "Slide"],
	&"chaingun": ["Switchgear", "Barrels", "Magazine", "HeatStrip"],
	&"plasma": ["Arc", "GlowSpine", "Slide", "Magazine"],
	&"rail": ["StarDial", "Slide/Orrery", "Slide/Core", "Magazine/Casket"],
	&"grenade": ["Semaphore", "Cylinder", "Yoke"],
	&"rocket": ["Drifter", "Magazine"],
	&"heavy_minigun": ["Firebox", "Barrels", "Magazine", "HeatStrip"],
}
var _reports_seen := 0
var _last_report: Transform3D
var _active: Node3D
var _record: Dictionary
var _eyes: bool


func _run() -> void:
	var stage := await _enter_weight_rig()
	_eyes = OS.get_cmdline_user_args().has("eyes")
	_player.invulnerable = true
	_events.weapon_fired.connect(_discharged)
	for id: StringName in CASES:
		if not _system.has_weapon(id):
			_u.check(_system.give_weapon(id), "catalog " + id)
		if _system.current.id != id:
			_u.check(_system.select_weapon_id(id), "select " + id)
		await _rest()
		_active = _view.weapon_model
		_record = {}
		_inspect(id)
		if _eyes:
			await _u.screenshot(id + "_ready")
		await _exercise(id)
		_u.data[id] = _record
	# A normal cycle still returns a real held object, including the blade.
	var next: StringName = _system.cycle_target(1).id
	_system.cycle(1)
	await _tick()
	_u.check(_system.current.id == next and _view.weapon_model.is_visible_in_tree(), "real cycle order")
	_u.check(not is_instance_valid(_active), "old assembly released")
	await _hot_swap()
	_motion.modification_processed.disconnect(_observe)
	stage.queue_free()
	await process_frame
	await process_frame
	_u.finish("IRONWORKS_RESULT")


func _inspect(id: StringName) -> void:
	var spec: Array = CASES[id]
	_u.check(_active.scene_file_path.get_file() == spec[0] + ".tscn", "Field skin " + id)
	_u.check(_active.get_parent().name == &"GripR", "right hand owns " + id)
	for i in range(1, spec.size()):
		var piece := _active.get_node_or_null(spec[i]) as MeshInstance3D
		_u.check(piece != null and piece.mesh != null, id + " moving geometry " + spec[i])
	for pair: Array in [["Grip", "GripOrigin"], ["Support", "LeftHandGrip"], ["Muzzle", "MuzzlePoint"], ["ShellEject", "EjectPoint"]]:
		var anchor := _active.get_node(pair[0]) as Marker3D
		var test := _active.get_node(pair[1]) as Marker3D
		_u.check(anchor != null and test != null and test.transform == anchor.transform, id + " " + pair[0])
	var current: Resource = _system.current
	var original: Node3D = current.model_scene.instantiate()
	for key in ["Grip", "Support", "Muzzle", "ShellEject"]:
		if original.has_node(key):
			var base: Vector3 = original.get_node(key).position
			_u.check(_active.get_node(key).position.distance_to(base) < 0.0006, id + " original socket " + key)
	original.free()
	var triangles := 0
	var draws := 0
	var gap := INF
	var lens := _camera.global_transform.affine_inverse()
	for piece: MeshInstance3D in _active.find_children("*", "MeshInstance3D", true, false):
		var label := id + "/" + piece.name
		_u.check(piece.layers == 2 and piece.cast_shadow == 0, "hand layer " + label)
		_u.check(piece.get_active_material(0) is ShaderMaterial, "lit surface " + label)
		draws += piece.mesh.get_surface_count()
		var coords: PackedVector3Array = piece.mesh.get_faces()
		triangles += coords.size()/3
		var relative := lens * piece.global_transform
		for vertex: Vector3 in coords:
			var local := relative * vertex
			if local.z < -_camera.near:
				var span := -2.0 * local.z * tan(deg_to_rad(_camera.fov * 0.5))
				gap = minf(gap, Vector2(local.x, local.y).length()/span)
	_u.check(triangles > 2000 and triangles < 8500 and draws <= 5, "view mesh budget " + id)
	_u.check(gap > 0.04, "reticle clearance " + id)
	_record["triangles"] = triangles
	_record["surfaces"] = draws
	_record["gap"] = gap


func _discharged(_id: StringName, where: Transform3D) -> void:
	_reports_seen += 1
	_last_report = where


func _step_clock() -> void:
	_system._physics_process(_dt)
	await _tick()


func _exercise(id: StringName) -> void:
	var data: Resource = _system.current
	var muzzle := _active.get_node("Muzzle") as Marker3D
	_system.reserve[data.caliber] = 0
	_system.magazine[id] = data.magazine_size
	_player.intent.clear()
	for frame in ceili(0.32/_dt):
		await _step_clock()
	var initial: int = _system.rounds()
	var fired := _reports_seen
	var origin := muzzle.global_position
	_player.intent.fire_pressed = true
	_player.intent.fire = true
	for frame in ceili(1.4/_dt):
		origin = muzzle.global_position
		await _step_clock()
		if _reports_seen > fired:
			break
	_player.intent.clear()
	_u.check(_reports_seen == fired + 1, "one real shot " + id)
	_u.check(_last_report.origin.distance_to(origin) < 0.002, "socket feeds flash " + id)
	_u.check(_last_report.basis.is_equal_approx(_last_report.basis.orthonormalized()), "unit muzzle frame " + id)
	_u.check(_system.rounds() == maxi(initial - maxi(data.ammo_per_shot, 1), 0), "cost " + id)
	var barrel: Node3D = _view._barrels
	var cylinder: Node3D = _view._drum
	var slide: Node3D = _view._slide
	var pump: Node3D = _view._pump
	var mag: Node3D = _view._mag
	var hinge := _active.get_node_or_null(^"Breech") as Node3D
	var travel := 0.0
	var stroke := 0.0
	var rotation := barrel.rotation.z if barrel else 0.0
	var spin := 0.0
	var recovery := maxf(0.58, data.spinup_time * _system.spin * 1.4 + 2.0 * _dt) if barrel else 0.58
	for frame in ceili(recovery/_dt):
		if slide:
			travel = maxf(travel, slide.position.z - _view._slide_rest.z)
		if pump:
			stroke = maxf(stroke, pump.position.z - _view._pump_rest.z)
		if barrel:
			spin = maxf(spin, absf(angle_difference(rotation, barrel.rotation.z)))
		if _eyes and frame in [1, 8]:
			await _u.screenshot("%s_fire_%d" % [id, frame])
		await _step_clock()
	if slide and data.vm_slide_travel > 0.0:
		_u.check(travel > 0.7 * data.vm_slide_travel and slide.position.is_equal_approx(_view._slide_rest), "bolt stroke " + id)
	if pump:
		_u.check(stroke > 0.085 and pump.position.is_equal_approx(_view._pump_rest), "pump and return " + id)
	if barrel:
		_u.check(spin > 0.17 and is_zero_approx(_system.spin), "spin and coast " + id)
	if cylinder:
		_u.check(absf(cylinder.rotation.z - TAU/6.0) < 0.002, "one indexed turn " + id)
	_record["stroke"] = maxf(travel, stroke)
	_record["spin"] = spin
	_system.reserve[data.caliber] = data.magazine_size * 2
	var articulated: Node3D = mag if mag != null else (cylinder if cylinder != null else hinge)
	var home := articulated.transform if articulated else Transform3D.IDENTITY
	for interrupt: bool in [true, false]:
		_system.magazine[id] = 0 if id == &"dbs" else maxi(0, data.magazine_size-1)
		_u.check(_system.start_reload(), "real reload " + id)
		var opened := false
		var captured := false
		var length: float = _system._reload_total
		for frame in ceili((length + .65)/_dt):
			await _step_clock()
			if articulated and not articulated.transform.is_equal_approx(home):
				opened = true
			if not captured and frame*_dt > length*.32:
				captured = true
				if cylinder:
					var yoke: Node3D = _active.get_node("Yoke")
					var carried: Vector3 = yoke.position + yoke.basis * (home.origin - yoke.position)
					_u.check(yoke.rotation.z > 1.1 and carried.is_equal_approx(cylinder.position), "pinned axle " + id)
				if id == &"rocket":
					var pin := Vector3(.031,.166,-.084)
					var fixed: Vector3 = mag.transform * (home.affine_inverse() * pin)
					_u.check(fixed.is_equal_approx(pin) and mag.rotation.z < -1., "lid stays on hinge")
				if _eyes and not interrupt:
					await _u.screenshot(id + "_loading")
				if interrupt:
					_system._cancel_reload()
					break
		_u.check(not _system.reloading, "handed back " + id)
		if articulated:
			_u.check(opened and articulated.transform.is_equal_approx(home), "close on finish or cancel " + id)
		if not interrupt:
			_u.check(_system.rounds() >= data.magazine_size, "refill " + id)
		_u.check(_reports_seen == fired + 1, "no shot on reload " + id)
	_u.check(_view.weapon_model == _active and muzzle.global_transform.is_finite(), "still attached " + id)


func _hot_swap() -> void:
	# A held cell can outlive one frame due to queue_free. Neither its
	# charge nor a partial magazine withdrawal may leak onto a fresh copy.
	_u.check(_system.select_weapon_id(&"bolter"), "return to Last Light")
	_player.intent.clear()
	for frame in ceili(0.35/_dt):
		await _step_clock()
	var last: Node3D = _view.weapon_model
	var finish: ShaderMaterial = last.get_node("HeatStrip").material_override
	var frame_mesh: Mesh = last.get_node("House").mesh
	_player.intent.fire_pressed = true
	_player.intent.fire = true
	await _step_clock()
	_player.intent.clear()
	_u.check(float(finish.get_shader_parameter(&"heat")) > .0, "active heat strip")
	_u.check(_system.start_reload(), "withdraw magazine before switch")
	await _advance(.08)
	_u.check(_view._mag.position.y < _view._mag_rest.y, "live magazine partially withdrawn")
	_u.check(_system.select_weapon_id(&"plasma") and _system.select_weapon_id(&"bolter"), "immediate double swap")
	await _tick()
	var current: Node3D = _view.weapon_model
	var fresh: ShaderMaterial = current.get_node("HeatStrip").material_override
	_u.check(not is_instance_valid(last) and not _system.reloading, "old gun released on interruption")
	_u.check(current.get_node("House").mesh == frame_mesh, "cache shares only the issued mesh")
	_u.check(fresh != finish and is_zero_approx(float(fresh.get_shader_parameter(&"heat"))), "heat is instance local")
	_u.check(_view._mag.position.is_equal_approx(_view._mag_rest), "new magazine seated")
