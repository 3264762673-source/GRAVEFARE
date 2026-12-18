extends SceneTree
## Independent single-object exercise. No level, player, network or input changes.

const ROOT: String = "res://game/induction/yard/"
const OBJECTS: Array[String] = [
	"Filaments",
	"Cargo",
	"Chain",
	"Lamp",
	"Valve",
	"Tread",
	"Runoff",
	"Meter",
	"Dockets",
	"Turbine",
	"Semaphore",
	"Beacon",
	"Lock",
]
const FRAMES: Array[int] = [6, 13, 15, 12, 23, 14, 23, 17, 34, 37, 35, 23, 25]
var _checks: int
var _errors: Array[String] = []
var _draw: bool
var _out: String = "res://tmp/answer/yard/stills/"
var _layer: Node3D
var _lens: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _check(v: bool, label: String) -> void:
	_checks += 1
	if not v:
		_errors.append(label)
		print("FIELD_YARD_FAILURE ", label)


func _run() -> void:
	_layer = Node3D.new()
	root.add_child(_layer)
	_draw = DisplayServer.get_name() != "headless"
	if _draw:
		var directory: String = OS.get_environment("CHECK_OUT")
		if not directory.is_empty():
			_out = directory.path_join("stills") + "/"
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
		_lens = Camera3D.new()
		_layer.add_child(_lens)
		_lens.fov = 42.0
		var lamp := DirectionalLight3D.new()
		_layer.add_child(lamp)
		lamp.rotation_degrees = Vector3(-38, 48, 0)
		lamp.light_color = Color("f2d7be")
		lamp.light_energy = 1.27
		var rim := DirectionalLight3D.new()
		_layer.add_child(rim)
		rim.rotation_degrees = Vector3(-12, -107, 0)
		rim.light_color = Color("6cbcf9")
		rim.light_energy = 1.28
		var floor_mesh := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(12, 12)
		floor_mesh.mesh = plane
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("23323c")
		floor_mesh.material_override = mat
		_layer.add_child(floor_mesh)
	_lens_setup()
	_check(load(ROOT + "yard.gd").can_instantiate(), "swing adapter parses")
	for i in OBJECTS.size():
		await _mechanism(i)
	await _adapter()
	await _obstruction()
	_layer.queue_free()
	for n in 3:
		await process_frame
	print(
			"FIELD_YARD_RESULT checks=%d objects=%d failures=%d"
			% [_checks, OBJECTS.size(), _errors.size()]
	)
	quit(0 if _errors.is_empty() else 1)


func _lens_setup() -> void:
	if _draw:
		_lens.position = Vector3(1, 1.95, 3.35)
		_lens.look_at(Vector3.UP * 1.0)


func _capture(name: String) -> void:
	if not _draw:
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	_check(image.save_png(_out + name + ".png") == OK, "saved " + name)


func _instance(i: int) -> Node3D:
	var scene: PackedScene = load(ROOT + OBJECTS[i] + ".tscn")
	var obj: Node3D = scene.instantiate()
	_layer.add_child(obj)
	return obj


func _mechanism(i: int) -> void:
	var obj: Node3D = _instance(i)
	var label: String = OBJECTS[i]
	var copy: Node3D = _instance(i)
	copy.hide()
	_check(
			obj.kind == i and obj.material_override.get_shader_parameter(&"kind") == i,
			label + " shader mapping"
	)
	_check(obj.material_override != copy.material_override, label + " independent state")
	_check(
			obj.mesh == copy.mesh and obj.mesh.get_surface_count() == 1,
			label + " single shared mesh"
	)
	copy.queue_free()
	_check(
			obj.get_node("Cue").bus == &"SFX" and obj.get_node("Cue").stream != null,
			label + " local cue"
	)
	if _draw:
		_lens_setup()
		if i in [0, 1, 5, 6, 8]:
			_lens.position = Vector3(1, 1.44, 2.25)
			_lens.look_at(Vector3.UP * 0.30)
		if i == 2:
			_lens.position = Vector3(1, 1.80, 4.55)
			_lens.look_at(Vector3.UP * 2.25)
		if i == 9:
			_lens.look_at(Vector3.UP * 1.68)
	await physics_frame
	var far := Vector3(0, 0, 6)
	var dt: float = 1.0 / 60.0
	var rest: Vector4 = obj.material_override.get_shader_parameter(&"motion")
	var near := Vector3(0.14, 0, 0.14)
	obj.advance(far, dt)
	obj.advance(Vector3(0, 1.8, 0), dt)
	_check(not obj.inside and obj.entries == 0, label + " height and range")
	var hand := Vector3(0, 0, 1.5)
	_check(not obj.swipe(hand, Vector3.BACK, 2.7, 0.96), label + " rear rejected")
	_check(not obj.swipe(far, Vector3.FORWARD, 2.7, 0.96), label + " distant rejected")
	await _capture(label + "_still")
	obj.advance(near, dt)
	if i == 1:
		_check(not obj.inside and not obj.broken, "walk-by is safe")
		_check(obj.swipe(hand, Vector3.FORWARD, 2.7, 0.96), "cargo collapses in cone")
		_check(obj.broken and not obj.swipe(hand, Vector3.FORWARD, 2.7, 0.96), "single break")
	else:
		_check(obj.inside and obj.entries == 1, label + " entry")
	_check(obj.get_node("Cue").playing, label + " audio onset")
	for t in FRAMES[i] - 1:
		obj.advance(near, dt)
	_check(obj.material_override.get_shader_parameter(&"motion") != rest, label + " motion")
	if i == 4:
		_check(obj.get_node("Steam").visible, "vent cloud reaches nozzle")
	if i == 3:
		var spill: float = obj.get_node("Spill").light_energy
		for t in 8:
			obj.advance(near, dt)
		_check(
				absf(spill - obj.get_node("Spill").light_energy) > 0.04,
				"real light follows contact flicker"
		)
	await _capture(label + "_active")
	for frame in 160:
		obj.advance(near, dt)
	_check(obj.entries == (0 if i == 1 else 1), label + " no chatter")
	_check(
			obj.swipe(hand, Vector3.FORWARD, 2.7, 0.96) == (i in [0, 2, 8]),
			label + " swipe selectivity"
	)
	for frame in 210:
		obj.advance(far, dt)
	_check(not obj.inside and obj.drive == (1.0 if i == 1 else 0.0), label + " exit")
	obj.advance(near, dt)
	_check(obj.entries == (0 if i == 1 else 2), label + " rearm")
	obj.queue_free()
	await process_frame


func _obstruction() -> void:
	var obj: Node3D = _instance(0)
	var block := StaticBody3D.new()
	var hit := CollisionShape3D.new()
	var plate := BoxShape3D.new()
	plate.size = Vector3(2, 2, 0.12)
	hit.shape = plate
	block.add_child(hit)
	_layer.add_child(block)
	block.position = Vector3(0, 1, 0.5)
	await physics_frame
	await physics_frame
	obj.advance(Vector3(0, 0, 1.1), 0.016)
	_check(not obj.inside, "wall blocks passive interaction")
	_check(not obj.swipe(Vector3(0, 0, 1.1), Vector3.FORWARD, 2.8, 0.96), "wall blocks impulse")


func _adapter() -> void:
	var fixture := Workshop.new()
	fixture.name = "Mission"
	_layer.add_child(fixture)
	var actor := Visitor.new()
	fixture.add_child(actor)
	fixture.player = actor
	actor.position = Vector3(0, 0, 1.7)
	var system := Inventory.new()
	actor.add_child(system)
	actor.weapons = system
	var data: Resource = load("res://game/v2/weapons/chainsword.tres")
	system.current = data
	var monitor := Node3D.new()
	monitor.set_script(load(ROOT + "yard.gd"))
	var box: Node3D = load(ROOT + "Cargo.tscn").instantiate()
	monitor.add_child(box)
	_layer.add_child(monitor)
	monitor.set_physics_process(false)
	await physics_frame
	_check(monitor.units.size() == 1, "all placed children registered")
	var events: Node = root.get_node("CombatEvents")
	_check(events.is_connected(&"melee_swung", monitor._swing), "listening to existing event")
	system.swinging = true
	system.swing_left = data.swing_time
	monitor._swing(data.id)
	monitor._physics_process(0.016)
	_check(not box.broken, "windup leaves prop intact")
	system.swing_left -= data.hit_time + 0.001
	actor.locked = true
	monitor._physics_process(0.016)
	actor.locked = false
	monitor._physics_process(0.016)
	_check(not box.broken, "interrupted motion loses contact")
	monitor._swing(&"different_id")
	monitor._physics_process(0.016)
	_check(not box.broken, "mismatched event ignored")
	monitor._swing(data.id)
	actor.rotation.y = PI
	monitor._physics_process(0.016)
	_check(not box.broken, "facing sampled at impact")
	actor.rotation.y = 0.0
	monitor._swing(data.id)
	monitor._physics_process(0.016)
	_check(box.broken and box.strikes == 1, "authored contact sampled once")
	monitor.queue_free()
	fixture.queue_free()
	await process_frame


class Inventory extends Node:
	var swinging: bool
	var swing_left: float
	var current: Resource


class Visitor extends Node3D:
	var alive: bool = true
	var locked: bool
	var weapons: Inventory

	func forward_dir() -> Vector3:
		return -global_basis.z


class Workshop extends Node:
	var player: Visitor
