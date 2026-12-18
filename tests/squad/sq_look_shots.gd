extends SceneTree
## SQ-LOOK fixed-camera captures for before/after lighting comparisons. For every squad map:
## a shoulder view behind SquadStart_1 and a view onto TeleporterSite_1 (arena: two fixed views).
## Rendered run (not --headless):
##   engine-cli check run --project <worktree> --script <worktree>/tests/squad/sq_look_shots.gd --label look-shots --resolution 1280x720 -- <prefix>
## Prints SQ_LOOK_SHOTS_RESULT shots=N failures=M.

const MAPS: Array[Dictionary] = [
	{"scene": "res://game/squad/maps/map01_neon/Map01Neon.tscn", "label": "map01"},
	{"scene": "res://game/squad/maps/map02_dataport/Map02Dataport.tscn", "label": "map02"},
	{"scene": "res://game/squad/maps/map03_garden/Map03Garden.tscn", "label": "map03"},
	{"scene": "res://game/squad/maps/map04_junkyard/Map04Junkyard.tscn", "label": "map04"},
	{"scene": "res://game/squad/maps/arena_core/ArenaCore.tscn", "label": "arena"},
]

var _out: String = OS.get_environment("CHECK_OUT")
var _shots: Array[String] = []
var _failures: Array[String] = []
var _prefix: String = "shot"


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		_prefix = args[0]
	_run.call_deferred()


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _shot(shot_name: String) -> void:
	if DisplayServer.get_name() == "headless" or _out.is_empty():
		return
	await RenderingServer.frame_post_draw
	var path: String = _out.path_join(shot_name + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	_shots.append(path)


## Camera poses shared with sq_look_check.gd: [eye, target] pairs for the play and node views.
static func views(map: Node3D, arena: bool) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	if arena:
		out.append(PackedVector3Array([Vector3(0.0, 6.0, 26.0), Vector3(0.0, 1.5, 0.0)]))
		out.append(PackedVector3Array([Vector3(14.0, 4.0, 10.0), Vector3(0.0, 1.0, 0.0)]))
		return out
	var start: Node3D = (map.call(&"squad_starts") as Array)[0] as Node3D
	var fwd: Vector3 = -start.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var base: Vector3 = start.global_position
	out.append(PackedVector3Array([base - fwd * 3.5 + Vector3.UP * 2.3 + fwd.cross(Vector3.UP) * 1.0,
			base + fwd * 20.0 + Vector3.UP * 1.0]))
	var site: Node3D = (map.call(&"teleporter_sites") as Array)[0] as Node3D
	var to_site: Vector3 = site.global_position - base
	to_site.y = 0.0
	to_site = to_site.normalized() if to_site.length() > 0.01 else Vector3.FORWARD
	out.append(PackedVector3Array([site.global_position - to_site * 9.0 + Vector3.UP * 3.5,
			site.global_position + Vector3.UP * 1.0]))
	return out


func _run() -> void:
	for cfg: Dictionary in MAPS:
		var packed: PackedScene = load(String(cfg["scene"])) as PackedScene
		if packed == null:
			_failures.append(String(cfg["label"]) + " loads")
			continue
		var map: Node3D = packed.instantiate() as Node3D
		root.add_child(map)
		await _frames(6)
		var cam := Camera3D.new()
		cam.fov = 60.0
		cam.far = 3000.0
		map.add_child(cam)
		cam.make_current()
		var poses: Array[PackedVector3Array] = views(map, String(cfg["label"]) == "arena")
		for i in poses.size():
			cam.global_position = poses[i][0]
			cam.look_at(poses[i][1], Vector3.UP)
			await _frames(8)
			await _shot("%s_%s_%s" % [_prefix, String(cfg["label"]), "play" if i == 0 else "node"])
		map.queue_free()
		await _frames(3)
	print("SQ_LOOK_SHOTS_RESULT shots=%d failures=%d" % [_shots.size(), _failures.size()])
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "shots": _shots, "failures": _failures}))
		file.close()
	quit(0 if _failures.is_empty() else 1)
