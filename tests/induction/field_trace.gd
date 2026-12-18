extends "res://tests/induction/field_budget_ride.gd"
## Extend field_budget_ride with the draw interval and a four-frame window of
## authored events around each late frame. Scene additions, resource ids and
## visibility changes are observations, never proof of shader compilation.

var changes: Dictionary = {}
var history: Array[Array] = []
var drawing: int
var timeline_file: FileAccess
var seen_meshes: Dictionary = {}
var plume: CPUParticles3D
var old_plume: bool = false
var old_door: bool = false


func _play() -> void:
	var bus: Node = root.get_node("CombatEvents")
	for entry: Dictionary in bus.get_signal_list():
		var id: StringName = entry.name
		if id in [&"enemy_state_changed", &"enemy_cue", &"enemy_attack"]:
			bus.connect(id, _note_enemy.bind(id))
		elif (
				id
				in [
					&"weapon_fired",
					&"melee_swung",
					&"hit_landed",
					&"surface_hit",
					&"enemy_killed",
					&"explosion",
					&"player_damaged",
					&"execution_started",
					&"pickup_collected",
					&"reload_started",
					&"door_opened",
					&"level_finished",
					&"execution_finished",
					&"player_healed",
					&"overclock_started",
					&"overclock_ended",
				]
		):
			bus.connect(
					id,
					_note_change.bind(id).unbind(entry.args.size()) if entry.args.size() > 0
					else _note_change.bind(id)
			)
	timeline_file = FileAccess.open(u.out_dir.path_join("trace.jsonl"), FileAccess.WRITE)
	if timeline_file == null:
		u.check(false, "could not create trace file")
		return
	RenderingServer.frame_pre_draw.connect(_before_draw)
	for n: Node in root.find_children("*", "GeometryInstance3D", true, false):
		_watch_shape(n)
	await super._play()
	RenderingServer.frame_pre_draw.disconnect(_before_draw)
	u.data["unique_meshes_added"] = seen_meshes.size()
	timeline_file.close()
	timeline_file = null


func _note_change(item: StringName) -> void:
	changes[item] = true


func _note_enemy(enemy: Node3D, moment: StringName, id: StringName) -> void:
	var kind: StringName = &"unknown"
	if is_instance_valid(enemy):
		var data: Resource = enemy.get(&"data") as Resource
		if data != null:
			kind = data.get(&"id")
	_note_change(StringName("%s:%s:%s" % [id, kind, moment]))


func _add_lamp(node: Node) -> void:
	super._add_lamp(node)
	if timeline_file == null:
		return
	if not node.scene_file_path.is_empty():
		_note_change(node.scene_file_path.get_file().get_basename())
	if node is GeometryInstance3D:
		_watch_shape(node)
	if node is CPUParticles3D and node.name == &"CorePlume":
		plume = node
	if node is MeshInstance3D and node.mesh:
		var key: String = str(node.mesh.get_rid())
		if not seen_meshes.has(key):
			seen_meshes[key] = true
			_note_change(StringName("new:" + str(node.get_parent().name) + "/" + str(node.name)))


func _watch_shape(node: GeometryInstance3D) -> void:
	var listener: Callable = _switch_shape.bind(node)
	if not node.visibility_changed.is_connected(listener):
		node.visibility_changed.connect(listener)


func _switch_shape(node: GeometryInstance3D) -> void:
	if timeline_file == null or not is_instance_valid(node) or not node.is_inside_tree():
		return
	var shown: String = "+" if node.is_visible_in_tree() else "-"
	var n: Node = node.get_parent()
	var tag: String = str(n.name) + "/" + str(node.name)
	if tag.begins_with("@") and n.get_parent() != null:
		tag = str(n.get_parent().name) + "/pool"
	elif node.name.begins_with("@"):
		tag = str(n.name) + "/" + node.get_class()
	_note_change(StringName(shown + tag))


func _before_draw() -> void:
	drawing = Time.get_ticks_usec()
	if is_instance_valid(plume) and plume.emitting != old_plume:
		old_plume = plume.emitting
		_note_change(&"PlumeOn" if old_plume else &"PlumeOff")
	if is_instance_valid(_controller) and _controller.has_method(&"_to_core"):
		var open: bool = _controller.core_door.is_open()
		if open != old_door:
			_note_change(&"DoorOpen" if open else &"DoorShut")
			old_door = open


func _record_frame() -> void:
	var now: int = Time.get_ticks_usec()
	var delta: float = snappedf((now - _previous) * 0.001, 0.01)
	var later: int = _late.size()
	super._record_frame()
	if timeline_file != null:
		history.append(
				[
					Time.get_ticks_msec(),
					delta,
					snappedf((now - drawing) * 0.001, 0.01),
					changes.keys(),
				]
		)
		if history.size() > 4:
			history.pop_front()
		if _late.size() > later:
			timeline_file.store_line(JSON.stringify([_late.back(), history]))
			timeline_file.flush()
	changes.clear()
