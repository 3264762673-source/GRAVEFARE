extends "res://tests/seven/field_castings.gd"
## Compare the whole instrument against the inherited assembly, then
## run a real pull with the gameplay camera at the normal standing place.

const LEVER: String = "Belfry/BridgeLever"
const PIECES: Array[String] = ["Plinth", "Housing", "Slot", "Arm/Rod", "Arm/Grip"]
const EYES: Dictionary = {
	"west": [Vector3(14.57, 0, 25.83), Vector3(16.90, 1.05, 25.5)],
	"stop": [Vector3(15.88, 0, 24.62), Vector3(16.9, 1.20, 25.50)],
	"side": [Vector3(16.20, 0, 26.58), Vector3(16.90, 1.14, 25.50)],
	"front": [LEVER_STAND, Vector3(16.9, 1.21, 25.5)],
}

var _switch_node: Node3D
var _axle: MeshInstance3D
var _glass: MeshInstance3D
var _pool: OmniLight3D
var _original_glass: StandardMaterial3D
var _original_lens: SphereMesh
var _finish: StandardMaterial3D
var _lens_mesh: ArrayMesh
var _range: float
var _falloff: float
var _delta: int
var _original: Array[Transform3D] = []
var _placed: Array[Transform3D] = []
var _pulls: int = 0


func _run() -> void:
	await _run_castings(EYES, "DAY_CRANK_RESULT")


func _bind() -> void:
	_switch_node = level.get_node(LEVER)
	_axle = _switch_node.get_node("Hub")
	_glass = _switch_node.get_node("Lamp")
	_finish = _glass.material_override
	_lens_mesh = _glass.mesh
	_pool = _switch_node.get_node("LampLight")
	_range = _pool.omni_range
	_falloff = _pool.omni_attenuation
	var source: PackedScene = load(SOURCE_MAP)
	var layout: SceneState = source.get_state()
	var old_count: int = _axle.mesh.get_faces().size() / 3
	var new_count: int = _glass.mesh.get_faces().size() / 3
	var totals: Dictionary = { "Lamp": new_count }
	for i in layout.get_node_count():
		var path: String = String(layout.get_node_path(i)).trim_prefix("./")
		if not path.begins_with(LEVER + "/"):
			continue
		var part: String = path.trim_prefix(LEVER + "/")
		if part not in PIECES and part != "Lamp":
			continue
		var fields: Dictionary = {}
		for j in layout.get_node_property_count(i):
			fields[layout.get_node_property_name(i, j)] = layout.get_node_property_value(i, j)
		if part == "Lamp":
			_original_glass = fields[&"material_override"].duplicate()
			_original_glass.albedo_color = _switch_node.locked_color
			_original_lens = fields[&"mesh"]
			old_count += _original_lens.get_faces().size() / 3
			continue
		var piece: MeshInstance3D = level.get_node(path)
		var old: PrimitiveMesh = fields[&"mesh"]
		var base: StandardMaterial3D = fields[&"surface_material_override/0"]
		var coat: StandardMaterial3D = piece.get_active_material(0)
		u.check(
				piece.mesh is ArrayMesh and piece.mesh.get_surface_count() == 1,
				part + " single casting"
		)
		u.check(
				base.albedo_texture == coat.albedo_texture
				and coat.uv1_triplanar
				and base.normal_texture == coat.normal_texture
				and not coat.emission_enabled,
				part + " original maps and triplanar finish"
		)
		if part in ["Plinth", "Slot"]:
			u.check(old.get_aabb().is_equal_approx(piece.get_aabb()), part + " original bounds")
		if not part.begins_with("Arm/"):
			u.check(piece.transform == fields[&"transform"], part + " original mount")
		_original.append(fields[&"transform"])
		_placed.append(piece.transform)
		_parts.append(piece)
		_before.append(old)
		_after.append(piece.mesh)
		_inherited.append(base)
		_coats.append(coat)
		old_count += old.get_faces().size() / 3
		var faces: int = piece.mesh.surface_get_array_index_len(0) / 3
		totals[part] = faces
		new_count += faces
	var shape: CollisionShape3D = _switch_node.get_node("Shape")
	var stop: BoxShape3D = shape.shape
	u.check(
			not shape.disabled
			and stop.size.is_equal_approx(Vector3(0.9, 1.5, 0.7))
			and shape.position == Vector3(0, 0.75, 0),
			"original collision"
	)
	u.check(_switch_node.global_basis.z.is_equal_approx(Vector3.LEFT), "faces west")
	u.check(_switch_node.aim_point().is_equal_approx(Vector3(16.58, 1.55, 25.5)), "aim point")
	var housing: MeshInstance3D = _switch_node.get_node("Housing")
	var bounds: AABB = housing.transform * housing.get_aabb()
	u.check(
			bounds.position.is_equal_approx(Vector3(-0.375, 0.25, -0.25))
			and bounds.end.is_equal_approx(Vector3(0.375, 1.665, 0.42)),
			"housing includes fixed axle and lantern"
	)
	u.check(
			_parts.size() == 5
			and new_count - int(totals.Lamp) == 4632
			and old_count > 0
			and not _axle.visible,
			"five castings"
	)
	var radius: float = _original_lens.radius
	var envelope := AABB(-Vector3.ONE * radius, Vector3.ONE * (2.0 * radius))
	var contained: bool = true
	for vertex: Vector3 in _lens_mesh.get_faces():
		contained = contained and vertex.length() <= radius + 0.000001
	u.check(
			_glass.position.is_equal_approx(Vector3(0, 1.58, 0.1))
			and _lens_mesh.get_aabb().is_equal_approx(envelope)
			and contained
			and _range < 2.2,
			"lens in place and smaller light pool"
	)
	u.check(
			_lens_mesh.get_surface_count() == 1
			and totals.Lamp == 400
			and _finish.vertex_color_use_as_albedo,
			"one pressed lens within the original glass budget"
	)
	_delta = new_count - old_count
	u.data["parts"] = totals
	u.data["faces"] = [old_count, new_count]


func _switch(active: bool, original_coat: bool = false) -> void:
	for i in _parts.size():
		_parts[i].mesh = _after[i] if active else _before[i]
		_parts[i].transform = _placed[i] if active else _original[i]
		var finish: Material = _coats[i] if active and not original_coat else _inherited[i]
		_parts[i].set_surface_override_material(0, finish)
	_axle.visible = not active
	_glass.mesh = _lens_mesh if active else _original_lens
	_glass.material_override = _finish if active else _original_glass
	_pool.omni_range = _range if active else 2.2
	_pool.omni_attenuation = _falloff if active else 1.0


func _pair(label: String, position: Vector3, target: Vector3) -> void:
	await _teleport(position, target)
	await u.frames(12)
	paused = true
	var camera: Transform3D = _lens.global_transform
	u.check(_lens.is_position_in_frustum(target), label + " target in view")
	u.check(player.global_position.distance_to(position) < 0.13, label + " grounded")
	var readings: Array[Dictionary] = []
	if _pictures:
		_switch(false)
		await _picture(label + "_old")
		_switch(true, true)
		await _picture(label + "_cast")
		_switch(true)
		await _picture(label + "_new")
		var case: MeshInstance3D = _switch_node.get_node("Housing")
		var matte := StandardMaterial3D.new()
		matte.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		case.material_override = matte
		matte.albedo_color = Color.BLACK
		await _picture(label + "_dark")
		matte.albedo_color = Color.WHITE
		await _picture(label + "_bright")
		case.material_override = null
		await _picture(label + "_restore")
	else:
		for active: bool in [false, true, true, false]:
			_switch(active)
			readings.append(await _batch(active))
		_switch(true)
		for block: Dictionary in readings:
			var first: Dictionary = readings[1] if block.active else readings[0]
			u.check(
					block.wall_ms.median > 0
					and block.calls > 0
					and block.calls == first.calls
					and block.faces == first.faces,
					label + " repeatable blocks"
			)
		var extra: int = readings[1].calls - readings[0].calls
		u.check(extra <= 0, label + " instrument draw budget")
		u.check(readings[1].faces - readings[0].faces == _delta, label + " relief reached renderer")
	u.check(_lens.global_transform.is_equal_approx(camera), label + " stable eye")
	u.check(not _axle.visible and _glass.material_override == _finish, label + " assembly restored")
	for i in _parts.size():
		u.check(
				_parts[i].mesh == _after[i]
				and _parts[i].transform == _placed[i]
				and _parts[i].get_active_material(0) == _coats[i],
				label + " restored"
		)
	_budget[label] = { "eye": _xyz(camera.origin), "target": _xyz(target), "blocks": readings }
	paused = false


func _check_state(tag: String, color: Color, energy: float, progress: float) -> void:
	var bulb: MeshInstance3D = _switch_node.get_node("Lamp")
	var glass: StandardMaterial3D = bulb.material_override
	var lamp: OmniLight3D = _switch_node.get_node("LampLight")
	u.check(
			glass.resource_local_to_scene
			and glass.emission_enabled
			and glass.emission.is_equal_approx(color)
			and glass.emission_energy_multiplier <= 0.3
			and glass.albedo_color.is_equal_approx(color),
			tag + " isolated glass"
	)
	u.check(
			is_equal_approx(lamp.light_energy, energy) and lamp.light_color.is_equal_approx(color),
			tag + " lamp state"
	)
	u.check(is_equal_approx(_switch_node.arm_progress(), progress), tag + " travel")


func _signal_pair(tag: String, inherited: Color) -> void:
	# Pause the room and step only the glass and pool between frames.
	# The same arm, ring, new guard and unmodified mission stay in view.
	paused = true
	var eye: Transform3D = _lens.global_transform
	var live_color: Color = _pool.light_color
	_original_glass.albedo_color = inherited
	_glass.material_override = _original_glass
	_glass.mesh = _original_lens
	_pool.light_color = inherited
	_pool.omni_range = 2.2
	_pool.omni_attenuation = 1.0
	await _picture(tag + "_old")
	_glass.mesh = _lens_mesh
	_glass.material_override = _finish
	_pool.light_color = live_color
	_pool.omni_range = _range
	_pool.omni_attenuation = _falloff
	await _picture(tag)
	u.check(_lens.global_transform.is_equal_approx(eye), tag + " fixed lens")
	paused = false


func _motion_check() -> void:
	_switch_node.pulled.connect(func() -> void: _pulls += 1)
	_check_state("locked", _switch_node.locked_color, 0.15, 0.0)
	u.check(not _switch_node.interact(player) and _pulls == 0, "locked interaction")
	_switch_node.set_enabled(true)
	_check_state("ready", _switch_node.ready_color, 0.9, 0.0)
	if _pictures:
		await _signal_pair("ready", Color(1.0, 0.22, 0.12))
	u.check(_switch_node.interact(player), "start the real pull")
	u.check(not _switch_node.interact(player) and _pulls == 1, "one clunk per pull")
	var handle_node: MeshInstance3D = _switch_node.get_node("Arm/Grip")
	var last: float = 0.0
	var samples: Array = []
	var middle: bool = false
	for i in 120:
		await RenderingServer.frame_post_draw
		var progress: float = _switch_node.arm_progress()
		var pos: Vector3 = _switch_node.to_local(handle_node.global_position)
		u.check(progress >= last and pos.z > 0.60 and pos.y >= 0.64, "handle clear of case")
		samples.append([progress, _xyz(pos)])
		if progress >= 0.45 and not middle:
			middle = progress < 0.75
			if _pictures:
				var image: Image = root.get_texture().get_image()
				u.check(image.save_png(u.out_dir.path_join("swing.png")) == OK, "mid-pull")
		last = progress
		if last >= 0.99999:
			break
	u.data["travel"] = samples
	u.check(middle and mission.phase == &"bridge", "crossed centre and started bridge")
	_check_state("used", _switch_node.used_color, 0.9, 1.0)
	if _pictures:
		await _signal_pair("used", Color(0.3, 1.0, 0.45))
	_switch_node.reset_lever()
	_check_state("reset", _switch_node.ready_color, 0.9, 0.0)
	_switch_node.mark_used()
	_check_state("restored", _switch_node.used_color, 0.9, 1.0)
	u.check(_pulls == 1, "restore does not replay the interaction")
