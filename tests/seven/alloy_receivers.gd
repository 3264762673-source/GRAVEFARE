extends SceneTree
## Repeated transitions and two instances of the actual hand scene. An
## unlit reference and a separate level must both ignore the first window.

const Util = preload("res://tests/doom/check_util.gd")
const SLEEVE: NodePath = ^"Hand/Model/Skeleton3D/Cuff/Sleeve"
const ARM: NodePath = ^"Hand/Model/Skeleton3D/Arms"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u: RefCounted = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/alloy/receivers")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	var fixture: PackedScene = load("res://tests/seven/alloy_receivers.tscn")
	var a: Node3D = fixture.instantiate()
	var b: Node3D = fixture.instantiate()
	root.add_child(a)
	root.add_child(b)
	var left: Node = a.get_node("Receiver")
	var right: Node = b.get_node("Receiver")
	var before: Material = a.get_node(SLEEVE).material_override
	var liner: Material = a.get_node(ARM).material_override
	var first: Node = a.get_node("Nave")
	var hall: Node = first.get_node("GlassHall")
	hall.set_window_enabled(false)
	left.bind_level(first)
	right.bind_level(b.get_node("Mill"))
	var plate: ShaderMaterial = a.get_node(SLEEVE).material_override
	var receiver: ShaderMaterial = b.get_node(SLEEVE).material_override
	var skin: ShaderMaterial = a.get_node(ARM).material_override
	u.check(plate != before and skin != liner, "both finishes applied")
	u.check(plate != receiver, "two independent actors")
	u.check(plate.get_shader_parameter(&"alloy_region") == 1, "first hall")
	u.check(receiver.get_shader_parameter(&"alloy_region") == 2, "second hall")
	u.check(not plate.get_shader_parameter(&"relay_window"), "initial switch sampled")
	u.check(receiver.get_shader_parameter(&"relay_window"), "separate window unaffected")
	left.show_mask(4)
	u.check(skin.get_shader_parameter(&"alloy_preview") == 4, "skin mask")
	u.check(plate.get_shader_parameter(&"alloy_preview") == 4, "plate mask")
	u.check(receiver.get_shader_parameter(&"alloy_preview") == 0, "neighbour remains lit")
	hall.set_window_enabled(true)
	u.check(plate.get_shader_parameter(&"relay_window"), "signal reopens aperture")
	for i in 3:
		left.bind_level(first)
	u.check(hall.get_signal_connection_list(&"window_changed").size() == 1, "single subscription")
	left.bind_level(a.get_node("Mill"))
	hall.set_window_enabled(false)
	u.check(hall.get_signal_connection_list(&"window_changed").is_empty(), "old hall detached")
	u.check(plate.get_shader_parameter(&"relay_window"), "old signal has no effect")
	u.check(skin.get_shader_parameter(&"alloy_region") == 2, "reused sleeve enters new hall")
	left.set_enabled(false)
	u.check(a.get_node(SLEEVE).material_override == before, "original cuff restored")
	u.check(a.get_node(ARM).material_override == liner, "original atlas restored")
	left.set_enabled(true)
	left.bind_level(null)
	u.check(a.get_node(SLEEVE).material_override == before, "clean exit to other mode")
	u.check(plate.get_shader_parameter(&"alloy_region") == 0, "zone cleared")
	u.check(plate.get_shader_parameter(&"alloy_preview") == 0, "preview cleared")
	a.queue_free()
	b.queue_free()
	await process_frame
	await process_frame
	u.finish("ALLOY_RECEIVERS_RESULT")
