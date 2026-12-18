extends SceneTree
## D54-M1 route map: orthographic top-down render of D54Belfry.tscn (vaults / ceilings hidden) with
## the route, encounters (first view, first strafe space, first enemy direction, way out) and the
## pilot trail (docs/execution/D54-M1/pilot.json) drawn on top. Writes docs/execution/D54-M1/route.png.
##   engine-cli check run --project <wt> --script <wt>/tests/d54/m1_route_map.gd --label D54-M1-route

const SCENE := "res://game/d54/m1_belfry/D54Belfry.tscn"
const EVIDENCE := "res://docs/execution/D54-M1"
const SIZE := Vector2i(1280, 1280)
## World x/z window (metres) mapped onto the image.
const WORLD := Rect2(-1.0, -1.0, 62.0, 52.0)

var _cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = SIZE
	var level := (load(SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(level)
	for n in ["Generated/Ceilings", "Generated/Lights", "Generated/HallBands"]:
		var node := level.get_node_or_null(n) as Node3D
		if node != null:
			node.visible = false
	for c in level.find_children("*_Upper", "Node3D", true, false):
		(c as Node3D).visible = false
	var bell := level.get_node_or_null("Belfry/Bell") as Node3D
	if bell != null:
		bell.visible = false
	for n in ["Beam", "BeamStrap"]:
		var b := level.find_child(n, true, false) as Node3D
		if b != null:
			b.visible = false
	var env := level.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if env != null:
		env.environment.fog_enabled = false
		env.environment.ambient_light_energy = 2.4
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-70), deg_to_rad(30), 0)
	sun.light_energy = 0.8
	root.add_child(sun)
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = WORLD.size.y
	_cam.position = Vector3(WORLD.get_center().x, 30.0, WORLD.get_center().y)
	_cam.rotation = Vector3(-PI * 0.5, 0, 0)
	_cam.far = 60.0
	root.add_child(_cam)
	_cam.make_current()
	var overlay := Control.new()
	overlay.size = Vector2(SIZE)
	overlay.draw.connect(_draw_overlay.bind(overlay))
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
		f.store_string(JSON.stringify({"ok": true, "data": {"route": path}}))
		f.close()
	print("D54_M1_ROUTE_RESULT checks=1 failures=0 path=%s" % path)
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


func _arrow(c: Control, from: Vector2, to: Vector2, col: Color, width: float = 4.0) -> void:
	var a := _px(from.x, from.y)
	var b := _px(to.x, to.y)
	c.draw_line(a, b, col, width)
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x)
	c.draw_colored_polygon(PackedVector2Array([b, b - d * 16 + n * 8, b - d * 16 - n * 8]), col)


func _draw_overlay(c: Control) -> void:
	var route := Color(1.0, 0.9, 0.3)
	var danger := Color(1.0, 0.35, 0.3)
	var good := Color(0.4, 1.0, 0.55)
	var info := Color(0.6, 0.85, 1.0)
	# Chasm and bridge.
	_rect(c, Rect2(18, 21, 24, 6), danger, 4.0)
	_text(c, _px(18.5, 20.4), "断桥坑（4 m 深，闪避过不去）", danger)
	_rect(c, Rect2(28.5, 21, 3, 6), good, 3.0)
	_text(c, _px(32.0, 24.6), "桥（拉闸后升起落位）", good)
	# Landmarks.
	_text(c, _px(26.0, 9.0), "★中继台＋钟（地标）", route, 20)
	_text(c, _px(26.0, 5.2), "钟楼后门（出口）", good, 18)
	_text(c, _px(25.0, 47.5), "出生（入口）", Color.WHITE, 20)
	_text(c, _px(12.4, 27.0), "★桥闸拉杆", route, 20)
	# Route.
	_arrow(c, Vector2(28.5, 43.0), Vector2(17.5, 40.5), route)
	_arrow(c, Vector2(15.0, 40.5), Vector2(8.0, 34.0), route)
	_arrow(c, Vector2(8.0, 33.0), Vector2(8.0, 27.0), route)
	_arrow(c, Vector2(9.5, 25.5), Vector2(15.0, 25.5), route)
	_arrow(c, Vector2(14.0, 27.5), Vector2(15.5, 34.5), Color(1.0, 0.9, 0.3, 0.7), 3.0)
	_arrow(c, Vector2(17.5, 34.5), Vector2(29.0, 30.0), Color(1.0, 0.9, 0.3, 0.7), 3.0)
	_arrow(c, Vector2(30.0, 29.5), Vector2(30.0, 13.5), route)
	_arrow(c, Vector2(30.0, 12.0), Vector2(30.0, 5.0), good)
	# Encounters.
	_text(c, _px(21.0, 16.4), "E1 对岸吐酸 ×3（入口可射）", danger)
	_text(c, _px(2.0, 12.0), "E2 侧廊近战群 ×8 ↓迎面冲出", danger)
	_text(c, _px(0.5, 45.0), "E2 打穿后：南口(行13)宽出口回大厅", good, 16)
	_text(c, _px(0.5, 31.0), "横移空间：廊宽 9 m", info, 16)
	_text(c, _px(42.5, 14.0), "E3 守中继：右廊→", danger)
	_text(c, _px(10.0, 6.0), "E3 左龛→", danger)
	_text(c, _px(31.5, 44.5), "E3 桥对岸＋精英", danger)
	_text(c, _px(33.0, 33.0), "E4 钟响后：南岸一波", danger)
	_text(c, _px(33.0, 34.6), "（异种×8＋自爆×2，过桥来）", danger, 16)
	_text(c, _px(33.0, 17.0), "横移：祭坛前 10×6 m", info, 16)
	# Pilot trail.
	var p := ProjectSettings.globalize_path(EVIDENCE.path_join("pilot.json"))
	if FileAccess.file_exists(p):
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(p))
		var prev := Vector2.INF
		for row in d.get("trail", []):
			var v: Vector3 = str_to_var("Vector3" + String(row[1]))
			var pt := _px(v.x, v.z)
			if prev != Vector2.INF and prev.distance_to(pt) < 120.0:
				c.draw_line(prev, pt, Color(0.3, 0.7, 1.0, 0.8), 2.5)
			prev = pt
		_text(c, Vector2(20, 26), "蓝线＝驾驶员真实输入通关轨迹 %.1f s，阵亡 %d" % [float(d.get("game_time", 0)), (d.get("deaths", []) as Array).size()], Color(0.4, 0.75, 1.0))
