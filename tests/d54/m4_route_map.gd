extends SceneTree
## D54-M4 route map: orthographic top-down render of D54Reliquary.tscn (roofs hidden) with the ring
## route, encounters (first enemy direction, strafe space, wave entrances, seals), machines and the
## pilot path (docs/execution/D54-M4/pilot.json, 0.5 s samples) drawn on top.
## Writes docs/execution/D54-M4/route.png.
##   engine-cli check run --project <wt> --script <wt>/tests/d54/m4_route_map.gd --label D54-M4-route --resolution 1280x720

const SCENE := "res://game/d54/m4_reliquary/D54Reliquary.tscn"
const EVIDENCE := "res://docs/execution/D54-M4"
const SIZE := Vector2i(1280, 1280)
## World x/z window (metres) mapped onto the image (square).
const CENTRE := Vector2(-1.0, 7.5)
const SPAN := 42.0

var _cam: Camera3D
var _font: Font = load("res://assets/fonts/noto-sans-sc/font.ttf") as Font


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = SIZE
	var level := (load(SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(level)
	(level.get_node("Generated/Navigation/Structure/M_v2_vault_stone") as Node3D).visible = false
	var env := level.get_node("WorldEnvironment") as WorldEnvironment
	env.environment.fog_enabled = false
	env.environment.ambient_light_energy = 2.6
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-70), deg_to_rad(30), 0)
	sun.light_energy = 0.8
	root.add_child(sun)
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = SPAN
	_cam.position = Vector3(CENTRE.x, 8.5, CENTRE.y)
	_cam.rotation = Vector3(-PI * 0.5, 0, 0)
	_cam.near = 0.1
	_cam.far = 80.0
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
	img.save_png(ProjectSettings.globalize_path(EVIDENCE.path_join("route.png")))
	var out := OS.get_environment("CHECK_OUT")
	if out != "":
		img.save_png(out.path_join("route.png"))
	print("D54_M4_ROUTE_RESULT checks=1 failures=0")
	quit()


func _px(w: Vector3) -> Vector2:
	return _cam.unproject_position(Vector3(w.x, 0.0, w.z))


func _label(c: Control, w: Vector3, text: String, color: Color, size: int = 17) -> void:
	var at := _px(w)
	c.draw_string_outline(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color.BLACK)
	c.draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _arrow(c: Control, a: Vector3, b: Vector3, color: Color, width: float = 4.0) -> void:
	var pa := _px(a)
	var pb := _px(b)
	c.draw_line(pa, pb, color, width)
	var d := (pb - pa).normalized()
	var n := Vector2(-d.y, d.x)
	c.draw_colored_polygon(PackedVector2Array([pb, pb - d * 16 + n * 8, pb - d * 16 - n * 8]), color)


func _box(c: Control, r: Rect2, color: Color) -> void:
	var a := _px(Vector3(r.position.x, 0, r.position.y))
	var b := _px(Vector3(r.end.x, 0, r.end.y))
	c.draw_rect(Rect2(a, b - a).abs(), color, false, 3.0)


func _draw_overlay(c: Control) -> void:
	var route := Color(1.0, 0.85, 0.2)
	var foe := Color(1.0, 0.3, 0.25)
	var mech := Color(0.4, 0.9, 1.0)
	var strafe := Color(0.45, 1.0, 0.5)
	var back := Color(1.0, 0.55, 0.1)
	# Pilot path.
	var pilot_path := ProjectSettings.globalize_path(EVIDENCE.path_join("pilot.json"))
	if FileAccess.file_exists(pilot_path):
		var pd: Variant = JSON.parse_string(FileAccess.get_file_as_string(pilot_path))
		if pd is Dictionary:
			var prev := Vector2.INF
			for row in (pd as Dictionary).get("samples", []):
				var ps := str(row[1]).trim_prefix("(").trim_suffix(")").split(",")
				if ps.size() < 3:
					continue
				var p := _px(Vector3(float(ps[0]), 0, float(ps[2])))
				if prev != Vector2.INF and prev.distance_to(p) < 120.0:
					c.draw_line(prev, p, Color(1, 1, 1, 0.6), 2.0)
				prev = p
	# Ring route (descending) and the lift return.
	var pts: Array[Vector3] = [
		Vector3(-5.5, 0, 14.5), Vector3(5.5, 0, 24.0), Vector3(5.5, 0, 14.0), Vector3(5.5, 0, 8.5),
		Vector3(8.5, 0, 8.0), Vector3(8.5, 0, -8.0), Vector3(-8.5, 0, -8.5), Vector3(-8.5, 0, 8.3),
		Vector3(7.8, 0, 8.6), Vector3(7.8, 0, -8.0), Vector3(-6.0, 0, -7.9), Vector3(-0.5, 0, 1.5),
	]
	for i in pts.size() - 1:
		_arrow(c, pts[i], pts[i + 1], route, 3.0)
	_arrow(c, Vector3(0.5, 0, 1.6), Vector3(0.5, 0, 10.8), back, 6.0)
	_arrow(c, Vector3(0.5, 0, 11.6), Vector3(0.5, 0, 18.0), back, 6.0)
	# Landmarks, machines, levels.
	_label(c, Vector3(-6.8, 0, 13.9), "出生（入口大厅 y0）", Color.WHITE)
	_label(c, Vector3(-4.5, 0, 26.4), "地标：彩窗＋雕像＋烛台", route, 19)
	_label(c, Vector3(-1.6, 0, 20.0), "撤离圈", strafe, 19)
	_label(c, Vector3(6.2, 0, 20.5), "坡道 0→5", Color.WHITE)
	_label(c, Vector3(0.0, 0, 7.3), "P0 井口 y5：俯见圣芯", Color.WHITE)
	_label(c, Vector3(10.3, 0, 1.0), "R1 5→2.5 / R3 0→-2.5", Color.WHITE)
	_label(c, Vector3(10.3, 0, -8.0), "P1 2.5 / P3 -2.5", Color.WHITE)
	_label(c, Vector3(-6.0, 0, -9.6), "R2 2.5→0 / R4 -2.5→-5（取芯后翻起）", Color.WHITE)
	_label(c, Vector3(-16.6, 0, -6.2), "P2 西走道 y0", Color.WHITE)
	_label(c, Vector3(-9.6, 0, 9.9), "格栅走道：先看见大厅", route)
	_label(c, Vector3(-2.2, 0, 0.6), "井底 y-5：圣芯 E", Color(1, 0.8, 0.35), 19)
	_label(c, Vector3(2.6, 0, 12.0), "货梯 -5→0", mech)
	_label(c, Vector3(-3.6, 0, 13.6), "拉杆＋格栅", mech)
	_label(c, Vector3(-16.6, 0, 4.0), "通电侧门/侧室", mech)
	_label(c, Vector3(4.0, 0, -6.0), "闸 R2", mech)
	_label(c, Vector3(5.6, 0, 6.2), "闸 R3", mech)
	# Encounters: wave entrances and first enemy direction.
	_arrow(c, Vector3(8.5, 0, -12.2), Vector3(8.5, 0, -7.5), foe)
	_label(c, Vector3(3.0, 0, -12.8), "① A1：异种3＋吐酸", foe)
	_arrow(c, Vector3(-12.2, 0, -0.5), Vector3(-8.0, 0, -0.5), foe)
	_label(c, Vector3(-16.6, 0, -2.0), "② A2：异种4", foe)
	_arrow(c, Vector3(5.5, 0, 12.0), Vector3(5.5, 0, 8.0), foe)
	_label(c, Vector3(6.3, 0, 12.6), "② 井口门：吐酸2", foe)
	_arrow(c, Vector3(-5.5, 0, 12.2), Vector3(-5.5, 0, 8.4), foe)
	_label(c, Vector3(-11.8, 0, 13.0), "③ A3 背后：异种4＋吐酸", foe)
	_arrow(c, Vector3(0, 0, 10.3), Vector3(0, 0, 6.0), foe)
	_label(c, Vector3(-4.4, 0, 5.4), "④ 坑口异种3 / ⑥ 重甲", foe)
	_arrow(c, Vector3(-13.0, 0, 1.0), Vector3(-6.5, 0, 1.0), foe)
	_label(c, Vector3(-16.6, 0, 2.6), "⑤ 侧门：异种6+4", foe)
	_label(c, Vector3(-5.5, 0, -4.2), "⑤ 飞翼2 井顶俯冲", foe)
	# Strafe spaces.
	_box(c, Rect2(-7, -7, 14, 14), strafe)
	_box(c, Rect2(-10, 7, 20, 3), strafe)
	_box(c, Rect2(-7, 13, 10, 9), strafe)
	c.draw_string_outline(_font, Vector2(16, 30), "黄：路线　白：驾驶员轨迹　红：敌人来向（①–⑥）　绿框：可横移空间　橙：货梯回程", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 6, Color.BLACK)
	c.draw_string(_font, Vector2(16, 30), "黄：路线　白：驾驶员轨迹　红：敌人来向（①–⑥）　绿框：可横移空间　橙：货梯回程", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color.WHITE)
