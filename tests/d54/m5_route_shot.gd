extends SceneTree
## D54-M5 top-down route map: loads D54Dawn.tscn under the real GameRoot, hides the wing roof,
## shoots it from an orthographic camera straight above and labels the route (overlook spawn, the
## yard and wing ways down, core cradle, lever, side gates, drawbridge, horde, the evac track, the
## exit, the far belfry direction and each encounter's first sight / strafe space / exit).
## Writes docs/execution/D54-M5/route.png. Prints D54_M5_ROUTE_RESULT.
##   engine-cli check run --project <wt> --script <wt>/tests/d54/m5_route_shot.gd --label m5route --resolution 1280x1280

const Util = preload("res://tests/doom/check_util.gd")
const SCENE := "res://game/d54/m5_dawn/D54Dawn.tscn"
const EVIDENCE := "res://docs/execution/D54-M5"

var u: Util


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	var game := u.game_root()
	game.get_node("MenuLayer/Menus").call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"start_level", load(SCENE), false)
	await u.frames(90)
	game.call(&"_set_gameplay_hud_visible", false)
	var level: Node3D = game.get("level")
	var player: Node3D = game.get("player")
	player.process_mode = Node.PROCESS_MODE_DISABLED
	for e in level.get_node("Encounters").get_children():
		e.queue_free()
	level.get_node("Mission").process_mode = Node.PROCESS_MODE_DISABLED
	(level.get_node("Bridge") as Node3D).call(&"snap_open")
	for path in ["Generated/Navigation/Geometry/Overlook/WingRoof", "Generated/Navigation/Geometry/Outside/CliffS"]:
		var n := level.get_node_or_null(path) as Node3D
		if n != null:
			n.visible = false
	var env := (level.get_node("WorldEnvironment") as WorldEnvironment).environment
	env.ambient_light_energy = 1.6
	env.fog_enabled = false
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 96.0
	cam.near = 1.0
	cam.far = 200.0
	level.add_child(cam)
	cam.global_transform = Transform3D(Basis.looking_at(Vector3.DOWN, Vector3.FORWARD), Vector3(8, 80, -16))
	cam.current = true
	await u.frames(10)
	var labels: Array = [
		["出生：俯瞰点（第一眼：喷泉异种群、侧楼高处、远方钟楼）", Vector3(0, 4, 26), Color(1, 1, 1)],
		["A 庭院路：下坡→喷泉异种群（横移空间：喷泉四周）", Vector3(3, 0, 12), Color(1, 0.85, 0.3)],
		["B 侧楼路：屋廊吐酸异种＋飞翼（廊柱切视线）", Vector3(-18, 4, 6), Color(1, 0.85, 0.3)],
		["侧楼北端平台→坡道下到车旁", Vector3(-12, 4, -20), Color(1, 0.85, 0.3)],
		["车尾送芯（E）＝检查点1", Vector3(-2, 1.3, -6.2), Color(0.4, 1, 0.5)],
		["东闸门：送芯后小队（先开门红灯 1.2 s）", Vector3(22, 0, -6), Color(1, 0.4, 0.3)],
		["桥闸拉杆（E）＝检查点2", Vector3(11, 0, -20.4), Color(0.4, 1, 0.5)],
		["吊桥（放下）", Vector3(0, 0, -29), Color(1, 1, 1)],
		["对岸敌群：异种＋自爆囊虫＋重甲（过桥压入）", Vector3(0, 0, -42), Color(1, 0.4, 0.3)],
		["东南闸门：桥落 6 s 后侧翼", Vector3(22, 0, 14), Color(1, 0.4, 0.3)],
		["登车区：车尾甲板站 2.5 s 出发", Vector3(0, 1.3, -8.5), Color(0.4, 1, 0.5)],
		["驶入岩壁切口＝钟楼退出视野", Vector3(26, 0, -50), Color(0.5, 0.9, 1)],
		["出口：车开到此＝通关", Vector3(54, 0, -50), Color(0.4, 1, 0.5)],
		["↑ 远景钟楼（西北 -12,-80）", Vector3(-12, 0, -60), Color(0.5, 0.9, 1)],
	]
	var layer := CanvasLayer.new()
	layer.layer = 100
	root.add_child(layer)
	var line := Line2D.new()
	line.width = 4.0
	line.default_color = Color(0.3, 1.0, 0.45, 0.85)
	var curve := (level.get_node("Track/Path") as Path3D).curve
	var d := 0.0
	while d <= curve.get_baked_length():
		line.add_point(cam.unproject_position(curve.sample_baked(d, true)))
		d += 2.0
	layer.add_child(line)
	for route in [
		[Vector3(0, 4, 26), Vector3(3, 4, 21), Vector3(3, 0, 10), Vector3(1, 0, 0), Vector3(-2, 1.3, -6)],
		[Vector3(0, 4, 26), Vector3(-18, 4, 24), Vector3(-18, 4, -18), Vector3(-12, 4, -20), Vector3(-12, 0, -4), Vector3(-2, 1.3, -6)],
	]:
		var r := Line2D.new()
		r.width = 3.0
		r.default_color = Color(1.0, 0.85, 0.3, 0.9)
		for p in route:
			r.add_point(cam.unproject_position(p))
		layer.add_child(r)
	for l in labels:
		var sp := cam.unproject_position(l[1])
		var dot := ColorRect.new()
		dot.color = l[2]
		dot.size = Vector2(10, 10)
		dot.position = sp - Vector2(5, 5)
		layer.add_child(dot)
		var label := Label.new()
		label.text = String(l[0])
		label.add_theme_font_size_override(&"font_size", 18)
		label.add_theme_color_override(&"font_color", l[2])
		label.add_theme_color_override(&"font_outline_color", Color.BLACK)
		label.add_theme_constant_override(&"outline_size", 7)
		label.position = sp + Vector2(8, -12)
		layer.add_child(label)
	var legend := Label.new()
	legend.text = "绿线＝撤离轨道   黄线＝两条下行路线   红点＝敌人来向   绿点＝机关/检查点/登车/出口"
	legend.add_theme_font_size_override(&"font_size", 20)
	legend.add_theme_color_override(&"font_outline_color", Color.BLACK)
	legend.add_theme_constant_override(&"outline_size", 6)
	legend.position = Vector2(16, 12)
	layer.add_child(legend)
	await u.frames(4)
	var path := await u.screenshot("m5_route")
	if path != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE))
		DirAccess.copy_absolute(path, ProjectSettings.globalize_path(EVIDENCE.path_join("route.png")))
	u.check(path != "", "route screenshot written")
	u.finish("D54_M5_ROUTE_RESULT")
