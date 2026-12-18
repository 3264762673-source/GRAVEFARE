extends SceneTree
## Three private billboards are created at each cue. Reparenting must retain
## their material and tint. A completed flare must release all three together.

const Test = preload("res://tests/doom/check_util.gd")
const Floor = preload("res://tests/induction/field_visual.tscn")
const Flare = preload("res://effects/v2_defence/TelegraphFlare.tscn")
const Glint = preload("res://effects/v2_defence/ParryBurst.tscn")

var _u: RefCounted
var _scene: Node3D
var _made: int
var _retired: int
var _freed: Array[WeakRef] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_u = Test.new(self)
	_scene = Floor.instantiate()
	root.add_child(_scene)
	_scene.get_node("Camera").current = true
	var sample: Node3D = _burst(Flare, &"red", 3)
	var original: Material = sample.get_node("Core").get_surface_override_material(0)
	_scene.remove_child(sample)
	_scene.add_child(sample)
	_u.check(sample.get_node("Core").get_surface_override_material(0) == original, "re-entry")
	original = null
	var cadence: int = 18
	for step: int in 132:
		await process_frame
		if step % cadence == 0:
			_burst(Glint, &"parried", 2)
	for step: int in 112:
		_burst(Flare, &"blue" if step % 2 == 0 else &"red", 3)
		for frame: int in cadence:
			await process_frame
	for frame: int in 128:
		await process_frame
	_u.check(_retired == _made, "all effects reach natural retirement")
	var live: int = 0
	for link: WeakRef in _freed:
		live += int(link.get_ref() != null)
	_u.check(live == 0, "no retained material")
	_u.data["started"] = _made
	_u.data["retired"] = _retired
	_u.data["private_materials"] = _freed.size()
	_scene.queue_free()
	await process_frame
	_u.finish("SPANWATCH_FLARE_RESULT")


func _burst(template: PackedScene, key: StringName, count: int) -> Node3D:
	var child: Node3D = template.instantiate()
	_scene.add_child(child)
	child.position = Vector3(0, 1.1, 2.5)
	child.play(key, _scene)
	var distinct: Dictionary = {}
	for beam: Node in child.get_children():
		if beam is MeshInstance3D and String(beam.name).begins_with("Core"):
			var mat: Material = beam.get_surface_override_material(0)
			distinct[mat.get_instance_id()] = true
			_freed.append(weakref(mat))
	_u.check(distinct.size() == count, "one instance per mesh")
	_made += 1
	child.tree_exited.connect(_exit.bind(child))
	return child


func _exit(item: Node3D) -> void:
	if item.is_queued_for_deletion():
		_retired += 1
