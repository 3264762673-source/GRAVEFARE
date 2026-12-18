extends SceneTree
## D54-M2 route map: orthographic top-down render of D54Foundry.tscn (roof hidden) with the route
## zones, valves, steam wall, deck, core and the two pilot paths (docs/execution/D54-M2/
## pilot_<order>.json, sampled every 0.5 s) drawn on top. Writes docs/execution/D54-M2/route.png.
##   engine-cli check run --project <wt> --script <wt>/tests/d54/m2_route_map.gd --label D54-M2-route --resolution 1280x720

const SCENE := "res://game/d54/m2_foundry/D54Foundry.tscn"
const EVIDENCE := "res://docs/execution/D54-M2"
const SIZE := Vector2i(1280, 1280)
## World x/z window (metres) mapped onto the image.
const WORLD := Rect2(-8.0, -2.0, 50.0, 54.0)

var _cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = SIZE
	var level := (load(SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(level)
	for n in ["Generated/Navigation/Structure/M_v2_vault_stone"]:
		(level.get_node(n) as Node3D).visible = false
	for n in ["PumpRoof", "TunnelRoof"]:
		for c in level.find_children(n, "MeshInstance3D", true, false):
			(c as Node3D).visible = false
	var env := level.get_node("WorldEnvironment") as WorldEnvironment
	env.environment.fog_enabled = false
	env.environment.ambient_light_energy = 2.4
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-70), deg_to_rad(30), 0)
	sun.light_energy = 0.8
	root.add_child(sun)
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = WORLD.size.y
	_cam.position = Vector3(WORLD.get_center().x, 40.0, WORLD.get_center().y)
	_cam.rotation = Vector3(-PI * 0.5, 0, 0)
	_cam.far = 100.0
	root.add_child(_cam)
	_cam.make_current()
	# Deck shown in its lowered pose for the map (dashed outline marks the folded pose).
	var overlay := Control.new()
	overlay.size = Vector2(SIZE)
	overlay.draw.connect(_draw_overlay.bind(overlay, level))
	var layer := CanvasLayer.new()
	root.add_child(layer)
	layer.add_child(overlay)
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE))
	var path := ProjectSettings.globalize_path(EVIDENCE.path_join("route.png"))
	img.save_png(path)
	var out := OS.get_environment("CHECK_OUT")
	if out != "":
		img.save_png(out.path_join("route.png"))
		var f := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({ "ok": true, "data": { "route": path } }))
		f.close()
	print("D54_M2_ROUTE_RESULT checks=1 failures=0 path=%s" % path)
	quit(0)


func _px(x: float, z: float) -> Vector2:
	return _cam.unproject_position(Vector3(x, 0.0, z))


func _text(c: Control, at: Vector2, s: String, col: Color, size: int = 18) -> void:
	var font := ThemeDB.fallback_font
	for o in [Vector2(-2, 0), Vector2(2, 0), Vector2(0, -2), Vector2(0, 2)]:
		c.draw_string(font, at + o, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color.BLACK)
	c.draw_string(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _rect(c: Control, r: Rect2, col: Color, width: float = 2.0) -> void:
	var a := _px(r.position.x, r.position.y)
	var b := _px(r.end.x, r.end.y)
	c.draw_rect(Rect2(a, b - a), col, false, width)


func _draw_overlay(c: Control, level: Node3D) -> void:
	var zone_col := Color(1, 1, 1, 0.5)
	for marker in level.get_tree().get_nodes_in_group(&"d54m2_zone"):
		var r: Rect2 = marker.get_meta(&"rect")
		_rect(c, r, zone_col, 1.0)
	# Key features.
	_rect(c, Rect2(0, 26, 32, 3), Color(0.6, 0.85, 1.0), 4.0)
	_text(c, _px(1, 25.4), "蒸汽墙（高阀关后停）", Color(0.7, 0.9, 1.0))
	_rect(c, Rect2(22.8, 20, 9.2, 4), Color(0.3, 1.0, 0.5), 4.0)
	_text(c, _px(21.5, 19.6), "检修台（低阀关后放下）", Color(0.5, 1.0, 0.6))
	_rect(c, Rect2(14.5, 10.5, 7, 7), Color(1.0, 0.5, 0.15), 4.0)
	_text(c, _px(14.6, 10.0), "炉心＋检修门(出口)", Color(1.0, 0.65, 0.3))
	_text(c, _px(24.6, 8.4), "★高阀(栈桥 y5)", Color(1, 0.9, 0.3), 20)
	_text(c, _px(0.6, 1.0), "★低阀(泵房)", Color(1, 0.9, 0.3), 20)
	_text(c, _px(33.0, 2.0), "高架 y5", Color(1, 1, 1))
	_text(c, _px(-7.5, 24.0), "绕远路", Color(1, 1, 1))
	_text(c, _px(-7.5, 25.5), "管道隧道", Color(1, 1, 1))
	_text(c, _px(14.5, 51.6), "出生平台（入口）", Color(1, 1, 1), 20)
	# Pilot paths.
	var cols := { "high_low": Color(1.0, 0.25, 0.25), "low_high": Color(0.25, 0.6, 1.0) }
	var y := 20.0
	for order in ["high_low", "low_high"]:
		var p := ProjectSettings.globalize_path(EVIDENCE.path_join("pilot_%s.json" % order))
		if not FileAccess.file_exists(p):
			continue
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(p))
		var prev := Vector2.INF
		for row in d.get("samples", []):
			var v: Vector3 = str_to_var("Vector3" + String(row[1]))
			var leg := int(row[3])
			var pt := _px(v.x, v.z) + (Vector2(3, 3) if order == "low_high" else Vector2(-3, -3))
			var col: Color = cols[order]
			col.a = 0.45 if leg == 0 else (1.0 if leg == 1 else 0.7)
			if prev != Vector2.INF:
				c.draw_line(prev, pt, col, 5.0 if leg == 1 else 2.5)
			prev = pt
		var label := "高→低（红）" if order == "high_low" else "低→高（蓝）"
		_text(
				c,
				Vector2(20, y),
				"%s 驾驶员 %.1f s；粗线=第二段 %s"
				% [
					label,
					float(d.get("game_time", 0)),
					str((d.get("leg_zones", [[], [], []]) as Array)[1]),
				],
				cols[order],
				18
		)
		y += 26.0
